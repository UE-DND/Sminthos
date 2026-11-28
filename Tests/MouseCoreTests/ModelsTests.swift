import MouseCore
import XCTest

final class ModelsTests: XCTestCase {
  func testOnlyRegisteredMouseVariantsResolve() throws {
    XCTAssertEqual(MouseCatalog.all.count, 71)
    XCTAssertEqual(Set(MouseCatalog.all.map(\.id)).count, 71)
    XCTAssertEqual(MouseCatalog.all.filter(\.isOmni).count, 9)
    XCTAssertNil(MouseCatalog.direct(productID: 0x1ACE))
    XCTAssertNil(MouseCatalog.direct(productID: 0x185B))  // Unregistered Strix Evolve
    XCTAssertNil(MouseCatalog.direct(productID: 0x1C7F))  // Bulwark Dock
    XCTAssertNil(MouseCatalog.direct(productID: 0x1891))  // Balteus mouse pad
    for model in MouseCatalog.all where !model.isOmni {
      let resolved = try XCTUnwrap(
        MouseCatalog.direct(productID: model.productID, productName: model.name))
      XCTAssertEqual(resolved, model)
    }
  }

  func testOmniResolvesSecondPairAndRejectsIncompleteOrUnrelatedReports() {
    // A keyboard is first and the Keris II Ace is second.
    let reply: [UInt8] = [1, 0xA0, 0, 0, 0, 0x85, 0x1A, 0, 0, 0x18, 0x1B, 0, 0]
    XCTAssertEqual(MouseCatalog.resolveOmni(pairList: reply)?.id, "KerisAceIIOmni")
    XCTAssertEqual(
      MouseCatalog.omni(pairedProductID: 0x1B1A), MouseCatalog.omni(pairedProductID: 0x1B18))
    XCTAssertNil(MouseCatalog.direct(productID: 0x1B18))
    XCTAssertNil(MouseCatalog.resolveOmni(pairList: Array(reply.dropLast())))
    var unrelated = reply
    unrelated[1] = 0x12
    XCTAssertNil(MouseCatalog.resolveOmni(pairList: unrelated))
    var terminator = reply
    terminator[5] = 0
    terminator[6] = 0
    XCTAssertNil(MouseCatalog.resolveOmni(pairList: terminator))
  }

  func testKerisAceFeaturesAndBoosterRates() throws {
    let mouse = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    XCTAssertEqual(mouse.name, "ROG Keris II Ace (Wired)")
    XCTAssertFalse(mouse.wireless)
    XCTAssertEqual(mouse.maxDPI, 42_000)
    XCTAssertEqual(mouse.dpiStep, 50)
    XCTAssertEqual(mouse.dpiCount, 4)
    XCTAssertEqual(mouse.profileCount, 5)
    XCTAssertTrue(mouse.hasXYDPI)
    XCTAssertFalse(mouse.canChangeDPICount)
    XCTAssertEqual(mouse.pollingRates(booster: false), [125, 250, 500, 1000])
    let receiver = try XCTUnwrap(MouseCatalog.omni(pairedProductID: 0x1B18))
    XCTAssertEqual(receiver.reportID, 3)
    XCTAssertEqual(receiver.packetSize, 64)
    XCTAssertEqual(receiver.pollingRates(booster: true).suffix(3), [2000, 4000, 8000])
    XCTAssertEqual(mouse.buttonSlots[3].sourceCode, 0x01E4)
    XCTAssertEqual(mouse.buttonSlots[4].sourceCode, 0x01E5)
    XCTAssertTrue(mouse.supportsBinding(0x68))
    XCTAssertEqual(mouse.bindingName(for: 0x68), "F13")
    XCTAssertFalse(mouse.supportsBinding(0xFD))
  }

