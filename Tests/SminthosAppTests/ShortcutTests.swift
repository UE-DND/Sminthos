import AppKit
import Carbon
import MouseCore
import MouseHID
import Testing

@testable import Sminthos

@MainActor
final class TestShortcutSystem: ShortcutSystem {
  var authorized = true
  var unavailable: Set<UInt16> = []
  var requests = 0
  private var handlers: [UInt16: () -> Void] = [:]
  private(set) var sent: [ShortcutChord] = []
  var registered: Set<UInt16> { Set(handlers.keys) }

  func hasPermission() -> Bool { authorized }
  func requestPermission() { requests += 1 }
  func register(_ code: UInt16, onPress: @escaping () -> Void) -> Bool {
    guard !unavailable.contains(code) else { return false }
    handlers[code] = onPress
    return true
  }

  func unregister(_ code: UInt16) { handlers[code] = nil }
  func send(_ chord: ShortcutChord) { sent.append(chord) }
  func press(_ code: UInt16) { handlers[code]?() }
}

@MainActor
private final class ShortcutRereadTimer {
  private(set) var intervals: [Duration] = []
  private(set) var cancellations = 0
  private var continuation: AsyncStream<Void>.Continuation?

  func wait(for interval: Duration) async throws {
    let events = AsyncStream<Void>.makeStream()
    intervals.append(interval)
    continuation = events.continuation
    for await _ in events.stream { break }
    if Task.isCancelled { cancellations += 1 }
    try Task.checkCancellation()
  }

  func advance() { continuation?.yield(()) }
}

actor ShortcutDevices: MouseDeviceService {
  enum Outcome { case ack, disconnectedBeforeWrite, reject, uncertain, uncertainBeforeCommit }
  let mouse: AttachedMouse
  let events = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
  private var state = MouseState()
  private var connected = true
  private var paired: Bool
  private var outcome: Outcome = .ack
  private(set) var applied: [MouseChange] = []
  private(set) var discoveries = 0

  init(_ mouse: AttachedMouse, paired: Bool = true) {
    self.mouse = mouse
    self.paired = paired
    state.profile = 0
    for slot in mouse.model.buttonSlots { state.bindings[slot.id] = slot.sourceCode }
    events.continuation.yield(())
  }

  nonisolated func connectionChanges() -> AsyncStream<Void> { events.stream }

  func discover() -> MouseSearch {
    discoveries += 1
    guard connected else { return MouseSearch() }
    return MouseSearch(mice: paired ? [mouse] : [], endpointIDs: [mouse.registryID])
  }

  func read(_ mouse: AttachedMouse) -> MouseReading { MouseReading(state: state, booster: false) }

  func connect(_ connected: Bool) {
    self.connected = connected
    events.continuation.yield(())
  }

  func setPaired(_ paired: Bool) { self.paired = paired }

  func setProfile(_ profile: Int) { state.profile = profile }

  func next(_ outcome: Outcome) { self.outcome = outcome }

  func assignOrdinary(_ code: UInt16, slot: Int) { state.bindings[slot] = code }

  func apply(_ changes: [MouseChange], to mouse: AttachedMouse, expected: MouseState) throws
    -> MouseReading
  {
    guard state.profile == expected.profile else { throw MouseProtocolError.profileChanged }
    let result = outcome
    outcome = .ack
    if result == .disconnectedBeforeWrite { throw MouseIOError("Disconnected") }
    applied += changes
    if result == .reject { throw MouseProtocolError.rejected }
    if result == .uncertainBeforeCommit { throw MouseProtocolError.writeUncertain("Timeout") }
    for change in changes {
      switch change {
      case .shortcutTrigger(let slot, let code, let shift),
        .guardedBinding(let slot, let code, let shift), .binding(let slot, let code, let shift):
        if shift { state.shiftBindings[slot] = code } else { state.bindings[slot] = code }
      case .resetBindings:
        for slot in mouse.model.buttonSlots { state.bindings[slot.id] = slot.sourceCode }
      case .profile(let profile):
        state.profile = profile
      default: break
      }
    }
    if result == .uncertain { throw MouseProtocolError.writeUncertain("Timeout") }
    return read(mouse)
  }
}

@Suite(.serialized) @MainActor
struct ShortcutTests {
  func withController(
    productID: Int = 0x1B16,
    _ run:
      @MainActor (
        MouseController, ShortcutDevices, TestShortcutSystem, MouseButtonSlot, UserDefaults
      )
      async throws
      -> Void
  ) async throws {
    let model = try #require(MouseCatalog.direct(productID: productID))
    let slot = try #require(model.buttonSlots.first { $0.id == 3 })
    let worker = ShortcutDevices(.init(model: model, registryID: 123, cacheID: "mouse"))
    let system = TestShortcutSystem()
    let name = "ShortcutTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    let controller = MouseController(worker: worker, preferences: defaults, shortcutSystem: system)
    let task = Task { await controller.monitor(arguments: ["SminthosTests"]) }
    defer {
      task.cancel()
      defaults.removePersistentDomain(forName: name)
    }
    try await waitUntil { controller.canEdit && !controller.isBusy }
    try await run(controller, worker, system, slot, defaults)
  }

