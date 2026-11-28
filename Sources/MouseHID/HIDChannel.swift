import Foundation
import IOKit.hid
import MouseCore

public struct MouseIOError: LocalizedError {
  public let errorDescription: String?
  public init(_ message: String) { errorDescription = message }
}

private func check(_ result: IOReturn, operation: String) throws {
  guard result == kIOReturnSuccess else {
    let reason = String(cString: mach_error_string(result))
    let hexCode = String(format: "0x%08X", UInt32(bitPattern: result))
    var message = HIDLocalization.string(
      "hid.error.operationFailed",
      defaultValue: "\(operation) failed (\(reason), \(hexCode))")
    if result == kIOReturnNotPermitted || result == kIOReturnNotPrivileged {
      message += HIDLocalization.string(
        "hid.error.permissionHint",
        defaultValue:
          ". Allow this app in System Settings → Privacy & Security → Input Monitoring, then reopen it."
      )
    }
    throw MouseIOError(message)
  }
}

struct HIDEndpoint {
  let handle: IOHIDDevice
  let descriptor: ReportDescriptor
  let interface: Int?
  let registryID: UInt64
  let cacheID: String
  let product: String
  let pid: Int

  static func enumerate() -> [Self] {
    let manager = IOHIDManagerCreate(kCFAllocatorDefault, 0)
    IOHIDManagerSetDeviceMatching(
      manager,
      [
        kIOHIDVendorIDKey: MouseCatalog.vendorID,
        kIOHIDTransportKey: kIOHIDTransportUSBValue,
      ] as CFDictionary)
    guard let devices = IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice> else { return [] }
    return devices.compactMap(Self.init).sorted { $0.registryID < $1.registryID }
  }

  private init?(_ device: IOHIDDevice) {
    func property(_ key: String) -> AnyObject? { IOHIDDeviceGetProperty(device, key as CFString) }
    guard let data = property(kIOHIDReportDescriptorKey) as? Data,
      let parsed = ReportDescriptor(data),
      let pid = property(kIOHIDProductIDKey) as? Int,
      property(kIOHIDTransportKey) as? String == kIOHIDTransportUSBValue
    else { return nil }
    self.pid = pid
    product = property(kIOHIDProductKey) as? String ?? "ASUS Mouse"
    handle = device
    descriptor = parsed
    let service = IOHIDDeviceGetService(device)
    var id: UInt64 = 0
    guard service != 0, IORegistryEntryGetRegistryEntryID(service, &id) == KERN_SUCCESS else {
      return nil
    }
    registryID = id
    let location =
      IORegistryEntrySearchCFProperty(
        service, kIOServicePlane, "locationID" as CFString,
        kCFAllocatorDefault, IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
      ) as? NSNumber
    let serial = property(kIOHIDSerialNumberKey) as? String
    cacheID =
      "\(pid)-" + ((serial?.isEmpty == false ? serial : nil) ?? location?.stringValue ?? String(id))
    // Look up the owning USB interface, rather than guessing from the order of HID collections.
    interface =
      IORegistryEntrySearchCFProperty(
        service, kIOServicePlane, "bInterfaceNumber" as CFString,
        kCFAllocatorDefault, IOOptionBits(kIORegistryIterateRecursively | kIORegistryIterateParents)
      ) as? Int
  }
}

/// Owns the buffer and the context that IOKit borrows for an input report subscription.
final class HIDInputReports {
  private let input: UnsafeMutablePointer<UInt8>
  private let capacity: Int
  private var inbox: [[UInt8]] = []
  private var receiveError: IOReturn = kIOReturnSuccess

  init(capacity: Int) throws {
    guard (1...65536).contains(capacity) else {
      throw MouseIOError(
        HIDLocalization.string(
          "hid.error.invalidInputReportSize",
          defaultValue: "Invalid HID input report length."))
    }
    self.capacity = capacity
    input = .allocate(capacity: capacity)
  }

  deinit { input.deallocate() }

  func withSubscription<T>(
    register: (UnsafeMutablePointer<UInt8>, Int, IOHIDReportCallback?, UnsafeMutableRawPointer) ->
      Void,
    _ body: () throws -> T
  ) rethrows -> T {
    let context = Unmanaged.passUnretained(self).toOpaque()
    register(
      input, capacity,
      { context, result, _, _, id, data, count in
        guard let context else { return }
        let reports = Unmanaged<HIDInputReports>.fromOpaque(context).takeUnretainedValue()
        guard result == kIOReturnSuccess else {
          reports.receiveError = result
          return
        }
        guard count > 0, count <= reports.capacity else { return }
        var report = Array(UnsafeBufferPointer(start: data, count: count))
        if id == 0 { report.insert(0, at: 0) }
        guard report.first == UInt8(truncatingIfNeeded: id) else { return }
        if reports.inbox.count == 64 { reports.inbox.removeFirst() }
        reports.inbox.append(report)
      }, context)
    defer { register(input, capacity, nil, context) }
    return try body()
  }

