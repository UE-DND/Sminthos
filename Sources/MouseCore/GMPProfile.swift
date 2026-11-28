import Foundation

private enum ProfileError: LocalizedError {
  case format
  case invalid(String)
  case missing(String)
  case independentAxes(Int)

  var errorDescription: String? {
    switch self {
    case .independentAxes(let stage):
      return SminthosLocalization.core(
        "core.gmp.independentAxes",
        defaultValue:
          "DPI \(stage) has different X and Y values. GMP1 only stores one DPI value per stage.")
    case .format:
      return SminthosLocalization.core(
        "core.gmp.format",
        defaultValue: "The file format or length does not match a GMP1 profile for this model.")
    case .invalid(let field):
      return SminthosLocalization.core(
        "core.gmp.invalid",
        defaultValue:
          "“\(field)” in the GMP1 profile is outside the supported range for this model.")
    case .missing(let field):
      return SminthosLocalization.core(
        "core.gmp.missing",
        defaultValue: "Could not read “\(field)”. Refresh the mouse settings first.")
    }
  }
}

private enum ProfileField {
  static func dpi(_ stage: Int) -> String {
    SminthosLocalization.core("core.gmp.field.dpi", defaultValue: "DPI \(stage)")
  }
  static func dpiY(_ stage: Int) -> String {
    SminthosLocalization.core("core.gmp.field.dpiY", defaultValue: "DPI \(stage) Y-axis")
  }
  static func dpiColor(_ stage: Int) -> String {
    SminthosLocalization.core("core.gmp.field.dpiColor", defaultValue: "DPI \(stage) color")
  }
  static func lightingZone(_ zone: UInt8) -> String {
    let zoneValue = Int(zone)
    return SminthosLocalization.core(
      "core.gmp.field.lightingZone", defaultValue: "Lighting Zone \(zoneValue)")
  }
  static var lightingMode: String {
    SminthosLocalization.core("core.gmp.field.lightingMode", defaultValue: "Lighting Mode")
  }
  static var brightness: String {
    SminthosLocalization.core("core.gmp.field.brightness", defaultValue: "Brightness")
  }
  static var lightingSpeed: String {
    SminthosLocalization.core("core.gmp.field.lightingSpeed", defaultValue: "Animation Speed")
  }
  static var lightingDirection: String {
    SminthosLocalization.core(
      "core.gmp.field.lightingDirection", defaultValue: "Animation Direction")
  }
  static var lowBattery: String {
    SminthosLocalization.core("core.gmp.field.lowBattery", defaultValue: "Low Battery Warning")
  }
  static var powerOff: String {
    SminthosLocalization.core("core.gmp.field.powerOff", defaultValue: "Auto Sleep")
  }
  static var liftOff: String {
    SminthosLocalization.core("core.gmp.field.liftOff", defaultValue: "Lift-Off Distance")
  }
  static var pollingRate: String {
    SminthosLocalization.core("core.gmp.field.pollingRate", defaultValue: "Polling Rate")
  }
  static var snapping: String {
    SminthosLocalization.core("core.gmp.field.snapping", defaultValue: "Angle Snapping")
  }
  static var angle: String {
    SminthosLocalization.core("core.gmp.field.angle", defaultValue: "Angle Tuning")
  }
  static var debounce: String {
    SminthosLocalization.core("core.gmp.field.debounce", defaultValue: "Button Response")
  }
  static var acceleration: String {
    SminthosLocalization.core("core.gmp.field.acceleration", defaultValue: "Acceleration")
  }
  static var deceleration: String {
    SminthosLocalization.core("core.gmp.field.deceleration", defaultValue: "Deceleration")
  }
  static var dpiCount: String {
    SminthosLocalization.core("core.gmp.field.dpiCount", defaultValue: "DPI Stage Count")
  }
  static var profile: String {
    SminthosLocalization.core("core.gmp.field.profile", defaultValue: "Onboard Profile")
  }
  static var randomColor: String {
    SminthosLocalization.core(
      "core.gmp.field.randomColor", defaultValue: "Random Lighting Color")
  }
}

private func required<T>(_ value: T?, _ name: String) throws -> T {
  guard let value else { throw ProfileError.missing(name) }
  return value
}

private struct ProfileReader {
  let bytes: [UInt8]
  var offset = 4

  // The caller has checked the model-specific size for every field before constructing the reader.
  mutating func integer<T: FixedWidthInteger>(_ type: T.Type) -> Int {
    defer { offset += MemoryLayout<T>.size }
    let raw = bytes.withUnsafeBytes { $0.loadUnaligned(fromByteOffset: offset, as: T.self) }
    return Int(T(littleEndian: raw))
  }

  mutating func color() -> MouseRGB {
    let argb = integer(UInt32.self)
    return MouseRGB(
      r: UInt8(truncatingIfNeeded: argb >> 16), g: UInt8(truncatingIfNeeded: argb >> 8),
      b: UInt8(truncatingIfNeeded: argb))
  }
}

