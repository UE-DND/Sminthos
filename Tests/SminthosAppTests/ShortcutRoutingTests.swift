import AppKit
import Carbon
import MouseCore
import Testing

@testable import Sminthos

@MainActor
struct ShortcutRoutingTests {
  @Test func ordinaryTriggersOnAnotherMouseRemainReservedAcrossIncompleteReadings() throws {
    let model = try #require(MouseCatalog.direct(productID: 0x1AD0))
    let firstSlot = try #require(model.buttonSlots.first)
    let secondSlot = try #require(model.buttonSlots.first { $0.id != firstSlot.id })
    let name = "ShortcutRoutingTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let system = TestShortcutSystem()
    let bindings = ShortcutBindings(preferences: defaults, system: system)
    bindings.start()
    defer { bindings.stop() }
    bindings.updateConnections([("A", 1), ("B", 2)], endpointIDs: [1, 2])

    func bind(_ action: ShortcutAction, slot: Int) throws -> UInt16 {
      let address = ShortcutAddress(device: "A", profile: 0, slot: slot, shift: false)
      let binding = try bindings.stage(action, at: address)
      try bindings.confirm(binding, at: address)
      return binding.code
    }
    let trigger = try bind(.preset(.copy), slot: firstSlot.id)
    let other = try bind(.preset(.paste), slot: secondSlot.id)
    var a = MouseState()
    a.profile = 0
    a.bindings = [firstSlot.id: trigger, secondSlot.id: other]
    bindings.observe(a, model: model, device: "A")
    #expect(system.registered == [trigger, other])

    var b = MouseState()
    b.profile = 0
    b.bindings[firstSlot.id] = trigger
    bindings.observe(b, model: model, device: "B")
    #expect(system.registered == [other])
    b.bindings.removeAll()
    bindings.observe(b, model: model, device: "B")
    #expect(system.registered == [other])
    bindings.invalidateObservation(for: "B")
    #expect(system.registered == [other])
    system.press(trigger)
    #expect(system.sent.isEmpty)

    b.profile = 1
    bindings.observe(b, model: model, device: "B")
    #expect(system.registered == [trigger, other])
    b.profile = 0
    bindings.observe(b, model: model, device: "B")
    #expect(system.registered == [other])
    b.bindings[firstSlot.id] = firstSlot.sourceCode
    bindings.observe(b, model: model, device: "B")
    #expect(system.registered == [trigger, other])

    b.shiftBindings[firstSlot.id] = trigger
    bindings.observe(b, model: model, device: "B")
    #expect(system.registered == [other])
    b.bindings[firstSlot.id] = 0xFD
    bindings.observe(b, model: model, device: "B")
    #expect(system.registered == [trigger, other])
    b.bindings[firstSlot.id] = trigger
    bindings.observe(b, model: model, device: "B")
    bindings.updateConnections([("A", 1), ("B", 2), ("B", 3)], endpointIDs: [1, 2, 3])
    #expect(system.registered == [other])
    bindings.updateConnections([("A", 1)], endpointIDs: [1])
    #expect(system.registered == [trigger, other])
  }

  @Test func connectedReceiverKeepsOrdinaryKeysReservedWhilePairingIsUnresolved() throws {
    let model = try #require(MouseCatalog.omni(pairedProductID: 0x1B18))
    let name = "ShortcutRoutingTests.\(UUID())"
    let defaults = try #require(UserDefaults(suiteName: name))
    defer { defaults.removePersistentDomain(forName: name) }
    let system = TestShortcutSystem()
    let bindings = ShortcutBindings(preferences: defaults, system: system)
    bindings.start()
    defer { bindings.stop() }

    let connected: [(cacheID: String, registryID: UInt64)] = [("A", 1), ("receiver/mouse", 2)]
    bindings.updateConnections(connected, endpointIDs: [1, 2])
    let address = ShortcutAddress(device: "A", profile: 0, slot: 0, shift: false)
    let copy = try bindings.stage(.preset(.copy), at: address)
    try bindings.confirm(copy, at: address)
    let receiverAddress = ShortcutAddress(
      device: "receiver/mouse", profile: 0, slot: 1, shift: false)
    let paste = try bindings.stage(.preset(.paste), at: receiverAddress)
    try bindings.confirm(paste, at: receiverAddress)
    var a = MouseState()
    a.profile = 0
    a.bindings = [0: copy.code]
    bindings.observe(a, model: model, device: "A")
    var receiver = a
    receiver.bindings[1] = paste.code
    bindings.observe(receiver, model: model, device: "receiver/mouse")
    #expect(system.registered == [paste.code])

    bindings.updateConnections([("A", 1)], endpointIDs: [1, 2])
    #expect(system.registered.isEmpty)
    bindings.updateConnections(connected, endpointIDs: [1, 2])
    #expect(system.registered.isEmpty)
    bindings.observe(receiver, model: model, device: "receiver/mouse")
    #expect(system.registered == [paste.code])

    bindings.updateConnections([("A", 1)], endpointIDs: [1, 2])
    bindings.updateConnections([("A", 1), ("receiver/differentModel", 2)], endpointIDs: [1, 2])
    #expect(system.registered == [copy.code])
    bindings.updateConnections(connected, endpointIDs: [1, 2])
    bindings.observe(receiver, model: model, device: "receiver/mouse")
    bindings.updateConnections([("A", 1)], endpointIDs: [1, 2])
    #expect(system.registered.isEmpty)
    bindings.updateConnections([("A", 1)], endpointIDs: [1])
    #expect(system.registered == [copy.code])
  }

  @Test func synthesizedKeystrokesPreserveQuartzKeyFlags() throws {
    let source = try #require(CGEventSource(stateID: .privateState))
    let keys: [(Int, CGEventFlags)] = [
      (kVK_ANSI_1, []), (kVK_ANSI_Keypad1, .maskNumericPad), (kVK_F1, .maskSecondaryFn),
      (kVK_LeftArrow, [.maskNumericPad, .maskSecondaryFn]),
      (kVK_Help, [.maskHelp, .maskSecondaryFn]),
    ]
    for (key, keyFlags) in keys {
      let chord = ShortcutChord(keyCode: UInt16(key), modifiers: .command, keyLabel: "Key")
      let events = MacShortcutSystem.keyEvents(
        for: chord, source: source, physicalFlags: [.maskCommand, .maskShift])
      #expect(events.map(\.type) == [.keyDown, .keyUp])
      for event in events {
        #expect(event.getIntegerValueField(.keyboardEventKeycode) == Int64(key))
        #expect(event.flags == keyFlags.union(.maskCommand))
      }
    }
  }
}
