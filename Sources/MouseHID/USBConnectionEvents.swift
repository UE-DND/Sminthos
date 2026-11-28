import Foundation
import IOKit.hid
import MouseCore

/// Creates and releases each observation on its notification delivery queue.
final class USBConnectionEvents: @unchecked Sendable {
  private let queue = DispatchQueue(label: "Sminthos.USB.notifications")
  private var observation: AnyObject?

  static func stream(
    subscribe: @escaping @Sendable (DispatchQueue, @escaping @Sendable () -> Void) -> AnyObject?
  ) -> AsyncStream<Void> {
    let events = USBConnectionEvents()
    return AsyncStream(bufferingPolicy: .bufferingNewest(1)) { continuation in
      events.queue.async {
        events.observation = subscribe(events.queue) { continuation.yield() }
        // An initial scan covers devices already present and any change during registration.
        continuation.yield()
        if events.observation == nil { continuation.finish() }
      }
      continuation.onTermination = { _ in
        events.queue.async { events.observation = nil }
      }
    }
  }
}

/// I/O Registry matching observes the published HID services without opening a device.
final class USBRegistryObservation {
  private let port: IONotificationPortRef
  private let signal: @Sendable () -> Void
  private var iterators: [io_iterator_t] = []

  init?(queue: DispatchQueue, signal: @escaping @Sendable () -> Void) {
    guard let port = IONotificationPortCreate(kIOMainPortDefault) else { return nil }
    self.port = port
    self.signal = signal
    IONotificationPortSetDispatchQueue(port, queue)

    for notification in [kIOFirstMatchNotification, kIOTerminatedNotification] {
      let matching: [String: Any] = [
        kIOProviderClassKey: kIOHIDDeviceKey,
        kIOPropertyMatchKey: [
          kIOHIDVendorIDKey: MouseCatalog.vendorID, kIOHIDTransportKey: kIOHIDTransportUSBValue,
        ],
      ]
      var iterator = io_iterator_t()
      let result = IOServiceAddMatchingNotification(
        port, notification, matching as CFDictionary,
        { context, iterator in
          guard let context else { return }
          let observer = Unmanaged<USBRegistryObservation>.fromOpaque(context).takeUnretainedValue()
          if USBRegistryObservation.drain(iterator) { observer.signal() }
        }, Unmanaged.passUnretained(self).toOpaque(), &iterator)
      guard result == KERN_SUCCESS else { return nil }
      iterators.append(iterator)
      Self.drain(iterator)
    }
  }

  deinit {
    IONotificationPortSetDispatchQueue(port, nil)
    for iterator in iterators { IOObjectRelease(iterator) }
    IONotificationPortDestroy(port)
  }

  // Draining the iterator releases matching services and arms it for future notifications.
  @discardableResult
  private static func drain(_ iterator: io_iterator_t) -> Bool {
    var observed = false
    while case let service = IOIteratorNext(iterator), service != IO_OBJECT_NULL {
      IOObjectRelease(service)
      observed = true
    }
    return observed
  }
}