private struct ProfileWriter {
  var bytes = Array("GMP1".utf8)

  mutating func integer<T: FixedWidthInteger>(
    _ type: T.Type, _ value: Int?, _ name: String
  ) throws {
    guard let integer = T(exactly: try required(value, name)) else {
      throw ProfileError.invalid(name)
    }
    withUnsafeBytes(of: integer.littleEndian) { bytes.append(contentsOf: $0) }
  }

  mutating func color(_ rgb: MouseRGB?) {
    if let rgb {
      bytes += [rgb.b, rgb.g, rgb.r, 0xFF]
    } else {
      bytes += [0, 0, 0, 0]
    }
  }
}

/// The Windows GMP1 format identifies neither the mouse nor the active profile or stage count.
/// Its fixed records cover the current profile's lighting, power, DPI and performance settings.
public enum GMPProfile {
  private static func linkedDPI(at stage: Int, in state: MouseState, model: MouseModel) throws
    -> Int
  {
    switch state.linkedDPI(at: stage, for: model) {
    case .success(let value): return value
    case .failure(.missingX): throw ProfileError.missing(ProfileField.dpi(stage))
    case .failure(.missingY): throw ProfileError.missing(ProfileField.dpiY(stage))
    case .failure(.independentAxes): throw ProfileError.independentAxes(stage)
    }
  }

  public static func encode(_ state: MouseState, model: MouseModel) throws -> Data {
    var writer = ProfileWriter()
    for zone in model.lightingZones {
      if model.hasRGB {
        let light = try required(state.lighting[zone], ProfileField.lightingZone(zone))
        guard model.lightingModes(for: 3).contains(light.mode) else {
          throw ProfileError.invalid(ProfileField.lightingMode)
        }
        writer.bytes.append(light.mode)
        try writer.integer(Int32.self, light.brightness, ProfileField.brightness)
        writer.color(light.color)
        writer.bytes.append(light.random ? 1 : 0)
        try writer.integer(UInt8.self, light.speed, ProfileField.lightingSpeed)
        try writer.integer(UInt8.self, light.direction, ProfileField.lightingDirection)
      } else {
        // GMP1 always reserves the model's lighting records, even for an unlit mouse.
        writer.bytes += Array(repeating: 0, count: 12)
      }
    }
    try writer.integer(
      Int32.self, model.hasLowBatteryWarning ? state.lowBattery : 0, ProfileField.lowBattery)
    try writer.integer(
      UInt8.self, model.hasAutoPowerOff ? state.powerOff : 0, ProfileField.powerOff)
    try writer.integer(UInt8.self, model.hasLiftOff ? state.liftOff : 0, ProfileField.liftOff)
    for stage in 1...model.dpiCount {
      // Slots outside the active count are still mandatory in this format. Never invent a DPI value.
      try writer.integer(
        UInt32.self, linkedDPI(at: stage, in: state, model: model), ProfileField.dpi(stage))
      writer.color(
        try model.hasDPIColors
          ? required(state.dpiColors[stage], ProfileField.dpiColor(stage)) : nil)
    }
    let rate = try required(state.pollingRate, ProfileField.pollingRate)
    guard let index = (0..<8).first(where: { 125 << $0 == rate }) else {
      throw ProfileError.invalid(ProfileField.pollingRate)
    }
    writer.bytes.append(UInt8(index))
    let snap = try model.hasAngleSnapping ? required(state.snapping, ProfileField.snapping) : false
    writer.bytes.append(snap ? 1 : 0)
    try writer.integer(Int16.self, model.hasAngleTuning ? state.angle : 0, ProfileField.angle)
    try writer.integer(UInt8.self, model.hasDebounce ? state.debounce : 0, ProfileField.debounce)
    try writer.integer(
      Int32.self, model.hasAcceleration ? state.acceleration : 0, ProfileField.acceleration)
    try writer.integer(
      Int32.self, model.hasDeceleration ? state.deceleration : 0, ProfileField.deceleration)
    return Data(writer.bytes)
  }