  func clear() {
    inbox.removeAll(keepingCapacity: true)
    receiveError = kIOReturnSuccess
  }

  func waitForReply(
    to report: [UInt8], matching prefixLength: Int,
    run: (TimeInterval) -> CFRunLoopRunResult
  ) throws -> [UInt8] {
    let clock = SuspendingClock()
    let deadline = clock.now + .milliseconds(400)
    var result = CFRunLoopRunResult.handledSource
    repeat {
      try check(
        receiveError,
        operation: HIDLocalization.string(
          "hid.op.receiveReply", defaultValue: "Receiving HID response"))
      while !inbox.isEmpty {
        let received = inbox.removeFirst()
        guard received.count >= 3, received[0] == report[0] else { continue }
        if received[1] == 0xff && received[2] == 0xaa { return received }
        if received.starts(with: report.prefix(prefixLength)) { return received }
      }
      if result == .finished || result == .stopped {
        throw MouseIOError(
          HIDLocalization.string(
            "hid.error.streamStopped",
            defaultValue:
              "The HID configuration interface stopped receiving reports. Scan again."))
      }
      let remaining = clock.now.duration(to: deadline)
      guard result == .handledSource, remaining > .zero else { break }
      let (seconds, attoseconds) = remaining.components
      result = run(Double(seconds) + Double(attoseconds) / 1e18)
    } while true
    let command = String(format: "%02X %02X", report[1], report[2])
    throw MouseIOError(
      HIDLocalization.string(
        "hid.error.commandTimeout",
        defaultValue:
          "The device did not respond to command \(command). Wake the mouse and refresh."))
  }
}

/// Opening, report delivery and teardown all run within one synchronous transaction on the same thread.
final class HIDChannel {
  private let endpoint: HIDEndpoint
  private let reports: HIDInputReports
  private let mode = "Sminthos.HID" as CFString

  private init(_ endpoint: HIDEndpoint) throws {
    self.endpoint = endpoint
    let capacity =
      IOHIDDeviceGetProperty(endpoint.handle, kIOHIDMaxInputReportSizeKey as CFString) as? Int ?? 0
    reports = try HIDInputReports(capacity: capacity)
  }

  static func withOpenChannel<T>(_ endpoint: HIDEndpoint, _ body: (HIDChannel) throws -> T) throws
    -> T
  {
    let channel = try HIDChannel(endpoint)
    let device = endpoint.handle
    guard let runLoop = CFRunLoopGetCurrent() else {
      throw MouseIOError(
        HIDLocalization.string(
          "hid.error.missingRunLoop",
          defaultValue: "Could not obtain a run loop for the HID interface."))
    }
    let product = endpoint.product
    try check(
      IOHIDDeviceOpen(device, 0),
      operation: HIDLocalization.string(
        "hid.op.openInterface",
        defaultValue: "Opening configuration interface for \(product)"))
    // The device borrows the report buffer. Keep it allocated through close, including on error.
    defer { withExtendedLifetime(channel) { _ = IOHIDDeviceClose(device, 0) } }
    return try channel.reports.withSubscription(
      register: {
        IOHIDDeviceRegisterInputReportCallback(device, $0, $1, $2, $3)
      },
      {
        IOHIDDeviceScheduleWithRunLoop(device, runLoop, channel.mode)
        defer { IOHIDDeviceUnscheduleFromRunLoop(device, runLoop, channel.mode) }
        return try body(channel)
      })
  }

  func exchange(_ report: [UInt8], matching prefixLength: Int) throws -> [UInt8] {
    guard report.count >= 3, (2...report.count).contains(prefixLength),
      let fields = endpoint.descriptor.outputs[Int(report[0])]
    else {
      throw MouseIOError(
        HIDLocalization.string(
          "hid.error.outputMismatch",
          defaultValue: "The HID output report does not match the interface."))
    }
    let id = report[0]
    var payload = id == 0 ? Array(report.dropFirst()) : report
    let wireLength = fields.byteCount + (id == 0 ? 0 : 1)
    guard wireLength >= payload.count, wireLength <= 65536 else {
      throw MouseIOError(
        HIDLocalization.string(
          "hid.error.outputTooLong",
          defaultValue: "The HID output report is too long."))
    }
    payload += Array(repeating: 0, count: wireLength - payload.count)
    for _ in 0..<8 {
      if CFRunLoopRunInMode(CFRunLoopMode(mode), 0, true) != .handledSource { break }
    }
    reports.clear()
    let result = payload.withUnsafeBufferPointer {
      IOHIDDeviceSetReport(
        endpoint.handle, kIOHIDReportTypeOutput, CFIndex(id), $0.baseAddress!, $0.count)
    }
    try check(
      result,
      operation: HIDLocalization.string(
        "hid.op.sendReport", defaultValue: "Sending HID configuration report"))
    return try reports.waitForReply(to: report, matching: prefixLength) {
      CFRunLoopRunInMode(CFRunLoopMode(mode), $0, true)
    }
  }
}
