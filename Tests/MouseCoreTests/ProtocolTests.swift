import XCTest

@testable import MouseCore

final class ProtocolTests: XCTestCase {
  func testKerisReadIsNonMutatingAndPreservesUnknownSideBinding() throws {
    let mouse = try XCTUnwrap(MouseCatalog.omni(pairedProductID: 0x1B18))
    let usb = FixtureMouse(mouse)
    let state = try MouseSession(model: mouse, transport: usb).readState()
    XCTAssertEqual(state.profile, 0)
    XCTAssertEqual(state.dpiStage, 2)
    XCTAssertEqual(state.dpiCount, 4)
    XCTAssertEqual(state.dpi, [1: 400, 2: 800, 3: 1600, 4: 3200])
    XCTAssertEqual(state.dpiY, state.dpi)
    XCTAssertEqual(state.pollingRate, 1000)
    XCTAssertEqual(state.angle, -5)
    XCTAssertEqual(state.bindings[3], 0x01FF)
    XCTAssertEqual(state.dpiColors[2], MouseRGB(r: 16, g: 32, b: 48))
    XCTAssertEqual(state.lighting[0]?.color, MouseRGB(r: 128, g: 64, b: 32))
    XCTAssertEqual(state.battery, 84)
    XCTAssertEqual(state.warnings, [])
    XCTAssertTrue(usb.writes.isEmpty)
  }

  func testPollingRequiresBoosterAndReadbackAfterSave() throws {
    let mouse = try XCTUnwrap(MouseCatalog.omni(pairedProductID: 0x1B18))
    let usb = FixtureMouse(mouse)
    let ordinary = MouseSession(model: mouse, transport: usb)
    let state = try ordinary.readState()
    XCTAssertThrowsError(try ordinary.apply(.pollingRate(4000), to: state))
    XCTAssertTrue(usb.writes.isEmpty)
    usb.onWrite = { packet, fixture in
      if packet[1] == 0x51 { fixture.pages[0x400]?[13] = 0x53 }
      return packet
    }
    let result = try MouseSession(model: mouse, transport: usb, booster: true).apply(
      .pollingRate(4000), to: state)
    XCTAssertEqual(result.pollingRate, 4000)
    XCTAssertEqual(
      usb.writes.map { Array($0.prefix(6)) }, [[3, 0x51, 0x31, 4, 0, 5], [3, 0x50, 3, 0, 0, 0]])
    XCTAssertEqual(usb.reports.last?[1], 0x12)
  }

