import Foundation
import MouseCore
import Observation

struct ShortcutAddress: Codable, Hashable {
  let device: String
  let profile: Int
  let slot: Int
  let shift: Bool
}

struct ShortcutTarget: Equatable {
  let profile: MouseProfileTarget
  let slot: MouseButtonSlot
  let shift: Bool
  let expectedCode: UInt16?
  let expectedStandardCode: UInt16?

  init(
    profile: MouseProfileTarget, slot: MouseButtonSlot, shift: Bool, expectedCode: UInt16?,
    expectedStandardCode: UInt16? = nil
  ) {
    self.profile = profile
    self.slot = slot
    self.shift = shift
    self.expectedCode = expectedCode
    self.expectedStandardCode = expectedStandardCode
  }
}

struct ShortcutBinding: Codable, Equatable {
  let code: UInt16
  let action: ShortcutAction
}

struct ShortcutRecord: Codable, Equatable {
  let address: ShortcutAddress
  var confirmed: ShortcutBinding?
  var pending: ShortcutBinding?

  var bindings: [ShortcutBinding] { [confirmed, pending].compactMap { $0 } }
}

enum ShortcutIssue: Error, Equatable {
  case permission, conflict, pending, stale, invalid, storage

  func text(using l10n: AppL10n) -> String {
    switch self {
    case .permission:
      l10n.tr(
        .init(
          "shortcuts.permission",
          defaultValue: "Allow Sminthos to send keystrokes in Settings → Shortcuts before saving."))
    case .conflict:
      l10n.tr(
        .init(
          "shortcuts.conflict",
          defaultValue: "A trigger is in use or no available trigger keys remain."))
    case .pending:
      l10n.tr(
        .init(
          "shortcuts.pending",
          defaultValue: "Binding needs confirmation. Reapply it or choose another action."))
    case .stale:
      l10n.tr(
        .init(
          "shortcuts.stale", defaultValue: "The target changed. Reopen the binding to continue."))
    case .invalid:
      l10n.tr(
        .init(
          "shortcuts.invalid",
          defaultValue: "Press one key with ⌃, ⌥, ⇧, or ⌘. F13–F20 are reserved as triggers."))
    case .storage:
      l10n.tr(
        .init(
          "shortcuts.storage", defaultValue: "The local shortcut configuration could not be saved.")
      )
    }
  }
}

@MainActor @Observable
final class ShortcutBindings {
  private struct Connection: Equatable {
    let registryID: UInt64
    let isIdentified: Bool
  }

  private struct ProfileObservation {
    let profile: Int
    var bindings: [ShortcutAddress: UInt16]
  }

  private static let key = "shortcutBindings.v1"
  @ObservationIgnored private let preferences: UserDefaults
  @ObservationIgnored private let system: any ShortcutSystem
  private(set) var records: [ShortcutAddress: ShortcutRecord] = [:]
  private(set) var hasPermission = false
  private(set) var registered: Set<UInt16> = []
  @ObservationIgnored private var knownBindings: [ShortcutAddress: UInt16] = [:]
  @ObservationIgnored private var connected: [String: Connection] = [:]
  @ObservationIgnored private var activeProfiles: [String: ProfileObservation] = [:]
  @ObservationIgnored private var stagedCode: UInt16?
  @ObservationIgnored private var enabled = false

  init(preferences: UserDefaults, system: any ShortcutSystem) {
    self.preferences = preferences
    self.system = system
  }

  var hasBindings: Bool { !records.isEmpty }
  var hasActiveBindings: Bool { !registered.isEmpty }

  func start() {
    guard !enabled else { return }
    enabled = true
    if let data = preferences.data(forKey: Self.key),
      let stored = try? PropertyListDecoder().decode([ShortcutRecord].self, from: data)
    {
      var actions: [UInt16: ShortcutAction] = [:]
      for record in stored {
        guard !record.bindings.isEmpty, records[record.address] == nil,
          record.bindings.allSatisfy({ binding in
            ShortcutTrigger.codes.contains(binding.code) && binding.action.isValid
              && (actions[binding.code].map { $0 == binding.action } ?? true)
          }),
          record.confirmed?.code != record.pending?.code
            || record.confirmed?.action == record.pending?.action
        else { continue }
        records[record.address] = record
        for binding in record.bindings { actions[binding.code] = binding.action }
      }
    }
    refreshPermission()
  }

