import Foundation

public typealias LightingZone = UInt8
public typealias LightingMode = UInt8

public struct MouseRGB: Sendable, Hashable {
  public var r: UInt8
  public var g: UInt8
  public var b: UInt8

  public init(r: UInt8, g: UInt8, b: UInt8) {
    self.r = r
    self.g = g
    self.b = b
  }
}

public struct MouseLighting: Sendable, Hashable {
  public var mode: LightingMode
  public var brightness: Int
  public var color: MouseRGB
  public var direction: Int
  public var random: Bool
  public var speed: Int

  public init(
    mode: LightingMode, brightness: Int, color: MouseRGB,
    direction: Int = 0, random: Bool = false, speed: Int = 7
  ) {
    self.mode = mode
    self.brightness = brightness
    self.color = color
    self.direction = direction
    self.random = random
    self.speed = speed
  }
}

/// The Zone Mode condition that prevents editing standard DPI and polling-rate settings.
public enum StandardPerformanceRestriction: Equatable, Sendable {
  /// The mouse is using its separate Zone Mode settings.
  case zoneModeEnabled
  /// The mouse supports Zone Mode but did not report whether it is active.
  case zoneModeUnread
}

/// The reason a reported stage cannot be represented by a single DPI value.
public enum DPIReadingIssue: Error, Equatable, Sendable {
  /// The horizontal sensitivity was not read.
  case missingX
  /// The model reports independent axes but the vertical sensitivity was not read.
  case missingY
  /// Both axes were read and their sensitivities differ.
  case independentAxes
}

/// A device snapshot with zero-based onboard profiles and one-based DPI stages.
/// A missing field means there is no usable report for that setting.
public struct MouseState: Sendable, Equatable {
  public var profile: Int?
  public var dpiStage: Int?
  public var dpiCount: Int?
  public var dpi: [Int: Int] = [:]
  /// Independent vertical sensitivity, reported only by models with an XY page.
  public var dpiY: [Int: Int] = [:]
  public var dpiColors: [Int: MouseRGB] = [:]
  public var pollingRate: Int?
  public var battery: Int?
  public var charging: Bool?
  public var powerOff: Int?
  public var lowBattery: Int?
  public var liftOff: Int?
  public var debounce: Int?
  public var snapping: Bool?
  public var angle: Int?
  public var acceleration: Int?
  public var deceleration: Int?
  public var motionSync: Bool?
  public var zoneMode: Bool?
  public var zoneDPI: Int?
  public var zonePollingRate: Int?
  public var lighting: [LightingZone: MouseLighting] = [:]
  public var bindings: [Int: UInt16] = [:]
  /// The firmware exposes no read command for the Speed Shift layer.
  public var shiftBindings: [Int: UInt16] = [:]
  public var warnings: [String] = []

  public init() {}

  /// The number of active stages, if fixed by the model or confirmed by a valid profile report.
  public func activeDPICount(for model: MouseModel) -> Int? {
    guard model.canChangeDPICount else { return model.dpiCount }
    guard let dpiCount, dpiCount >= 2, dpiCount <= model.dpiCount else { return nil }
    return dpiCount
  }

  /// Returns the Zone Mode restriction on standard DPI and polling-rate edits, if present.
  public func standardPerformanceRestriction(for model: MouseModel)
    -> StandardPerformanceRestriction?
  {
    guard model.hasZoneMode else { return nil }
    guard let zoneMode else { return .zoneModeUnread }
    return zoneMode ? .zoneModeEnabled : nil
  }

  /// Reads a single sensitivity from a reported one-based stage, including an inactive stage.
  /// Models with independent axes must report the same horizontal and vertical sensitivity.
  public func linkedDPI(at stage: Int, for model: MouseModel) -> Result<Int, DPIReadingIssue> {
    guard let x = dpi[stage] else { return .failure(.missingX) }
    guard model.hasXYDPI else { return .success(x) }
    guard let y = dpiY[stage] else { return .failure(.missingY) }
    return x == y ? .success(x) : .failure(.independentAxes)
  }
}

public enum MouseChange: Sendable, Equatable {
  case profile(Int)
  case dpiStage(Int)
  case dpiCount(Int)
  case deleteDPI(stage: Int)
  case dpi(stage: Int, value: Int, color: MouseRGB?)
  case pollingRate(Int)
  case power(off: Int, warning: Int)
  case liftOff(Int)
  case debounce(Int)
  case angle(Int)
  case snapping(Bool)
  case acceleration(Int)
  case deceleration(Int)
  case motionSync(Bool)
  case zone(enabled: Bool, dpi: Int, pollingRate: Int)
  case lighting(zone: LightingZone, setting: MouseLighting)
  case binding(slot: Int, action: UInt16, shift: Bool)
  /// Sets a binding only if its readable destination still matches the supplied state.
  case guardedBinding(slot: Int, action: UInt16, shift: Bool)
  /// Assigns a host shortcut trigger if the target and the trigger's use by other readable buttons are unchanged.
  case shortcutTrigger(slot: Int, code: UInt16, shift: Bool)
  case rapidFire(slot: Int, action: UInt16, left: Int, right: Int, middle: Int)
  case resetBindings
}

