import Foundation

extension MouseCodec {
  private var reactIsThree: Bool { isKind("StrixImpactII", "TUFM3", "TUFM5", "ChakramCore") }
  private var usesRainbowSpeedScale: Bool {
    isKind("GladiusIIOrigin", "GladiusIIWireless", "Pugio")
  }

  func decodeLight(_ data: [UInt8], zone: LightingZone) throws -> MouseLighting {
    let pink = isKind("GladiusIIOriginPink")
    // Older firmware packs the zones into one report. PNK LTD reserves an extra block and a second RGB triplet.
    let offset = pink ? 14 + Int(zone) * 9 : (usesCombinedLights ? 5 + Int(zone) * 5 : 5)
    let rawMode = try data.byte(offset)
    var mode = rawMode
    if rawMode == 3 && reactIsThree { mode = 4 }
    if rawMode == 0xFF, isKind("StrixImpactIIWireless", "KerisWireless") { mode = 0xF0 }
    let brightness = try Int(data.byte(offset + 1))
    guard brightness <= model.maxBrightness else { throw MouseProtocolError.malformed }
    let color = try data.rgb(offset + (pink ? 3 : 2))
    var result = MouseLighting(mode: mode, brightness: brightness, color: color)
    let animation = pink ? 32 : (usesCombinedLights ? 21 : 11)
    if model.supportsDirection(for: mode) {
      result.direction = try data.byte(animation) == 1 ? 1 : 0
    }
    if model.supportsRandomColor(for: mode) { result.random = try data.byte(animation + 1) == 1 }
    if model.supportsSpeed(for: mode) {
      let speed = try data.byte(animation + 2)
      if mode == 3, usesRainbowSpeedScale, [0x3F, 0x64, 0x8C].contains(speed) {
        switch speed {
        case 0x3F: result.speed = pink ? 5 : 9
        case 0x8C: result.speed = pink ? 9 : 5
        default: result.speed = 7
        }
      } else if [5, 7, 9].contains(speed) {
        result.speed = Int(speed)
      }
    }
    return result
  }

  func lightPacket(zone: LightingZone, setting: MouseLighting) throws -> [UInt8] {
    guard model.hasRGB, zone == 3 || model.lightingZones.contains(zone),
      model.lightingModes(for: zone).contains(setting.mode),
      (0...model.maxBrightness).contains(setting.brightness),
      (0...1).contains(setting.direction), [5, 7, 9].contains(setting.speed)
    else { throw MouseProtocolError.invalid }
    let mode = setting.mode
    var wireMode = mode
    if mode == 4, reactIsThree { wireMode = 3 }
    if mode == 0xF0, isKind("StrixImpactIIWireless", "KerisWireless") { wireMode = 0xFF }
    let pink = isKind("GladiusIIOriginPink")
    var speed = model.supportsSpeed(for: mode) ? UInt8(setting.speed) : 0
    var color = setting.color
    if mode == 3, usesRainbowSpeedScale {
      switch setting.speed {
      case 5: speed = pink ? 0x3F : 0x8C
      case 9: speed = pink ? 0x8C : 0x3F
      default: speed = 0x64
      }
      if !pink { color = MouseRGB(r: 255, g: 0, b: 0) }
    }
    var body: [UInt8] = [
      0x51, 0x28, isKind("StrixImpact") ? 0 : zone, 0, wireMode, UInt8(setting.brightness),
    ]
    if pink { body.append(0) }
    body += [color.r, color.g, color.b]
    if isKind("StrixImpact") { return body }
    if pink { body += [0, 0, 0] }
    let direction = model.supportsDirection(for: mode) ? UInt8(setting.direction) : 0
    let random: UInt8 = model.supportsRandomColor(for: mode) && setting.random ? 1 : 0
    return body + [direction, random, speed]
  }
}

extension MouseModel {
  /// Returns whether both readings have matching active parameters for their lighting mode.
  public func hasSameAppearance(_ lhs: MouseLighting?, as rhs: MouseLighting?) -> Bool {
    guard let lhs, let rhs, lhs.mode == rhs.mode, lhs.brightness == rhs.brightness else {
      return false
    }
    let supportsRandom = supportsRandomColor(for: lhs.mode)
    if supportsRandom, lhs.random != rhs.random { return false }
    if supportsColor(for: lhs.mode), !(supportsRandom && lhs.random), lhs.color != rhs.color {
      return false
    }
    if supportsDirection(for: lhs.mode), lhs.direction != rhs.direction { return false }
    if supportsSpeed(for: lhs.mode), lhs.speed != rhs.speed { return false }
    return true
  }
}
