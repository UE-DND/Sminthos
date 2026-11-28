import MouseCore
import XCTest

final class PerformanceLayoutTests: XCTestCase {
  func testPugioCombinesTheEarlyPollingOffsetWithStandardWriteKeys() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1846))
    let usb = FixtureMouse(model)
    usb.page(4, values: [5: 7, 7: 15, 9: 2, 13: 3, 17: 1])
    let session = MouseSession(model: model, transport: usb)
    let initial = try session.readState()
    XCTAssertEqual(initial.pollingRate, 500)
    XCTAssertEqual(initial.snapping, true)
    XCTAssertTrue(usb.writes.isEmpty)

    usb.onWrite = { packet, fixture in
      if packet[1] == 0x51 {
        switch packet[3] {
        case 0x04: fixture.pages[0x400]?[9] = packet[5]
        case 0x06: fixture.pages[0x400]?[17] = packet[5]
        default: XCTFail("Unexpected Pugio command key \(packet[3])")
        }
      }
      return packet
    }
    let changed = try session.apply(.pollingRate(250), to: initial)
    XCTAssertEqual(changed.pollingRate, 250)
    XCTAssertEqual(try session.apply(.snapping(false), to: changed).snapping, false)
    XCTAssertEqual(
      usb.writes.map { Array($0.prefix(6)) },
      [
        [0, 0x51, 0x31, 0x04, 0, 1], [0, 0x50, 3, 0, 0, 0],
        [0, 0x51, 0x31, 0x06, 0, 0], [0, 0x50, 3, 0, 0, 0],
      ])
  }

  func testGladiusOriginVariantAndGladiusCoreUseDifferentPerformanceLayouts() throws {
    // The PNK LTD inherits the Gladius II Origin layout. The II Core inherits Strix Impact II.
    for (pid, rate, snapping, debounce, key, offset) in [
      (0x18CD, 500, true, 6, UInt8(0x03), 11), (0x18DD, 250, false, 3, UInt8(0x05), 15),
    ] {
      let model = try XCTUnwrap(MouseCatalog.direct(productID: pid))
      let usb = FixtureMouse(model)
      usb.page(4, values: [5: 7, 7: 15, 9: 2, 11: 6, 13: 1, 15: 3, 17: 0])
      let session = MouseSession(model: model, transport: usb)
      let initial = try session.readState()
      XCTAssertEqual(initial.pollingRate, rate, model.id)
      XCTAssertEqual(initial.snapping, snapping, model.id)
      XCTAssertEqual(initial.debounce, debounce, model.id)
      usb.onWrite = { packet, fixture in
        if packet[1] == 0x51 { fixture.pages[0x400]?[offset] = packet[5] }
        return packet
      }
      XCTAssertEqual(try session.apply(.debounce(5), to: initial).debounce, 5, model.id)
      XCTAssertEqual(
        usb.writes.map { Array($0.prefix(6)) },
        [
          [0, 0x51, 0x31, key, 0, 5], [0, 0x50, 3, 0, 0, 0],
        ], model.id)
    }
  }

  func testTUFGenerationsUseDifferentDPIStageNumbering() throws {
    for (pid, first, fourth) in [(0x1910, UInt8(1), UInt8(4)), (0x1A9B, 0, 3)] {
      let model = try XCTUnwrap(MouseCatalog.direct(productID: pid))
      let usb = FixtureMouse(model)
      let session = MouseSession(model: model, transport: usb)
      usb.pages[0]?[12] = 0xFF
      XCTAssertNil(try session.readState().dpiStage, model.id)
      usb.pages[0]?[12] = first
      let initial = try session.readState()
      XCTAssertEqual(initial.dpiStage, 1, model.id)
      XCTAssertTrue(usb.writes.isEmpty)
      usb.onWrite = { packet, fixture in
        if packet[1] == 0x51 { fixture.pages[0]?[12] = packet[5] }
        return packet
      }
      XCTAssertEqual(try session.apply(.dpiStage(4), to: initial).dpiStage, 4, model.id)
      XCTAssertEqual(
        usb.writes.map { Array($0.prefix(6)) },
        [
          [0, 0x51, 0x31, 0x09, 0, fourth], [0, 0x50, 3, 0, 0, 0],
        ], model.id)
      XCTAssertEqual(usb.reports.last?[1], 0x12)
    }
  }

  func testStrixCarryReadsItsEarlierProfileAndDPIStageOffsets() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x18B4))
    let usb = FixtureMouse(model)
    usb.page(7, values: [5: 1, 7: 3, 10: 0])
    usb.page(0, values: [10: 2, 11: 1, 12: 0])
    let session = MouseSession(model: model, transport: usb)
    let state = try session.readState()
    XCTAssertEqual(state.profile, 2)
    XCTAssertEqual(state.dpiStage, 1)
    XCTAssertThrowsError(try session.apply(.dpiStage(2), to: state))
    XCTAssertTrue(usb.writes.isEmpty)
  }
}