  public static func changes(
    from data: Data, for model: MouseModel, current: MouseState, booster: Bool
  ) throws -> [MouseChange] {
    let size = 4 + model.lightingZones.count * 12 + 6 + model.dpiCount * 8 + 13
    guard data.count == size, data.starts(with: "GMP1".utf8) else { throw ProfileError.format }
    var reader = ProfileReader(bytes: Array(data))
    var changes = try readLighting(&reader, model: model, current: current)

    let warning = reader.integer(Int32.self)
    let off = reader.integer(UInt8.self)
    let lift = reader.integer(UInt8.self)
    if model.hasAutoPowerOff || model.hasLowBatteryWarning {
      let oldOff = try required(current.powerOff, ProfileField.powerOff)
      let oldWarning = try required(current.lowBattery, ProfileField.lowBattery)
      let newOff = model.hasAutoPowerOff ? off : oldOff
      let newWarning = model.hasLowBatteryWarning ? warning : oldWarning
      if newOff != oldOff || newWarning != oldWarning {
        changes.append(.power(off: newOff, warning: newWarning))
      }
    }
    func add<T: Equatable>(
      _ enabled: Bool, _ name: String, _ old: T?, _ value: T,
      _ change: (T) -> MouseChange
    ) throws {
      if enabled, try required(old, name) != value { changes.append(change(value)) }
    }
    try add(model.hasLiftOff, ProfileField.liftOff, current.liftOff, lift, MouseChange.liftOff)

    guard let activeCount = current.activeDPICount(for: model) else {
      throw current.dpiCount == nil
        ? ProfileError.missing(ProfileField.dpiCount)
        : ProfileError.invalid(ProfileField.dpiCount)
    }
    for stage in 1...model.dpiCount {
      let value = reader.integer(UInt32.self)
      let color = reader.color()
      // GMP1 carries all slots without an active-count field. Keep the target's disabled stages untouched.
      guard stage <= activeCount else { continue }
      let oldValue = try linkedDPI(at: stage, in: current, model: model)
      let oldColor =
        try model.hasDPIColors
        ? required(current.dpiColors[stage], ProfileField.dpiColor(stage)) : nil
      if oldValue != value || (model.hasDPIColors && oldColor != color) {
        changes.append(.dpi(stage: stage, value: value, color: model.hasDPIColors ? color : nil))
      }
    }
    let index = reader.integer(UInt8.self)
    guard index < 8 else { throw ProfileError.invalid(ProfileField.pollingRate) }
    let rate = 125 << index
    guard model.pollingRates(booster: booster).contains(rate) else {
      throw ProfileError.invalid(ProfileField.pollingRate)
    }
    try add(
      model.canSetPollingRate, ProfileField.pollingRate, current.pollingRate, rate,
      MouseChange.pollingRate)
    let snap = reader.integer(UInt8.self)
    if model.hasAngleSnapping, snap > 1 { throw ProfileError.invalid(ProfileField.snapping) }
    try add(
      model.hasAngleSnapping, ProfileField.snapping, current.snapping, snap != 0,
      MouseChange.snapping)
    try add(
      model.hasAngleTuning, ProfileField.angle, current.angle, reader.integer(Int16.self),
      MouseChange.angle)
    // G-Helper exports this byte between Int16 angle and Int32 acceleration.
    try add(
      model.hasDebounce, ProfileField.debounce, current.debounce, reader.integer(UInt8.self),
      MouseChange.debounce)
    try add(
      model.hasAcceleration, ProfileField.acceleration, current.acceleration,
      reader.integer(Int32.self), MouseChange.acceleration)
    try add(
      model.hasDeceleration, ProfileField.deceleration, current.deceleration,
      reader.integer(Int32.self), MouseChange.deceleration)

    if !changes.isEmpty, model.profileCount > 1 {
      _ = try required(current.profile, ProfileField.profile)
    }
    for change in changes {
      try MouseSession.validate(change, model: model, booster: booster, state: current)
    }
    return changes
  }

  private static func readLighting(
    _ reader: inout ProfileReader, model: MouseModel, current: MouseState
  ) throws -> [MouseChange] {
    var lights = [(zone: UInt8, desired: MouseLighting, changed: Bool)]()
    for zone in model.lightingZones {
      let mode = UInt8(reader.integer(UInt8.self))
      let brightness = reader.integer(Int32.self)
      let color = reader.color()
      let random = reader.integer(UInt8.self)
      let speed = reader.integer(UInt8.self)
      let direction = reader.integer(UInt8.self)
      guard model.hasRGB else { continue }
      guard model.lightingModes(for: 3).contains(mode) else {
        throw ProfileError.invalid(ProfileField.lightingMode)
      }
      let existing = try required(current.lighting[zone], ProfileField.lightingZone(zone))
      var desired = existing
      desired.mode = mode
      desired.brightness = brightness
      if model.supportsRandomColor(for: mode) {
        guard random <= 1 else { throw ProfileError.invalid(ProfileField.randomColor) }
        desired.random = random != 0
      }
      if model.supportsColor(for: mode), !model.supportsRandomColor(for: mode) || !desired.random {
        desired.color = color
      }
      if model.supportsSpeed(for: mode) { desired.speed = speed }
      if model.supportsDirection(for: mode) { desired.direction = direction }
      lights.append((zone, desired, !model.hasSameAppearance(desired, as: existing)))
    }
    let changed = lights.filter(\.changed)
    guard !changed.isEmpty, let first = lights.first else { return [] }
    // Rainbow, battery and off can require an All-Zones write even on a single-zone mouse.
    let requiresAll = changed.contains {
      !model.lightingModes(for: $0.zone).contains($0.desired.mode)
    }
    if requiresAll || changed.count == lights.count,
      lights.allSatisfy({ model.hasSameAppearance($0.desired, as: first.desired) })
    {
      return [.lighting(zone: 3, setting: first.desired)]
    }
    return changed.map { .lighting(zone: $0.zone, setting: $0.desired) }
  }
}
