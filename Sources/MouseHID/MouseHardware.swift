import Foundation
import MouseCore

extension HIDChannel: MouseTransport {}

public struct AttachedMouse: Identifiable, Sendable, Hashable {
  public let model: MouseModel
  public let registryID: UInt64
  public let cacheID: String
  public var id: String { "\(registryID)/\(model.id)" }

  public init(model: MouseModel, registryID: UInt64, cacheID: String) {
    self.model = model
    self.registryID = registryID
    self.cacheID = cacheID
  }
}

public struct MouseSearch: Sendable {
  public var mice: [AttachedMouse]
  public var endpointIDs: Set<UInt64>
  public var messages: [String]

  public init(mice: [AttachedMouse] = [], endpointIDs: Set<UInt64> = [], messages: [String] = []) {
    self.mice = mice
    self.endpointIDs = endpointIDs
    self.messages = messages
  }
}

public struct MouseReading: Sendable {
  public let state: MouseState
  public let booster: Bool

  public init(state: MouseState, booster: Bool) {
    self.state = state
    self.booster = booster
  }
}

public enum MouseHardware {
  private static func configurationInterface(_ endpoint: HIDEndpoint) -> Bool {
    if isOmniControl(endpoint) { return true }
    guard let model = MouseCatalog.direct(productID: endpoint.pid, productName: endpoint.product)
    else { return false }
    return model.interfaceNumber == endpoint.interface
      && endpoint.descriptor.supports(Int(model.reportID), size: model.packetSize)
  }

  /// USB registry enumeration only, including receivers with no paired/awake mouse.
  public static func endpointIDs() -> Set<UInt64> {
    Set(HIDEndpoint.enumerate().filter(configurationInterface).map(\.registryID))
  }

  public static func discover() -> MouseSearch {
    var result = MouseSearch()
    let endpoints = HIDEndpoint.enumerate()
    for endpoint in endpoints where configurationInterface(endpoint) {
      result.endpointIDs.insert(endpoint.registryID)
      let model: MouseModel
      if endpoint.pid == MouseCatalog.omniProductID {
        do {
          guard let paired = try HIDChannel.withOpenChannel(endpoint, pairedMouse(on:)) else {
            result.messages.append(
              HIDLocalization.string(
                "hid.discovery.omniNoRecognizedMouse",
                defaultValue:
                  "ROG OMNI receiver is connected, but no recognized mouse was found in its pairing table."
              ))
            continue
          }
          model = paired
        } catch {
          result.messages.append(error.localizedDescription)
          continue
        }
      } else {
        guard
          let direct = MouseCatalog.direct(productID: endpoint.pid, productName: endpoint.product)
        else { continue }
        model = direct
      }
      result.mice.append(
        AttachedMouse(
          model: model, registryID: endpoint.registryID, cacheID: endpoint.cacheID + "/" + model.id)
      )
    }
    let detectedIDs = Set(result.mice.map { $0.model.productID })
    for pid in Set(endpoints.map(\.pid)).sorted() where !detectedIDs.contains(pid) {
      if pid == MouseCatalog.omniProductID {
        if !endpoints.contains(where: isOmniControl) {
          result.messages.append(
            HIDLocalization.string(
              "hid.discovery.omniMissingInterface",
              defaultValue:
                "Found an OMNI receiver, but no matching HID configuration interface was detected."
            ))
        }
      } else if let model = MouseCatalog.direct(productID: pid) {
        let modelName = model.name
        result.messages.append(
          HIDLocalization.string(
            "hid.discovery.descriptorMismatch",
            defaultValue:
              "Found \(modelName), but its HID configuration interface does not match this model’s report descriptor."
          ))
      }
    }
    return result
  }

  private static func isOmniControl(_ e: HIDEndpoint) -> Bool {
    e.pid == MouseCatalog.omniProductID && e.interface == 2
      && e.descriptor.supports(1, size: 64, page: 0xff02)
      && e.descriptor.supports(3, size: 64, page: 0xff01)
  }