  func stop() {
    enabled = false
    stagedCode = nil
    synchronize()
    connected = [:]
    activeProfiles = [:]
    knownBindings = [:]
  }

  func refreshPermission() {
    guard enabled else { return }
    hasPermission = system.hasPermission()
    synchronize()
  }

  func requestPermission() {
    guard enabled else { return }
    if !system.hasPermission() { system.requestPermission() }
    refreshPermission()
  }

  func updateConnections(
    _ identities: [(cacheID: String, registryID: UInt64)], endpointIDs: Set<UInt64>
  ) {
    guard enabled else { return }
    let unresolved = endpointIDs.subtracting(identities.map(\.registryID))
    // An OMNI receiver can be present while its pairing table is temporarily unreadable.
    let lastKnown = connected.compactMap { cacheID, previous in
      unresolved.contains(previous.registryID)
        ? (cacheID: cacheID, registryID: previous.registryID) : nil
    }
    let grouped = Dictionary(grouping: identities + lastKnown, by: \.cacheID)
    var latest: [String: Connection] = [:]
    for (cacheID, matches) in grouped {
      if matches.count == 1, let only = matches.first {
        latest[cacheID] = Connection(
          registryID: only.registryID, isIdentified: !unresolved.contains(only.registryID))
      } else if let previous = connected[cacheID],
        matches.contains(where: { $0.registryID == previous.registryID })
      {
        // The known mouse can still emit its ordinary keys while another mouse shares its cache ID.
        latest[cacheID] = Connection(registryID: previous.registryID, isIdentified: false)
      }
    }
    for (cacheID, previous) in connected where latest[cacheID] != previous {
      activeProfiles.removeValue(forKey: cacheID)
      if latest[cacheID]?.registryID != previous.registryID {
        knownBindings = knownBindings.filter { $0.key.device != cacheID }
      }
    }
    connected = latest
    refreshPermission()
  }

  func observe(_ state: MouseState, model: MouseModel, device: String) {
    guard enabled, isConnected(device) else { return }
    guard let profile = state.profile ?? (model.profileCount == 1 ? 0 : nil),
      (0..<model.profileCount).contains(profile)
    else {
      invalidateObservation(for: device)
      return
    }
    var observed: [ShortcutAddress: UInt16] = [:]
    for slot in model.buttonSlots {
      if let code = state.bindings[slot.id] {
        observed[
          ShortcutAddress(device: device, profile: profile, slot: slot.id, shift: false)] = code
      }
      if model.hasSpeedShift, let standard = state.bindings[slot.id], standard != 0xFD,
        let code = state.shiftBindings[slot.id]
      {
        observed[
          ShortcutAddress(device: device, profile: profile, slot: slot.id, shift: true)] = code
      }
    }
    // Keep known reservations for allocating triggers across profiles, but only route the latest read.
    knownBindings.merge(observed) { _, latest in latest }
    activeProfiles[device] = ProfileObservation(profile: profile, bindings: observed)
    synchronize()
  }

  func invalidateObservation(for device: String) {
    if activeProfiles.removeValue(forKey: device) != nil { synchronize() }
  }

  func isConnected(_ device: String) -> Bool { connected[device]?.isIdentified == true }

  func record(at address: ShortcutAddress) -> ShortcutRecord? { records[address] }

  func issue(at address: ShortcutAddress) -> ShortcutIssue? {
    guard let record = records[address] else { return nil }
    if record.pending != nil { return .pending }
    guard let binding = record.confirmed else { return nil }
    if let observed = activeProfiles[address.device], observed.profile == address.profile,
      observed.bindings[address] != binding.code
    {
      return .pending
    }
    if !hasPermission { return .permission }
    return registered.contains(binding.code) ? nil : .conflict
  }

  func reserves(_ code: UInt16) -> Bool {
    records.values.contains { $0.bindings.contains { $0.code == code } }
  }

