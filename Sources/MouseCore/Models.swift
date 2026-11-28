import Foundation

/// Performance fields have independent positions in the read report and keys in the write command.
struct PerformanceReportLayout: Hashable, Sendable {
  struct Field: Hashable, Sendable {
    let readOffset: Int
    let writeKey: UInt8
  }

  var pollingRate = Field(readOffset: 13, writeKey: 0x04)
  var angleSnapping = Field(readOffset: 17, writeKey: 0x06)
  var debounce = Field(readOffset: 15, writeKey: 0x05)

  static let short = Self(
    pollingRate: Field(readOffset: 9, writeKey: 0x02),
    angleSnapping: Field(readOffset: 13, writeKey: 0x04),
    debounce: Field(readOffset: 11, writeKey: 0x03))
}

/// Locations of the active onboard profile and DPI stage in the profile report.
struct ProfileReportLayout: Hashable, Sendable {
  enum StageNumbering: Int, Hashable, Sendable {
    case zeroBased = 0
    case oneBased = 1
  }

  var profileOffset = 11
  var stageOffset = 12
  var stageNumbering = StageNumbering.oneBased

  func dpiStage(in report: [UInt8]) throws -> Int {
    try Int(report.byte(stageOffset)) - stageNumbering.rawValue + 1
  }

  func encodedDPIStage(_ stage: Int) throws -> UInt8 {
    guard stage > 0, let byte = UInt8(exactly: stage - 1 + stageNumbering.rawValue) else {
      throw MouseProtocolError.invalid
    }
    return byte
  }
}

/// A registered G-Helper mouse and connection variant. Model IDs mirror the upstream class names
/// so protocol exceptions can follow the same inheritance as their C# implementations.
public struct MouseModel: Identifiable, Hashable, Sendable {
  public private(set) var id = ""
  public private(set) var name = ""
  public private(set) var productID = 0
  public private(set) var interfaceNumber = 0
  public private(set) var wireless = false
  public private(set) var reportID: UInt8 = 0
  public internal(set) var packetSize = 65
  public var isOmni: Bool { productID == MouseCatalog.omniProductID }
  private var ancestors: [String] = ["AsusMouse"]
  var performanceLayout = PerformanceReportLayout()
  var profileLayout = ProfileReportLayout()

  public internal(set) var dpiCount = 4
  public internal(set) var profileCount = 1
  public internal(set) var minDPI = 100
  public internal(set) var maxDPI = 2000
  public internal(set) var dpiStep = 50
  public internal(set) var hasXYDPI = false
  public internal(set) var hasDPIColors = false
  public internal(set) var canChangeDPICount = false
  var permitsDPISelection = true
  public var canChangeDPIProfile: Bool { permitsDPISelection && dpiCount > 1 }
  public var hasProfiles: Bool { true }
  public var canSetPollingRate: Bool { true }
  var baseRates = [125, 250, 500, 1000]
  var supportsBoosterRates = false

  public internal(set) var hasBattery = true
  public internal(set) var hasAutoPowerOff = false
  public internal(set) var hasLowBatteryWarning = false
  public internal(set) var batteryStep = 10
  public internal(set) var batteryMax = 50
  public internal(set) var hasLiftOff = false
  public internal(set) var hasAngleSnapping = false
  public internal(set) var hasAngleTuning = false
  public internal(set) var angleMin = -20
  public internal(set) var angleMax = 20
  public internal(set) var angleStep = 1
  public internal(set) var hasDebounce = false
  public var debounceMin: Int { 2 }
  public var debounceMax: Int { 7 }
  public internal(set) var maxAcceleration = 0
  public internal(set) var maxDeceleration = 0
  public var hasAcceleration: Bool { maxAcceleration > 0 }
  public var hasDeceleration: Bool { maxDeceleration > 0 }
  public internal(set) var hasMotionSync = false
  public internal(set) var hasZoneMode = false
  public var hasButtonBindings: Bool { true }
  public internal(set) var hasSpeedShift = false

  public internal(set) var hasRGB = false
  public internal(set) var maxBrightness = 100
  public internal(set) var lightingZones: [UInt8] = [0]
  var modes: [UInt8] = [0, 1, 2, 3, 4, 5, 6, 0xF0]
  var allModesPerZone = false

  private init() {}

  init(
    _ id: String, _ name: String, _ productID: Int, interface: Int, wireless: Bool,
    reportID: UInt8 = 0, inherits parent: MouseModel? = nil,
    configure: (inout MouseModel) -> Void = { _ in }
  ) {
    self = parent ?? MouseModel()
    if let parent { ancestors.append(parent.id) }
    self.id = id
    self.name = name
    self.productID = productID
    self.interfaceNumber = interface
    self.wireless = wireless
    self.reportID = reportID
    configure(&self)
  }

  public func isKind(of upstreamClass: String) -> Bool {
    id == upstreamClass || ancestors.contains(upstreamClass)
  }

  public func pollingRates(booster: Bool) -> [Int] {
    if booster && supportsBoosterRates { return [125, 250, 500, 1000, 2000, 4000, 8000] }
    return baseRates
  }

  public func debounceMilliseconds(_ code: Int) -> Int {
    (1...7).contains(code) ? (code + 1) * 4 : 0
  }

  /// Zone 3 addresses all zones together. Some effects on older mice work only in this mode.
  public func lightingModes(for zone: UInt8) -> [UInt8] {
    guard hasRGB, zone == 3 || lightingZones.contains(zone) else { return [] }
    if zone == 3 || allModesPerZone { return modes }
    return modes.filter { [0, 1, 2, 4].contains($0) }
  }

  public func supportsColor(for mode: UInt8) -> Bool { [0, 1, 4, 5].contains(mode) }
  public func supportsRandomColor(for mode: UInt8) -> Bool { mode == 5 }
  public func supportsSpeed(for mode: UInt8) -> Bool { mode == 3 }
  public func supportsDirection(for mode: UInt8) -> Bool { mode == 3 || mode == 5 }
}

public enum MouseCatalog {
  public static let vendorID = 0x0B05
  public static let omniProductID = 0x1ACE

  public static func direct(productID: Int, productName: String = "") -> MouseModel? {
    guard productID != omniProductID else { return nil }
    if productID == 0x1AD0 {
      return productName.localizedCaseInsensitiveContains("EXTREME")
        ? harpeIIExtremeEdition20 : harpeIIAceWireless
    }
    return all.first { $0.productID == productID }
  }

  public static func omni(pairedProductID: Int) -> MouseModel? {
    switch pairedProductID {
    case 0x1B65: harpeAceMiniOmni
    case 0x1C0E: kerisIIOriginOmni
    case 0x1D4E: kerisIIOriginKJPOmni
    case 0x1A94: harpeAceAimLabEditionOmni
    case 0x1AD7: strixImpactIIIWirelessOmni
    case 0x1A72: gladiusIIIAimpointOmni
    case 0x1A68, 0x1A6A: kerisWirelssAimpointOmni
    case 0x1B1A, 0x1B18: kerisAceIIOmni
    case 0x1B68, 0x1B69: harpeAceExtremeOmni
    default: nil
    }
  }

  public static func resolveOmni(pairList: [UInt8]) -> MouseModel? {
    guard pairList.count >= 9, pairList[0] == 1, pairList[1] == 0xA0 else { return nil }
    for offset in stride(from: 5, through: pairList.count - 4, by: 4) {
      let pid = Int(pairList[offset]) | Int(pairList[offset + 1]) << 8
      if pid == 0 { break }
      if let model = omni(pairedProductID: pid) { return model }
    }
    return nil
  }
}