  func testStandardWritesRequireLiveZoneModeToBeOff() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1AD0))
    let usb = FixtureMouse(model)
    usb.page(0x14, values: [5: 0, 6: 3, 7: 15])
    let session = MouseSession(model: model, transport: usb)
    let initial = try session.readState()
    let changes: [MouseChange] = [
      .dpi(stage: 1, value: 800, color: nil), .dpiStage(1),
      .dpiCount(3), .deleteDPI(stage: 2), .pollingRate(500),
    ]
    XCTAssertEqual(initial.zoneMode, false)
    for change in changes { XCTAssertNoThrow(try session.validate(change, against: initial)) }

    usb.pages.removeValue(forKey: 0x1400)
    for change in changes { XCTAssertThrowsError(try session.apply(change, to: initial)) }
    XCTAssertTrue(usb.writes.isEmpty)

    usb.page(0x14, values: [5: 1, 6: 3, 7: 15])
    let enabled = try session.readState()
    XCTAssertEqual(enabled.zoneMode, true)
    for change in changes { XCTAssertThrowsError(try session.validate(change, against: enabled)) }

    usb.pages[0x1400]?[5] = 2
    let invalid = try session.readState()
    XCTAssertNil(invalid.zoneMode)
    XCTAssertThrowsError(try session.validate(.pollingRate(500), against: invalid))
    usb.pages[0x1400] = [model.reportID, 0x12, 0x14, 0, 0, 0]
    let partial = try session.readState()
    XCTAssertNil(partial.zoneMode)
    XCTAssertThrowsError(try session.apply(.pollingRate(500), to: initial))
    XCTAssertTrue(usb.writes.isEmpty)
  }

  func testVariableDPICountRequiresCompleteProfileReport() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1C69))
    let usb = FixtureMouse(model)
    let session = MouseSession(model: model, transport: usb)
    let initial = try session.readState()
    let profilePage = try XCTUnwrap(usb.pages[0])
    // Includes the current profile and stage but not the stage count.
    usb.pages[0] = Array(profilePage.prefix(13))
    let partial = try session.readState()
    XCTAssertEqual(partial.profile, initial.profile)
    XCTAssertEqual(partial.dpi, initial.dpi)
    XCTAssertNil(partial.dpiCount)
    XCTAssertNil(partial.dpiStage)
    let edit = MouseChange.dpi(stage: 4, value: 800, color: nil)
    XCTAssertThrowsError(try session.validate(edit, against: partial))
    XCTAssertThrowsError(try session.apply(edit, to: initial))
    XCTAssertTrue(usb.writes.isEmpty)
  }

  func testReadOnlyKerisReceiverRejectsSleepAndTruncatedResponses() throws {
    let mouse = try XCTUnwrap(MouseCatalog.omni(pairedProductID: 0x1B18))
    let usb = FixtureMouse(mouse)
    usb.pages = [0: [3, 0x12, 0, 0, 0, 8, 0, 7, 0, 0, 0, 0] + Array(repeating: 0, count: 52)]
    let session = MouseSession(model: mouse, transport: usb)
    XCTAssertThrowsError(try session.readState()) { error in
      guard case MouseProtocolError.asleep = error else {
        return XCTFail("Expected .asleep, got \(error)")
      }
    }
    usb.pages[0x700] = [3, 0x12, 7, 0]
    XCTAssertThrowsError(try session.readState())
    XCTAssertTrue(usb.writes.isEmpty)
  }

  func testSideButtonLittleEndianWriteRejectsUnverifiedReadback() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    let usb = FixtureMouse(model)
    let session = MouseSession(model: model, transport: usb)
    let state = try session.readState()
    let bind = MouseChange.binding(slot: 3, action: 0xE9 + 0x100, shift: false)
    XCTAssertThrowsError(try session.apply(bind, to: state)) { error in
      guard case MouseProtocolError.verification = error else {
        return XCTFail("Expected .verification, got \(error)")
      }
    }
    XCTAssertEqual(Array(usb.writes[0].prefix(9)), [0, 0x51, 0x21, 0, 0, 0xE4, 1, 0xE9, 1])
    usb.onWrite = { packet, fixture in
      if packet[1] == 0x51 {
        fixture.pages[0x500]?[11] = packet[7]
        fixture.pages[0x500]?[12] = packet[8]
      }
      return packet
    }
    XCTAssertEqual(try session.apply(bind, to: state).bindings[3], 0x01E9)
  }

  func testGuardedBindingRejectsChangedSideButtonBeforeWriting() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    let usb = FixtureMouse(model)
    let session = MouseSession(model: model, transport: usb)
    let previous = try session.readState()
    usb.pages[0x500]?[11] = 0xE9
    let change = MouseChange.guardedBinding(slot: 3, action: 0x006F, shift: false)
    XCTAssertThrowsError(try session.apply(change, to: previous)) { error in
      guard case MouseProtocolError.stale = error else {
        return XCTFail("Expected .stale, got \(error)")
      }
    }
    XCTAssertTrue(usb.writes.isEmpty)

    let current = try session.readState()
    usb.onWrite = { packet, fixture in
      if packet[1] == 0x51 {
        fixture.pages[0x500]?[11] = packet[7]
        fixture.pages[0x500]?[12] = packet[8]
      }
      return packet
    }
    let verified = try session.apply(change, to: current)
    XCTAssertEqual(verified.bindings[3], 0x006F)
    XCTAssertEqual(usb.writes.map { $0[2] }, [0x21, 0x03])
  }

  func testShortcutTriggerRejectsNewOccupantAndAllowsStableSharing() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    let usb = FixtureMouse(model)
    let session = MouseSession(model: model, transport: usb)
    let before = try session.readState()
    let change = MouseChange.shortcutTrigger(slot: 3, code: 0x006F, shift: false)

    // Another button acquires F20 after the app allocates it for slot 3.
    usb.pages[0x500]?[13] = 0x6F
    usb.pages[0x500]?[14] = 0
    XCTAssertThrowsError(try session.apply(change, to: before)) { error in
      XCTAssertEqual(error as? MouseProtocolError, .stale)
    }
    XCTAssertTrue(usb.writes.isEmpty)

    // Slot 4 now shares the shortcut. An unrelated edit to slot 5 can proceed independently.
    let shared = try session.readState()
    usb.pages[0x500]?[15] = 0xE5
    usb.onWrite = { packet, fixture in
      if packet[1] == 0x51 {
        fixture.pages[0x500]?[11] = packet[7]
        fixture.pages[0x500]?[12] = packet[8]
      }
      return packet
    }
    let verified = try session.apply(change, to: shared)
    XCTAssertEqual(verified.bindings[3], 0x006F)
    XCTAssertEqual(verified.bindings[4], 0x006F)
    XCTAssertEqual(verified.bindings[5], 0x01E5)
    XCTAssertEqual(usb.writes.map { Array($0[1...2]) }, [[0x51, 0x21], [0x50, 0x03]])
  }

  func testFirmwareRejectionNeverFlushesOrRetries() throws {
    let mouse = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    let usb = FixtureMouse(mouse)
    let session = MouseSession(model: mouse, transport: usb)
    let state = try session.readState()
    usb.onWrite = { _, _ in [0, 0xFF, 0xAA] }
    XCTAssertThrowsError(try session.apply(.pollingRate(500), to: state))
    XCTAssertEqual(usb.writes.count, 1)
  }

  func testMissingDPIColorAndChangedProfilePreventWrites() throws {
    let mouse = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    let usb = FixtureMouse(mouse)
    let session = MouseSession(model: mouse, transport: usb)
    usb.pages[0x403] = [0, 0x12, 4, 4, 0, 255, 0, 0]  // Wrong group, plausible color.
    let state = try session.readState()
    XCTAssertFalse(state.warnings.isEmpty)
    XCTAssertNil(state.dpiColors[2])
    XCTAssertThrowsError(try session.apply(.dpi(stage: 2, value: 750, color: nil), to: state))
    usb.pages[0]?[11] = 3
    XCTAssertThrowsError(try session.apply(.pollingRate(500), to: state)) { error in
      guard case MouseProtocolError.profileChanged = error else {
        return XCTFail("Expected .profileChanged, got \(error)")
      }
    }
    XCTAssertTrue(usb.writes.isEmpty)
  }

  func testIndependentAxesRemainReadableAndColorEditCannotOverwriteVerticalSensitivity() throws {
    let mouse = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    let usb = FixtureMouse(mouse)
    usb.pages[0x402]?[7] = 31
    let session = MouseSession(model: mouse, transport: usb)
    let state = try session.readState()
    XCTAssertEqual(state.dpi[1], 400)
    XCTAssertEqual(state.dpiY[1], 1600)
    let recolor = MouseChange.dpi(stage: 1, value: 400, color: MouseRGB(r: 1, g: 2, b: 3))
    XCTAssertThrowsError(try session.apply(recolor, to: state)) { error in
      guard case MouseProtocolError.independentDPI = error else {
        return XCTFail("Expected .independentDPI, got \(error)")
      }
    }
    XCTAssertTrue(usb.writes.isEmpty)
  }

  func testDPIWriteEncodesLittleEndianAndPreservesCurrentColor() throws {
    let mouse = try XCTUnwrap(MouseCatalog.omni(pairedProductID: 0x1B18))
    let usb = FixtureMouse(mouse)
    let session = MouseSession(model: mouse, transport: usb)
    let original = try session.readState()
    usb.onWrite = { packet, fixture in
      if packet[1] == 0x51 {
        for offset in [9, 11] {
          fixture.pages[0x402]?[offset] = packet[5]
          fixture.pages[0x402]?[offset + 1] = packet[6]
        }
      }
      return packet
    }
    let result = try session.apply(.dpi(stage: 2, value: 42_000, color: nil), to: original)
    XCTAssertEqual(Array(usb.writes[0].prefix(10)), [3, 0x51, 0x31, 1, 0, 0x47, 3, 16, 32, 48])
    XCTAssertEqual(result.dpi[2], 42_000)
    XCTAssertEqual(result.dpiY[2], 42_000)
  }

  func testDPIWriteCanSupplyANewColorWhenTheOldColorIsMissing() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    let usb = FixtureMouse(model)
    usb.pages.removeValue(forKey: 0x403)
    let session = MouseSession(model: model, transport: usb)
    let state = try session.readState()
    let dpi = try XCTUnwrap(state.dpi[1])
    XCTAssertNil(state.dpiColors[1])
    XCTAssertThrowsError(try session.apply(.dpi(stage: 1, value: dpi, color: nil), to: state))
    XCTAssertTrue(usb.writes.isEmpty)

    let color = MouseRGB(r: 22, g: 33, b: 44)
    usb.onWrite = { report, fixture in
      if report[1] == 0x51, report[2] == 0x31 {
        fixture.page(4, 3, values: [5: report[7], 6: report[8], 7: report[9]])
      }
      return report
    }
    let after = try session.apply(.dpi(stage: 1, value: dpi, color: color), to: state)
    XCTAssertEqual(after.dpiColors[1], color)
    XCTAssertEqual(usb.writes.map { $0[2] }, [0x31, 0x03])
  }

  func testUnknownEffectIsNotFoldedIntoOff() throws {
    let mouse = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    let usb = FixtureMouse(mouse)
    usb.pages[0x300]?[5] = 0x71
    let state = try MouseSession(model: mouse, transport: usb).readState()
    XCTAssertEqual(state.lighting[0]?.mode, 0x71)
  }

  func testRapidFireSetupPrecedesSaveAndVerifiesBinding() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    let usb = FixtureMouse(model)
    let session = MouseSession(model: model, transport: usb)
    let state = try session.readState()
    usb.onWrite = { packet, fixture in
      if packet[1] == 0x51 && packet[2] == 0x21 {
        fixture.pages[0x500]?[11] = packet[7]
        fixture.pages[0x500]?[12] = packet[8]
      }
      return packet
    }
    let result = try session.apply(
      .rapidFire(slot: 3, action: 0x01C1, left: 300, right: 0, middle: 500), to: state)
    XCTAssertEqual(result.bindings[3], 0x01C1)
    XCTAssertEqual(usb.writes.map { $0[2] }, [0x21, 0x22, 0x03])
    XCTAssertEqual(Array(usb.writes[1].prefix(11)), [0, 0x51, 0x22, 0, 0, 0x2C, 1, 0, 0, 0xF4, 1])
  }

  func testLightUpdatesAllZonesAndVerifiesCapabilities() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    let usb = FixtureMouse(model)
    let session = MouseSession(model: model, transport: usb)
    let state = try session.readState()
    usb.onWrite = { packet, fixture in
      if packet[1] == 0x51 {
        for index in 5...9 { fixture.pages[0x300]?[index] = packet[index] }
      }
      return packet
    }
    let setting = MouseLighting(mode: 0, brightness: 60, color: MouseRGB(r: 180, g: 5, b: 6))
    let result = try session.apply(.lighting(zone: 3, setting: setting), to: state)
    XCTAssertEqual(result.lighting[0], setting)
    XCTAssertEqual(Array(usb.writes[0].prefix(10)), [0, 0x51, 0x28, 3, 0, 0, 60, 180, 5, 6])
  }

  func testRandomLightingIgnoresUnusedRGBDuringPreflightAndVerification() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1877))
    let usb = FixtureMouse(model)
    usb.page(3, values: [5: 5, 6: 2, 7: 10, 10: 5, 11: 2, 12: 20, 15: 5, 16: 2, 17: 30, 22: 1])
    let session = MouseSession(model: model, transport: usb)
    let initial = try session.readState()
    usb.pages[0x300]?[7] = 90
    usb.onWrite = { packet, fixture in
      if packet[2] == 0x28 {
        for index in [6, 11, 16] { fixture.pages[0x300]?[index] = packet[6] }
        fixture.pages[0x300]?[22] = packet[11]
      }
      return packet
    }
    var setting = try XCTUnwrap(initial.lighting[0])
    setting.brightness = 3
    let refreshed = try session.apply(.lighting(zone: 3, setting: setting), to: initial)
    XCTAssertEqual(refreshed.lighting[0]?.color.r, 90)
    XCTAssertEqual(refreshed.lighting[0]?.brightness, 3)
    setting.random = false
    XCTAssertThrowsError(try session.apply(.lighting(zone: 3, setting: setting), to: refreshed)) {
      error in
      guard case MouseProtocolError.verification = error else {
        return XCTFail("Expected .verification, got \(error)")
      }
    }
  }

  func testTUFModelUsesLegacyPerformancePageAndCommandOffsets() throws {
    let mouse = try XCTUnwrap(MouseCatalog.direct(productID: 0x1898))
    let usb = FixtureMouse(mouse)
    usb.pages[0x400]?[9] = 2
    usb.pages[0x400]?[11] = 6
    usb.pages[0x400]?[13] = 1
    let session = MouseSession(model: mouse, transport: usb)
    let state = try session.readState()
    XCTAssertEqual(state.pollingRate, 500)
    XCTAssertEqual(state.debounce, 6)
    XCTAssertEqual(state.snapping, true)
    usb.onWrite = { packet, fixture in
      if packet[1] == 0x51 { fixture.pages[0x400]?[9] = packet[5] }
      return packet
    }
    _ = try session.apply(.pollingRate(250), to: state)
    XCTAssertEqual(Array(usb.writes[0].prefix(6)), [0, 0x51, 0x31, 2, 0, 1])
  }

  func testChakramMultipleBindingPagesAndLocalWriteOnlySlot() throws {
    let mouse = try XCTUnwrap(MouseCatalog.direct(productID: 0x1A1A))
    let usb = FixtureMouse(mouse)
    usb.page(5, 1, values: [9: 0xEA, 10: 1, 11: 0xEB, 12: 1, 13: 0xEC, 14: 1, 15: 0xED, 16: 1])
    let session = MouseSession(model: mouse, transport: usb)
    let state = try session.readState()
    XCTAssertNil(state.bindings[6])
    XCTAssertEqual(state.bindings[3], 0x01E6)  // Group 0 skips two positions.
    XCTAssertEqual(state.bindings[10], 0x01EA)
    XCTAssertEqual(state.bindings[13], 0x01ED)
    let changed = try session.apply(.binding(slot: 6, action: 0x01D2, shift: false), to: state)
    XCTAssertEqual(changed.bindings[6], 0x01D2)
    // A fresh device read cannot return this setting.
    XCTAssertNil(try session.readState().bindings[6])
  }

  func testInvalidRapidFireIntervalsAndShiftRecursionHaveNoSideEffects() throws {
    let mouse = try XCTUnwrap(MouseCatalog.direct(productID: 0x1AD0))
    let usb = FixtureMouse(mouse)
    let session = MouseSession(model: mouse, transport: usb)
    let state = try session.readState()
    XCTAssertThrowsError(
      try session.apply(
        .rapidFire(slot: 3, action: 0x01C1, left: -1, right: 0, middle: 0), to: state))
    XCTAssertThrowsError(try session.apply(.binding(slot: 3, action: 0xFD, shift: true), to: state))
    XCTAssertTrue(usb.writes.isEmpty)
  }
}
