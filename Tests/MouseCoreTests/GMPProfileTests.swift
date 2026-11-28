import Foundation
import MouseCore
import XCTest

final class GMPProfileTests: XCTestCase {
  // Windows Export() layout: ARGB is serialized little-endian, angle is signed Int16,
  // debounce precedes two independent little-endian Int32s.
  private let windowsProfile = Data([
    0x47, 0x4D, 0x50, 0x31,
    0, 25, 0, 0, 0, 0x33, 0x22, 0x11, 0xFF, 0, 7, 0,
    20, 0, 0, 0, 3, 1,
    0x20, 0x03, 0, 0, 0x33, 0x22, 0x11, 0xFF,
    0x40, 0x06, 0, 0, 0x33, 0x22, 0x11, 0xFF,
    0x80, 0x0C, 0, 0, 0x33, 0x22, 0x11, 0xFF,
    0x00, 0x19, 0, 0, 0x33, 0x22, 0x11, 0xFF,
    3, 1, 0xF1, 0xFF, 5, 4, 0, 0, 0, 7, 0, 0, 0,
  ])

  private func sample(for model: MouseModel) -> MouseState {
    let color = MouseRGB(r: 0x11, g: 0x22, b: 0x33)
    var state = MouseState()
    state.profile = 2
    state.pollingRate = 1000
    state.dpiCount = model.dpiCount
    state.dpi = [1: 800, 2: 1600, 3: 3200, 4: 6400]
    if model.hasXYDPI { state.dpiY = state.dpi }
    for stage in 1...model.dpiCount { state.dpiColors[stage] = color }
    for zone in model.lightingZones {
      state.lighting[zone] = .init(mode: 0, brightness: 25, color: color)
    }
    state.lowBattery = 20
    state.powerOff = 3
    state.liftOff = 1
    state.snapping = true
    state.angle = -15
    state.debounce = 5
    state.acceleration = 4
    state.deceleration = 7
    return state
  }

  func testIndependentWindowsByteFixtureAndDebounceOffset() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1A94))
    var state = sample(for: model)
    XCTAssertEqual(try GMPProfile.encode(state, model: model), windowsProfile)
    XCTAssertEqual(
      try GMPProfile.changes(from: windowsProfile, for: model, current: state, booster: false), [])
    state.debounce = 2
    state.acceleration = 3
    state.deceleration = 2
    state.angle = -2
    XCTAssertEqual(
      try GMPProfile.changes(from: windowsProfile, for: model, current: state, booster: false),
      [.angle(-15), .debounce(5), .acceleration(4), .deceleration(7)])
  }

  func testRejectsIncompleteReadsAndEntireInvalidPlan() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1A94))
    var state = sample(for: model)
    state.lighting = [:]
    XCTAssertThrowsError(try GMPProfile.encode(state, model: model))
    XCTAssertThrowsError(
      try GMPProfile.changes(from: windowsProfile, for: model, current: state, booster: false))
    state = sample(for: model)
    state.dpiY[1] = 1200
    XCTAssertThrowsError(try GMPProfile.encode(state, model: model))
    state = sample(for: model)
    state.dpiY.removeValue(forKey: 4)
    XCTAssertThrowsError(try GMPProfile.encode(state, model: model))
    state = sample(for: model)
    state.lowBattery = nil
    XCTAssertThrowsError(try GMPProfile.encode(state, model: model))
    XCTAssertThrowsError(
      try GMPProfile.changes(from: windowsProfile, for: model, current: state, booster: false))
    state = sample(for: model)
    state.dpiY[1] = 1200
    state.dpi[1] = 1200  // Earlier record would change, last record is malformed.
    var invalid = windowsProfile
    invalid[invalid.count - 1] = 1
    XCTAssertThrowsError(
      try GMPProfile.changes(from: invalid, for: model, current: state, booster: false))
    invalid = windowsProfile
    invalid[0] = 0
    XCTAssertThrowsError(
      try GMPProfile.changes(from: invalid, for: model, current: state, booster: false))
    XCTAssertThrowsError(
      try GMPProfile.changes(
        from: windowsProfile.dropLast(), for: model, current: state, booster: false))
    invalid = windowsProfile
    invalid[invalid.count - 13] = 6
    XCTAssertThrowsError(
      try GMPProfile.changes(from: invalid, for: model, current: state, booster: false))
    let boosted = try GMPProfile.changes(from: invalid, for: model, current: state, booster: true)
    XCTAssertTrue(boosted.contains(.pollingRate(8000)))
  }

  func testInactiveDPIAndUnserializedFieldsArePreserved() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1C0C))
    var source = sample(for: model)
    source.dpiY[4] = 8000
    source.dpi[4] = 8000
    source.bindings = [3: 0xE0]
    let file = try GMPProfile.encode(source, model: model)
    var target = sample(for: model)
    target.profile = 1
    target.dpiStage = 2
    target.dpiCount = 2
    target.dpi[4] = nil
    target.dpiY[3] = nil
    target.bindings = [3: 0xE3]
    XCTAssertEqual(
      try GMPProfile.changes(from: file, for: model, current: target, booster: false), [])
    XCTAssertThrowsError(try GMPProfile.encode(target, model: model))
  }

  func testMatchingHorizontalDPIDoesNotHideIndependentOrMissingVerticalDPI() throws {
    let previous = SminthosLocalization.language
    SminthosLocalization.language = .english
    defer { SminthosLocalization.language = previous }
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1A94))
    var current = sample(for: model)
    current.dpiY[1] = 1600
    XCTAssertThrowsError(
      try GMPProfile.changes(from: windowsProfile, for: model, current: current, booster: false)
    ) {
      XCTAssertTrue($0.localizedDescription.contains("DPI 1"))
    }
    current.dpiY[1] = nil
    XCTAssertThrowsError(
      try GMPProfile.changes(from: windowsProfile, for: model, current: current, booster: false)
    ) {
      XCTAssertTrue($0.localizedDescription.contains("Y-axis"))
    }
  }

  func testAllZoneEffectAndIgnoredLightingParameters() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    let target = sample(for: model)
    var source = target
    source.lighting[0]?.mode = 6  // Battery mode accepts an All-Zones write.
    source.lighting[0]?.color = MouseRGB(r: 0, g: 0, b: 0)
    let file = try GMPProfile.encode(source, model: model)
    var correct = try XCTUnwrap(target.lighting[0])
    correct.mode = 6
    XCTAssertEqual(
      try GMPProfile.changes(from: file, for: model, current: target, booster: false),
      [.lighting(zone: 3, setting: correct)])
  }

  func testSinglePowerOptionKeepsCompanionByteFromDevice() throws {
    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1CD3))
    var state = sample(for: model)
    state.powerOff = 4
    // Firmware field exists in the common packet but is not configurable on this model.
    state.lowBattery = 37
    var file = try GMPProfile.encode(state, model: model)
    file[16] = 90
    file[20] = 3
    XCTAssertEqual(
      try GMPProfile.changes(from: file, for: model, current: state, booster: false),
      [.power(off: 3, warning: 37)])
  }
}