  func waitUntil(_ condition: () -> Bool) async throws {
    let deadline = ContinuousClock.now + .seconds(3)
    while !condition() {
      guard ContinuousClock.now < deadline else { throw CocoaError(.coderValueNotFound) }
      try await Task.sleep(for: .milliseconds(10))
    }
  }

  private func keyEvent(
    _ code: Int, flags: NSEvent.ModifierFlags = [], character: String, repeats: Bool = false
  ) throws -> NSEvent {
    try #require(
      NSEvent.keyEvent(
        with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0,
        context: nil, characters: character, charactersIgnoringModifiers: character,
        isARepeat: repeats, keyCode: UInt16(code)))
  }

  private func storeCopy(for device: String, slot: Int, in defaults: UserDefaults) throws -> UInt16
  {
    let trigger = ShortcutTrigger.codes.upperBound
    let address = ShortcutAddress(device: device, profile: 0, slot: slot, shift: false)
    let record = ShortcutRecord(
      address: address, confirmed: .init(code: trigger, action: .preset(.copy)))
    defaults.set(try PropertyListEncoder().encode([record]), forKey: "shortcutBindings.v1")
    return trigger
  }

  @Test func recorderCapturesOneChordAndCancelsWithEscape() throws {
    let event = try keyEvent(kVK_ANSI_Z, flags: [.shift, .command], character: "Z")
    guard case .recorded(let chord) = ShortcutRecording.capture(event) else {
      Issue.record("Expected a recorded shortcut")
      return
    }
    #expect(chord.label == "⇧⌘Z")
    #expect(chord.keyCode == kVK_ANSI_Z)
    let escape = try keyEvent(kVK_Escape, character: "\u{1b}")
    let unmodified = try keyEvent(kVK_ANSI_Z, character: "z")
    let repeats = try keyEvent(kVK_ANSI_Z, flags: [.command], character: "z", repeats: true)
    #expect(ShortcutRecording.capture(escape) == .cancelled)
    #expect(ShortcutRecording.capture(unmodified) == .invalid)
    #expect(ShortcutRecording.capture(repeats) == .ignored)
  }

  @Test func permissionConflictAndStaleTargetStopBeforeWrite() async throws {
    try await withController { controller, worker, system, slot, _ in
      let target = try #require(controller.shortcutTarget(for: slot, shift: false))
      system.authorized = false
      await #expect(throws: ShortcutIssue.permission) {
        try await controller.saveShortcut(.preset(.copy), target: target)
      }
      #expect(system.requests == 0)
      controller.shortcuts.requestPermission()
      #expect(system.requests == 1)
      system.authorized = true
      system.unavailable = Set(ShortcutTrigger.codes)
      await #expect(throws: ShortcutIssue.conflict) {
        try await controller.saveShortcut(.preset(.copy), target: target)
      }
      #expect(await worker.applied.isEmpty)
      #expect(!controller.shortcuts.hasBindings)
      system.unavailable = []
      controller.apply(.profile(1))
      try await waitUntil { !controller.isBusy && controller.state?.profile == 1 }
      await #expect(throws: ShortcutIssue.stale) {
        try await controller.saveShortcut(.preset(.copy), target: target)
      }
      #expect(await worker.applied == [.profile(1)])
    }
  }

  @Test func rejectedWriteClearsIntentAndUncertainWriteCanBeReapplied() async throws {
    try await withController { controller, worker, system, slot, defaults in
      let target = try #require(controller.shortcutTarget(for: slot, shift: false))
      await worker.next(.disconnectedBeforeWrite)
      await #expect(throws: MouseIOError.self) {
        try await controller.saveShortcut(.preset(.copy), target: target)
      }
      #expect(await worker.applied.isEmpty)
      #expect(!controller.shortcuts.hasBindings)
      #expect(system.registered.isEmpty)

      await worker.next(.reject)
      await #expect(throws: MouseProtocolError.rejected) {
        try await controller.saveShortcut(.preset(.copy), target: target)
      }
      #expect(!controller.shortcuts.hasBindings)
      #expect(system.registered.isEmpty)
      #expect(await worker.applied.count == 1)

      await worker.next(.uncertain)
      await #expect(throws: MouseProtocolError.writeUncertain("Timeout")) {
        try await controller.saveShortcut(.preset(.copy), target: target)
      }
      let record = try #require(controller.shortcutRecord(for: slot.id, shift: false))
      let pending = try #require(record.pending)
      #expect(
        await worker.applied.last
          == .shortcutTrigger(slot: slot.id, code: pending.code, shift: false))
      #expect(record.confirmed == nil)
      #expect(system.registered.isEmpty)

      let restartedSystem = TestShortcutSystem()
      let restarted = ShortcutBindings(preferences: defaults, system: restartedSystem)
      restarted.start()
      #expect(restarted.record(at: record.address) == record)
      #expect(restartedSystem.registered.isEmpty)
      restarted.stop()

      let refreshed = try #require(controller.shortcutTarget(for: slot, shift: false))
      try await controller.saveShortcut(.preset(.copy), target: refreshed)
      #expect(controller.shortcutRecord(for: slot.id, shift: false)?.confirmed == pending)
      system.press(pending.code)
      #expect(system.sent.map(\.label) == ["⌘C"])
    }
  }

  @Test func avoidExistingFunctionKeysAndRestoreBindingsOnReconnect() async throws {
    try await withController { controller, worker, system, slot, _ in
      let otherSlot = try #require(controller.model?.buttonSlots.first { $0.id != slot.id })
      let f20 = ShortcutTrigger.codes.upperBound
      await worker.assignOrdinary(f20, slot: otherSlot.id)
      controller.refresh()
      try await waitUntil { !controller.isBusy && controller.state?.bindings[otherSlot.id] == f20 }

      let target = try #require(controller.shortcutTarget(for: slot, shift: false))
      try await controller.saveShortcut(.preset(.paste), target: target)
      let binding = try #require(controller.shortcutRecord(for: slot.id, shift: false)?.confirmed)
      #expect(binding.code != f20)
      #expect(system.registered == [binding.code])

      controller.setActive(false)
      await worker.connect(false)
      try await waitUntil { system.registered.isEmpty }
      await worker.connect(true)
      try await waitUntil { system.registered.contains(binding.code) && !controller.isBusy }
      system.press(binding.code)
      #expect(system.sent.map(\.label) == ["⌘V"])

      controller.apply(.binding(slot: slot.id, action: slot.sourceCode, shift: false))
      try await waitUntil { !controller.isBusy }
      #expect(!controller.shortcuts.hasBindings)
      #expect(system.registered.isEmpty)

      let refreshed = try #require(controller.shortcutTarget(for: slot, shift: false))
      try await controller.saveShortcut(.preset(.undo), target: refreshed)
      controller.resetBindings(target: refreshed.profile)
      try await waitUntil { !controller.isBusy }
      #expect(!controller.shortcuts.hasBindings)
      #expect(system.registered.isEmpty)
    }
  }

  @Test func savedShortcutFollowsVerifiedActiveProfile() throws {
    let model = try #require(MouseCatalog.direct(productID: 0x1B16))
    let slot = try #require(model.buttonSlots.first { $0.id == 3 })
    let otherSlot = try #require(model.buttonSlots.first { $0.id != slot.id })
    let name = "ShortcutTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let device = "mouse"
    let trigger = try storeCopy(for: device, slot: slot.id, in: defaults)
    let system = TestShortcutSystem()
    let bindings = ShortcutBindings(preferences: defaults, system: system)
    bindings.start()
    defer { bindings.stop() }
    bindings.updateConnections([(device, 1)], endpointIDs: [1])

    var profile2 = MouseState()
    profile2.profile = 1
    profile2.bindings[otherSlot.id] = otherSlot.sourceCode
    bindings.observe(profile2, model: model, device: device)
    #expect(system.registered.isEmpty)
    profile2.bindings[otherSlot.id] = trigger
    bindings.observe(profile2, model: model, device: device)
    #expect(system.registered.isEmpty)
    system.press(trigger)
    #expect(system.sent.isEmpty)

    var profile1 = MouseState()
    profile1.profile = 0
    profile1.bindings[slot.id] = trigger
    bindings.observe(profile1, model: model, device: device)
    #expect(system.registered == [trigger])
    system.press(trigger)
    #expect(system.sent.map(\.label) == ["⌘C"])

    // A new partial report takes precedence over a previous successful observation.
    var partial = profile1
    partial.bindings = [otherSlot.id: otherSlot.sourceCode]
    bindings.observe(partial, model: model, device: device)
    #expect(system.registered.isEmpty)
    bindings.observe(profile1, model: model, device: device)
    #expect(system.registered == [trigger])
    var unknown = profile1
    unknown.profile = nil
    bindings.observe(unknown, model: model, device: device)
    #expect(system.registered.isEmpty)

    bindings.observe(profile1, model: model, device: device)
    bindings.invalidateObservation(for: device)
    #expect(system.registered.isEmpty)
    bindings.observe(profile1, model: model, device: device)
    bindings.updateConnections([(device, 1), (device, 2)], endpointIDs: [1, 2])
    bindings.observe(profile1, model: model, device: device)
    #expect(system.registered.isEmpty)
    bindings.updateConnections([(device, 2)], endpointIDs: [2])
    #expect(system.registered.isEmpty)
    bindings.observe(profile1, model: model, device: device)
    #expect(system.registered == [trigger])
  }

  @Test func inactiveReceiverRetriesWithoutUSBChange() async throws {
    let model = try #require(MouseCatalog.omni(pairedProductID: 0x1B18))
    let slot = try #require(model.buttonSlots.first { $0.id == 3 })
    let mouse = AttachedMouse(model: model, registryID: 123, cacheID: "receiver")
    let worker = ShortcutDevices(mouse, paired: false)
    let system = TestShortcutSystem()
    let timer = ShortcutRereadTimer()
    let name = "ShortcutTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    let trigger = try storeCopy(for: mouse.cacheID, slot: slot.id, in: defaults)
    await worker.assignOrdinary(trigger, slot: slot.id)
    let controller = MouseController(
      worker: worker, preferences: defaults, shortcutSystem: system,
      waitForReread: { try await timer.wait(for: $0) })
    controller.setActive(false)
    let monitor = Task { await controller.monitor(arguments: ["SminthosTests"]) }
    defer {
      monitor.cancel()
      defaults.removePersistentDomain(forName: name)
    }

    try await waitUntil { timer.intervals == [.seconds(6)] }
    #expect(controller.state == nil)
    #expect(system.registered.isEmpty)
    #expect(await worker.discoveries == 1)
    await worker.setPaired(true)
    timer.advance()
    try await waitUntil { timer.intervals == [.seconds(6), .seconds(20)] }
    #expect(system.registered == [trigger])
    #expect(await worker.discoveries == 2)

    await worker.connect(false)
    try await waitUntil { controller.devices.isEmpty && timer.cancellations == 1 }
    #expect(system.registered.isEmpty)
    #expect(await worker.discoveries == 3)
    #expect(timer.intervals.count == 2)

    await worker.connect(true)
    try await waitUntil { timer.intervals.count == 3 }
    #expect(system.registered == [trigger])
    controller.apply(.binding(slot: slot.id, action: slot.sourceCode, shift: false))
    try await waitUntil { !controller.isBusy && timer.cancellations == 2 }
    #expect(!controller.shortcuts.hasBindings)
    #expect(system.registered.isEmpty)
    #expect(timer.intervals.count == 3)
  }

  @Test func previewDoesNotStartStoredBindings() async throws {
    #if DEBUG
      try await withController { controller, _, _, slot, defaults in
        let target = try #require(controller.shortcutTarget(for: slot, shift: false))
        try await controller.saveShortcut(.preset(.copy), target: target)
        let system = TestShortcutSystem()
        let preview = MouseController(preferences: defaults, shortcutSystem: system)
        await preview.monitor(arguments: ["SminthosTests", "--preview"])
        preview.shortcuts.requestPermission()
        #expect(preview.isDevelopmentPreview)
        #expect(!preview.shortcuts.hasBindings)
        #expect(system.registered.isEmpty && system.requests == 0 && system.sent.isEmpty)
      }
    #endif
  }

  @Test func speedShiftSharesTriggerAndSurvivesStandardResetAndCacheClear() async throws {
    try await withController(productID: 0x1AD0) { controller, _, system, slot, _ in
      let standard = try #require(controller.shortcutTarget(for: slot, shift: false))
      try await controller.saveShortcut(.preset(.copy), target: standard)
      let shifted = try #require(controller.shortcutTarget(for: slot, shift: true))
      try await controller.saveShortcut(.preset(.copy), target: shifted)
      let normalBinding = controller.shortcutRecord(for: slot.id, shift: false)?.confirmed
      let shiftBinding = try #require(
        controller.shortcutRecord(for: slot.id, shift: true)?.confirmed)
      #expect(normalBinding == shiftBinding)
      #expect(system.registered == [shiftBinding.code])

      controller.resetBindings(target: standard.profile)
      try await waitUntil { !controller.isBusy }
      controller.clearLocalBindingCache()
      #expect(controller.shortcutRecord(for: slot.id, shift: false) == nil)
      #expect(controller.shortcutRecord(for: slot.id, shift: true)?.confirmed == shiftBinding)
      #expect(controller.state?.shiftBindings[slot.id] == shiftBinding.code)
      system.press(shiftBinding.code)
      #expect(system.sent.map(\.label) == ["⌘C"])
    }
  }
}