  func testVariantSpecificLimitsAndLighting() throws {
    let extreme = try XCTUnwrap(
      MouseCatalog.direct(productID: 0x1AD0, productName: "ROG harpe extreme"))
    let ace = try XCTUnwrap(MouseCatalog.direct(productID: 0x1AD0, productName: "ROG HARPE II ACE"))
    XCTAssertEqual(extreme.dpiStep, 1)
    XCTAssertEqual(extreme.maxDPI, 65_000)
    XCTAssertTrue(extreme.isKind(of: "HarpeIIAceWired"))
    XCTAssertTrue(ace.hasSpeedShift)
    XCTAssertTrue(ace.supportsBinding(0xFD))
    XCTAssertNotEqual(extreme.id, ace.id)
    let origin = try XCTUnwrap(MouseCatalog.omni(pairedProductID: 0x1C0E))
    XCTAssertTrue(origin.canChangeDPICount)
    XCTAssertEqual(origin.lightingModes(for: 1), origin.lightingModes(for: 3))
    let regular = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    XCTAssertFalse(regular.lightingModes(for: 0).contains(6))
    XCTAssertTrue(regular.lightingModes(for: 3).contains(6))
    let md200 = try XCTUnwrap(MouseCatalog.direct(productID: 0x1A24))
    XCTAssertEqual(md200.pollingRates(booster: true), [125, 250])
    XCTAssertEqual(md200.lightingModes(for: 3), [])
    for pid in [0x1960, 0x1949] {
      XCTAssertEqual(MouseCatalog.direct(productID: pid)?.batteryStep, 25)
    }
  }

  func testFixedAndConfigurableDPIStageCounts() throws {
    let fixed = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    let configurable = try XCTUnwrap(MouseCatalog.direct(productID: 0x1C69))
    var state = MouseState()
    XCTAssertEqual(state.activeDPICount(for: fixed), fixed.dpiCount)
    XCTAssertNil(state.activeDPICount(for: configurable))
    for invalid in [1, configurable.dpiCount + 1] {
      state.dpiCount = invalid
      XCTAssertNil(state.activeDPICount(for: configurable))
    }
    state.dpiCount = 2
    XCTAssertEqual(state.activeDPICount(for: configurable), 2)
  }

  func testStandardPerformanceRestrictionUsesModelSupportAndLiveZoneMode() throws {
    let supported = try XCTUnwrap(MouseCatalog.direct(productID: 0x1AD0))
    let ordinary = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    var state = MouseState()
    XCTAssertNil(state.standardPerformanceRestriction(for: ordinary))
    XCTAssertEqual(state.standardPerformanceRestriction(for: supported), .zoneModeUnread)
    state.zoneMode = true
    XCTAssertEqual(state.standardPerformanceRestriction(for: supported), .zoneModeEnabled)
    state.zoneMode = false
    XCTAssertNil(state.standardPerformanceRestriction(for: supported))
  }

  func testLinkedDPIReportsWhichAxisIsMissingOrIndependent() throws {
    let xy = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    let singleAxis = try XCTUnwrap(MouseCatalog.direct(productID: 0x1910))
    var state = MouseState()
    XCTAssertEqual(state.linkedDPI(at: 2, for: xy), .failure(.missingX))
    state.dpi[2] = 1600
    XCTAssertEqual(state.linkedDPI(at: 2, for: singleAxis), .success(1600))
    XCTAssertEqual(state.linkedDPI(at: 2, for: xy), .failure(.missingY))
    state.dpiY[2] = 800
    XCTAssertEqual(state.linkedDPI(at: 2, for: xy), .failure(.independentAxes))
    state.dpiY[2] = 1600
    XCTAssertEqual(state.linkedDPI(at: 2, for: xy), .success(1600))
  }

  func testMultigroupAndWriteOnlyButtonTables() throws {
    let chakramX = try XCTUnwrap(MouseCatalog.direct(productID: 0x1A18))
    XCTAssertEqual(
      chakramX.buttonSlots.map(\.readPosition), [0, 1, 2, 5, 6, 7, nil, nil, nil, nil, 2, 3, 4, 5])
    XCTAssertEqual(chakramX.buttonSlots[10].readGroup, 1)
    XCTAssertTrue(chakramX.supportsBinding(0x01DB))
    XCTAssertFalse(chakramX.supportsBinding(0x01C0))
    let spatha = try XCTUnwrap(MouseCatalog.direct(productID: 0x1979))
    XCTAssertEqual(spatha.buttonSlots.suffix(6).map(\.readPosition), [0, 1, 2, 3, 4, 5])
    XCTAssertTrue(spatha.supportsBinding(0x01EF))
    let chakram = try XCTUnwrap(MouseCatalog.direct(productID: 0x18E5))
    XCTAssertEqual(chakram.buttonSlots.count, 12)
    XCTAssertTrue(chakram.buttonSlots.suffix(4).allSatisfy { $0.readGroup == nil })
    for mouse in MouseCatalog.all {
      let allActions = mouse.bindingGroups.flatMap(\.actions)
      XCTAssertEqual(Set(allActions.map(\.code)).count, allActions.count, mouse.id)
      XCTAssertTrue(mouse.buttonSlots.allSatisfy { mouse.supportsBinding($0.sourceCode) }, mouse.id)
    }
  }
}