  func stage(_ action: ShortcutAction, at address: ShortcutAddress) throws -> ShortcutBinding {
    guard enabled, isConnected(address.device) else { throw ShortcutIssue.stale }
    refreshPermission()
    guard hasPermission else { throw ShortcutIssue.permission }
    guard action.isValid else { throw ShortcutIssue.invalid }

    let previous = records[address]
    if let pending = previous?.pending, pending.action != action { throw ShortcutIssue.pending }
    let candidates = previous?.pending.map { [$0.code] } ?? Array(ShortcutTrigger.codes.reversed())
    let shares = candidates.filter { code in
      records.values.contains { $0.bindings.contains(ShortcutBinding(code: code, action: action)) }
    }
    let ordinary = ordinaryCodes(excluding: address)
    for code in shares + candidates.filter({ !shares.contains($0) }) {
      let candidate = ShortcutBinding(code: code, action: action)
      guard !ordinary.contains(code),
        !records.values.contains(where: {
          $0.bindings.contains { $0.code == code && $0.action != action }
        }),
        register(code)
      else { continue }
      stagedCode = code
      do {
        try save(
          ShortcutRecord(address: address, confirmed: previous?.confirmed, pending: candidate),
          at: address)
        return candidate
      } catch {
        stagedCode = nil
        synchronize()
        throw error
      }
    }
    throw ShortcutIssue.conflict
  }

  func confirm(_ binding: ShortcutBinding, at address: ShortcutAddress) throws {
    stagedCode = nil
    defer { synchronize() }
    try save(ShortcutRecord(address: address, confirmed: binding), at: address)
    knownBindings[address] = binding.code
    if activeProfiles[address.device]?.profile == address.profile {
      activeProfiles[address.device]?.bindings[address] = binding.code
    }
  }

  func fail(at address: ShortcutAddress, previous: ShortcutRecord?, uncertain: Bool) {
    stagedCode = nil
    if !uncertain { try? save(previous, at: address) }
    synchronize()
  }

  func remove(_ record: ShortcutRecord) throws {
    guard records[record.address] == record else { throw ShortcutIssue.stale }
    try save(nil, at: record.address)
    synchronize()
  }

  func remove(on device: String, profile: Int, slot: Int? = nil, shift: Bool) {
    let remaining = records.filter { address, _ in
      address.device != device || address.profile != profile || address.shift != shift
        || (slot.map { address.slot != $0 } ?? false)
    }
    if remaining != records { try? persist(remaining) }
    synchronize()
  }

  private func save(_ record: ShortcutRecord?, at address: ShortcutAddress) throws {
    var updated = records
    updated[address] = record
    try persist(updated)
  }

  private func persist(_ updated: [ShortcutAddress: ShortcutRecord]) throws {
    guard let data = try? PropertyListEncoder().encode(Array(updated.values)) else {
      throw ShortcutIssue.storage
    }
    preferences.set(data, forKey: Self.key)
    records = updated
  }

  private func ordinaryCodes(excluding address: ShortcutAddress) -> Set<UInt16> {
    Set(
      knownBindings.compactMap { target, code in
        guard target != address, ShortcutTrigger.codes.contains(code),
          records[target]?.bindings.contains(where: { $0.code == code }) != true
        else { return nil }
        return code
      })
  }

  private func routes() -> [UInt16: ShortcutAction] {
    guard enabled, hasPermission else { return [:] }
    // A missing reading can suspend a shortcut, but cannot prove an ordinary trigger was removed.
    let ordinary = Set(
      knownBindings.compactMap { (address, code) -> UInt16? in
        guard connected[address.device] != nil, ShortcutTrigger.codes.contains(code),
          records[address]?.confirmed?.code != code
        else { return nil }
        if let active = activeProfiles[address.device], active.profile != address.profile {
          return nil
        }
        if address.shift {
          let standard = ShortcutAddress(
            device: address.device, profile: address.profile, slot: address.slot, shift: false)
          if knownBindings[standard] == 0xFD { return nil }
        }
        return code
      })
    var result: [UInt16: ShortcutAction] = [:]
    for record in records.values {
      let address = record.address
      guard let binding = record.confirmed,
        !ordinary.contains(binding.code),
        activeProfiles[address.device]?.bindings[address] == binding.code
      else { continue }
      result[binding.code] = binding.action
    }
    return result
  }

  private func synchronize() {
    let desired = Set(routes().keys)
    for code in registered.subtracting(desired) where code != stagedCode {
      system.unregister(code)
      registered.remove(code)
    }
    for code in desired.subtracting(registered) { _ = register(code) }
  }

  private func register(_ code: UInt16) -> Bool {
    if registered.contains(code) { return true }
    guard system.register(code, onPress: { [weak self] in self?.dispatch(code) }) else {
      return false
    }
    registered.insert(code)
    return true
  }

  private func dispatch(_ code: UInt16) {
    guard enabled else { return }
    guard system.hasPermission() else {
      refreshPermission()
      return
    }
    if let action = routes()[code] { system.send(action.chord) }
  }
}