  private static func pairedMouse(on channel: HIDChannel) throws -> MouseModel? {
    let reply = try channel.exchange([1, 0xA0, 0, 0], matching: 3)
    guard reply.starts(with: [1, 0xa0, 0]), reply.count >= 9 else {
      throw MouseIOError(
        HIDLocalization.string(
          "hid.error.invalidOmniPairList",
          defaultValue: "The OMNI receiver did not return a valid pairing table."))
    }
    return MouseCatalog.resolveOmni(pairList: reply)
  }

  // Each transaction pins its endpoint to a registry ID. Recheck the OMNI pairing immediately before use.
  private static func withSession<T>(
    _ mouse: AttachedMouse, _ body: (MouseSession, Bool) throws -> T
  ) throws -> T {
    guard
      let endpoint = HIDEndpoint.enumerate().first(where: {
        $0.registryID == mouse.registryID && $0.pid == mouse.model.productID
      })
    else {
      throw MouseIOError(
        HIDLocalization.string(
          "hid.error.disconnected", defaultValue: "The mouse has disconnected."))
    }
    return try HIDChannel.withOpenChannel(endpoint) { channel in
      var booster = false
      if mouse.model.isOmni {
        guard try pairedMouse(on: channel)?.id == mouse.model.id else {
          throw MouseIOError(
            HIDLocalization.string(
              "hid.error.omniPairingChanged",
              defaultValue: "The device paired to the receiver changed. Scan again."))
        }
        if let reply = try? channel.exchange([3, 0x7d, 0x20, 2], matching: 3),
          reply.starts(with: [3, 0x7d, 0x20]), reply.count > 5
        {
          booster = reply[5] == 1
        }
      }
      return try body(
        MouseSession(model: mouse.model, transport: channel, booster: booster), booster)
    }
  }

  public static func read(_ mouse: AttachedMouse) throws -> MouseReading {
    try withSession(mouse) { session, booster in
      try MouseReading(state: session.readState(), booster: booster)
    }
  }

  public static func apply(_ changes: [MouseChange], to mouse: AttachedMouse, expected: MouseState)
    throws -> MouseReading
  {
    try withSession(mouse) { session, booster in
      do {
        return try MouseReading(state: session.apply(changes, to: expected), booster: booster)
      } catch let error as PartialMouseWriteError {
        let detail = error.underlying.localizedDescription
        throw MouseIOError(
          HIDLocalization.string(
            "hid.error.partialApply",
            defaultValue:
              "Applied \(error.applied)/\(error.total) changes; remaining updates were stopped. \(detail)"
          ))
      }
    }
  }
}

/// Serializes complete HID transactions away from the Swift concurrency executor.
public struct MouseHardwareClient: Sendable {
  private static let queue = DispatchQueue(label: "Sminthos.HID.transactions", qos: .userInitiated)

  public init() {}

  static func perform<Value: Sendable>(_ transaction: @escaping @Sendable () -> Value) async
    -> Value
  {
    await withCheckedContinuation { continuation in
      queue.async { continuation.resume(returning: transaction()) }
    }
  }

  public func discover() async -> MouseSearch {
    await Self.perform { MouseHardware.discover() }
  }

  public func read(_ mouse: AttachedMouse) async throws -> MouseReading {
    try await Self.perform { Result { try MouseHardware.read(mouse) } }.get()
  }

  public func apply(_ changes: [MouseChange], to mouse: AttachedMouse, expected: MouseState)
    async throws -> MouseReading
  {
    try await Self.perform {
      Result { try MouseHardware.apply(changes, to: mouse, expected: expected) }
    }.get()
  }

  /// Sends one initial signal after registration, followed by USB HID arrivals and removals.
  public func connectionChanges() -> AsyncStream<Void> {
    USBConnectionEvents.stream { queue, signal in
      USBRegistryObservation(queue: queue, signal: signal)
    }
  }
}