public protocol MouseTransport {
  /// Both buffers include the logical report ID at index zero (also for unnumbered reports).
  /// Return the matching input report or a firmware FF AA error within a bounded timeout.
  func exchange(_ report: [UInt8], matching prefixLength: Int) throws -> [UInt8]
}

/// A failure reported while reading or applying the mouse protocol.
public enum MouseProtocolError: LocalizedError, Equatable {
  /// The firmware returned a malformed or mismatched report.
  case malformed
  /// The firmware explicitly rejected the command.
  case rejected
  /// The requested change is unsupported for the current model or settings.
  case invalid
  /// A reading required to apply the change is unavailable.
  case unavailable
  /// The device's current Zone Mode could not be determined.
  case zoneModeUnavailable
  /// The receiver is connected, but the mouse appears to be asleep or powered off.
  case asleep
  /// The active onboard profile changed during an operation.
  case profileChanged
  /// A setting on which the requested change depends has changed.
  case stale
  /// The requested operation cannot preserve independent X and Y sensitivity.
  case independentDPI
  /// The device acknowledged the write, but its settings failed readback verification.
  case verification
  /// The device returned no usable settings, with details from the failed read.
  case noSettings(String)
  /// A write was attempted and the device's final settings could not be determined.
  case writeUncertain(String)

  /// Whether a failed write may already have changed the mouse.
  public var mayHaveChangedSettings: Bool {
    switch self {
    case .writeUncertain, .verification: true
    default: false
    }
  }

  /// A localized description of the protocol failure.
  public var errorDescription: String? {
    switch self {
    case .malformed:
      return SminthosLocalization.core(
        "core.protocol.malformed",
        defaultValue: "The mouse returned an incomplete or mismatched report.")
    case .rejected:
      return SminthosLocalization.core(
        "core.protocol.rejected",
        defaultValue: "The mouse firmware rejected this command (FF AA).")
    case .invalid:
      return SminthosLocalization.core(
        "core.protocol.invalid",
        defaultValue: "This setting value is not supported by the current model or profile.")
    case .unavailable:
      return SminthosLocalization.core(
        "core.protocol.unavailable",
        defaultValue: "Required mouse readings to edit this setting are missing.")
    case .zoneModeUnavailable:
      return SminthosLocalization.core(
        "core.protocol.zoneModeUnavailable",
        defaultValue: "Could not read “Zone Mode”. Refresh the mouse settings first.")
    case .asleep:
      return SminthosLocalization.core(
        "core.protocol.asleep",
        defaultValue: "Receiver is connected, but the mouse may be asleep or powered off.")
    case .profileChanged:
      return SminthosLocalization.core(
        "core.protocol.profileChanged",
        defaultValue: "The active onboard profile changed on the mouse. Refresh and try again.")
    case .independentDPI:
      return SminthosLocalization.core(
        "core.protocol.independentDPI",
        defaultValue:
          "The mouse uses independent X/Y DPI axes. This model’s write command only accepts a single DPI value and cannot preserve both axes."
      )
    case .stale:
      return SminthosLocalization.core(
        "core.protocol.stale",
        defaultValue: "This setting changed on the mouse. Refresh and try again.")
    case .verification:
      return SminthosLocalization.core(
        "core.protocol.verification",
        defaultValue:
          "The write was acknowledged, but the value read back does not match the request. Refresh to inspect the current value."
      )
    case .noSettings(let detail):
      return SminthosLocalization.core(
        "core.protocol.noSettings",
        defaultValue: "No mouse settings were read. \(detail)")
    case .writeUncertain(let detail):
      return SminthosLocalization.core(
        "core.protocol.writeUncertain",
        defaultValue:
          "Could not confirm whether the mouse saved this change. Refresh to inspect the current value. \(detail)"
      )
    }
  }
}

extension Array where Element == UInt8 {
  func byte(_ offset: Int) throws -> UInt8 {
    guard indices.contains(offset) else { throw MouseProtocolError.malformed }
    return self[offset]
  }

  func littleWord(_ offset: Int) throws -> UInt16 {
    try UInt16(byte(offset)) | UInt16(byte(offset + 1)) << 8
  }

  func rgb(_ offset: Int) throws -> MouseRGB {
    try MouseRGB(r: byte(offset), g: byte(offset + 1), b: byte(offset + 2))
  }
}

extension UInt16 {
  var littleBytes: [UInt8] { [UInt8(truncatingIfNeeded: self), UInt8(self >> 8)] }
}
