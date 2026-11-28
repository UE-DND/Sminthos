import XCTest

@testable import MouseCore

final class BatchWriteTests: XCTestCase {
  func testImportStopsBeforeOverwritingAnExternalPowerChange() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    let usb = FixtureMouse(model)
    let session = MouseSession(model: model, transport: usb)
    let original = try session.readState()
    var desired = original
    var light = try XCTUnwrap(original.lighting[0])
    light.brightness = 30
    desired.lighting[0] = light
    desired.lowBattery = 30
    let file = try GMPProfile.encode(desired, model: model)
    let changes = try GMPProfile.changes(from: file, for: model, current: original, booster: false)
    XCTAssertEqual(changes, [.lighting(zone: 3, setting: light), .power(off: 3, warning: 30)])

    var lightingWasWritten = false
    usb.onWrite = { report, fixture in
      switch (report[1], report[2]) {
      case (0x51, 0x28):
        fixture.pages[0x300]?[6] = report[6]
        lightingWasWritten = true
      case (0x50, 0x03) where lightingWasWritten:
        fixture.pages[0x700]?[6] = 1  // Another writer changes sleep before the lighting readback.
        lightingWasWritten = false
      case (0x51, 0x37):
        fixture.pages[0x700]?[6] = report[5]
        fixture.pages[0x700]?[7] = report[7]
      default: break
      }
      return report
    }
    XCTAssertThrowsError(try session.apply(changes, to: original)) { error in
      guard let partial = error as? PartialMouseWriteError,
        case MouseProtocolError.stale = partial.underlying
      else { return XCTFail("Expected a partial write caused by a stale setting, got \(error)") }
      XCTAssertEqual(partial.applied, 1)
      XCTAssertEqual(partial.total, 2)
    }
    let after = try session.readState()
    XCTAssertEqual(after.powerOff, 1)
    XCTAssertEqual(after.lowBattery, original.lowBattery)
    XCTAssertEqual(after.lighting[0]?.brightness, 30)
    XCTAssertEqual(usb.writes.map { $0[2] }, [0x28, 0x03])
  }

  func testRepeatedEditsOfTheSameFieldAdvanceTheExpectedValue() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    let usb = FixtureMouse(model)
    let session = MouseSession(model: model, transport: usb)
    let initial = try session.readState()
    usb.onWrite = { report, fixture in
      if report[2] == 0x37 {
        fixture.pages[0x700]?[6] = report[5]
        fixture.pages[0x700]?[7] = report[7]
        fixture.pages[0x700]?[5] = 85
      }
      return report
    }
    let result = try session.apply(
      [.power(off: 1, warning: 20), .power(off: 1, warning: 30)], to: initial)
    XCTAssertEqual(result.powerOff, 1)
    XCTAssertEqual(result.lowBattery, 30)
    XCTAssertEqual(result.battery, 85)
    XCTAssertEqual(usb.writes.map { $0[2] }, [0x37, 0x03, 0x37, 0x03])
  }

  func testEditingOneDPIStageDoesNotAcceptAnExternalChangeToAnother() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    let usb = FixtureMouse(model)
    let session = MouseSession(model: model, transport: usb)
    let initial = try session.readState()
    usb.onWrite = { report, fixture in
      if report[1] == 0x51, report[2] == 0x31, report[3] == 0 {
        for offset in [5, 7] {
          fixture.pages[0x402]?[offset] = report[5]
          fixture.pages[0x402]?[offset + 1] = report[6]
        }
        fixture.pages[0x403]?[8] = 65  // The color of stage two changes independently.
      }
      return report
    }
    let changes: [MouseChange] = [
      .dpi(stage: 1, value: 800, color: nil), .dpi(stage: 2, value: 1200, color: nil),
    ]
    XCTAssertThrowsError(try session.apply(changes, to: initial)) { error in
      guard let partial = error as? PartialMouseWriteError,
        case MouseProtocolError.stale = partial.underlying
      else { return XCTFail("Expected a stale DPI stage, got \(error)") }
      XCTAssertEqual(partial.applied, 1)
    }
    XCTAssertEqual(usb.writes.map { $0[2] }, [0x31, 0x03])
  }

  func testOnlySwitchingToADifferentProfileEstablishesANewBaseline() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    for target in [0, 1] {
      let usb = FixtureMouse(model)
      let session = MouseSession(model: model, transport: usb)
      let initial = try session.readState()
      usb.onWrite = { report, fixture in
        switch (report[1], report[2]) {
        case (0x50, 0x02):
          fixture.pages[0]?[11] = report[3]
          fixture.pages[0x700]?[6] = 1
        case (0x51, 0x37): fixture.pages[0x700]?[7] = report[7]
        default: break
        }
        return report
      }
      let changes: [MouseChange] = [.profile(target), .power(off: 1, warning: 30)]
      if target == 0 {
        XCTAssertThrowsError(try session.apply(changes, to: initial)) { error in
          guard let partial = error as? PartialMouseWriteError,
            case MouseProtocolError.stale = partial.underlying
          else { return XCTFail("Expected a stale power setting, got \(error)") }
        }
        XCTAssertEqual(usb.writes.map { $0[2] }, [0x02, 0x03])
      } else {
        let result = try session.apply(changes, to: initial)
        XCTAssertEqual(result.profile, target)
        XCTAssertEqual(result.lowBattery, 30)
        XCTAssertEqual(usb.writes.map { $0[2] }, [0x02, 0x03, 0x37, 0x03])
      }
    }
  }

  func testEmptyBatchDoesNoIOAndFirstFirmwareRejectionStopsImmediately() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    let usb = FixtureMouse(model)
    let session = MouseSession(model: model, transport: usb)
    let original = try session.readState()
    usb.reports.removeAll()
    XCTAssertEqual(try session.apply([], to: original), original)
    XCTAssertTrue(usb.reports.isEmpty)

    usb.onWrite = { _, _ in [model.reportID, 0xFF, 0xAA] }
    XCTAssertThrowsError(
      try session.apply([.pollingRate(500), .power(off: 3, warning: 30)], to: original)
    ) { error in
      guard case MouseProtocolError.rejected = error else {
        return XCTFail("Expected rejection, got \(error)")
      }
    }
    XCTAssertEqual(usb.writes.map { $0[2] }, [0x31])
  }
}
