import Foundation

/// A command session is used on one serial worker. An individual synchronize query never writes settings.
public final class MouseSession {
  let model: MouseModel
  let transport: any MouseTransport
  let booster: Bool

  public init(model: MouseModel, transport: any MouseTransport, booster: Bool = false) {
    self.model = model
    self.transport = transport
    self.booster = booster
  }

  @discardableResult
  func exchange(_ body: [UInt8], matching prefix: Int = 3) throws -> [UInt8] {
    var packet = [model.reportID] + body
    guard packet.count <= model.packetSize, prefix <= model.packetSize else {
      throw MouseProtocolError.invalid
    }
    packet += Array(repeating: 0, count: model.packetSize - packet.count)
    let reply = try transport.exchange(packet, matching: prefix)
    if reply.count >= 3, reply[0] == packet[0], reply[1] == 0xFF, reply[2] == 0xAA {
      throw MouseProtocolError.rejected
    }
    guard reply.count >= prefix, reply.prefix(prefix) == packet.prefix(prefix) else {
      throw MouseProtocolError.malformed
    }
    return reply
  }

  var codec: MouseCodec { MouseCodec(model: model, booster: booster) }
}

/// Model-specific encoding, decoding and validation do not require an open device.
struct MouseCodec {
  let model: MouseModel
  let booster: Bool

  func isKind(_ names: String...) -> Bool { names.contains { model.isKind(of: $0) } }

  var simpleLiftOff: Bool { isKind("KerisWireless", "StrixImpactIIWireless", "ChakramCore") }
  var energyScale: Int {
    isKind("Chakram", "PugioII", "KerisWireless", "StrixImpactIIWireless") ? 25 : 1
  }
  var usesCombinedLights: Bool {
    isKind(
      "Chakram", "ChakramCore", "Pugio", "PugioII", "StrixImpact", "StrixImpactII",
      "StrixImpactIIWireless", "GladiusIIOrigin", "GladiusIIWireless")
  }

  func decodeRate(_ raw: UInt8) throws -> Int {
    guard raw <= 7 else { throw MouseProtocolError.malformed }
    return 125 << Int(raw)
  }

  func decodeProfile(_ report: [UInt8]) throws -> Int {
    let result = try Int(report.byte(model.profileLayout.profileOffset))
    guard (0..<model.profileCount).contains(result) else { throw MouseProtocolError.malformed }
    return result
  }

}

extension MouseSession {
  /// Individual optional queries can be rejected by older firmware. Keep responding sections usable and report the failures.
  public func readState() throws -> MouseState {
    var state = MouseState()
    var cache: [[UInt8]: Result<[UInt8], Error>] = [:]
    var readSections = 0
    func query(_ subcommand: UInt8, _ page: UInt8? = nil) throws -> [UInt8] {
      var request: [UInt8] = [0x12, subcommand]
      if let page { request.append(page) }
      if let result = cache[request] { return try result.get() }
      let result = Result { try exchange(request, matching: page == nil ? 3 : 4) }
      cache[request] = result
      return try result.get()
    }
    func read(_ name: String, _ body: () throws -> Void) {
      do {
        try body()
        readSections += 1
      } catch { state.warnings.append("\(name) · \(error.localizedDescription)") }
    }
    if model.hasBattery || model.hasAutoPowerOff || model.hasLowBatteryWarning {
      read(SminthosLocalization.core("core.section.power", defaultValue: "Power")) {
        let p = try query(7)
        if model.hasBattery {
          let carry = codec.isKind("StrixCarry")
          let scale = carry || codec.isKind("GladiusIIWireless") ? 25 : codec.energyScale
          let value = try Int(p.byte(carry ? 7 : 5)) * scale
          guard value <= 100 else { throw MouseProtocolError.malformed }
          state.battery = value
          state.charging = try p.byte(10) > 0
        }
        if model.hasAutoPowerOff || model.hasLowBatteryWarning {
          // Both bytes share a write report. Retain the companion value even if the UI only exposes one.
          state.powerOff = try Int(p.byte(codec.isKind("StrixCarry") ? 5 : 6))
          state.lowBattery = codec.isKind("StrixCarry") ? 0 : try Int(p.byte(7)) * codec.energyScale
        }
      }
      if state.battery == 0, state.charging == false { throw MouseProtocolError.asleep }
      // An unoccupied OMNI receiver answers profile queries with plausible zeroes. Require a live mouse.
      if model.hasBattery, model.wireless, state.battery == nil || state.charging == nil {
        if case .failure(let error) = cache[[0x12, 7]] {
          if case MouseProtocolError.rejected = error { throw MouseProtocolError.asleep }
          throw error
        }
        throw MouseProtocolError.noSettings(state.warnings.first ?? "")
      }
    }
    if !model.canChangeDPICount { state.dpiCount = model.dpiCount }
    if model.hasProfiles {
      read(SminthosLocalization.core("core.section.profile", defaultValue: "Onboard Profile")) {
        let p = try query(0, 0)
        state.profile = try codec.decodeProfile(p)
        if model.canChangeDPICount {
          let count = try Int(p.byte(19))
          guard (2...model.dpiCount).contains(count) else { throw MouseProtocolError.malformed }
          state.dpiCount = count
        }
        let stage = try model.profileLayout.dpiStage(in: p)
        if let count = state.dpiCount, stage >= 1, stage <= count { state.dpiStage = stage }
      }
    }
    if model.dpiCount > 0 {
      read(SminthosLocalization.core("core.section.dpi", defaultValue: "DPI")) {
        let p = try query(4, model.hasXYDPI ? 2 : 0)
        for stage in 1...model.dpiCount {
          let offset = 5 + (stage - 1) * (model.hasXYDPI ? 4 : 2)
          let value = try (Int(p.littleWord(offset)) + 1) * model.dpiStep
          if (model.minDPI...model.maxDPI).contains(value) { state.dpi[stage] = value }
          if model.hasXYDPI {
            let y = try (Int(p.littleWord(offset + 2)) + 1) * model.dpiStep
            if (model.minDPI...model.maxDPI).contains(y) { state.dpiY[stage] = y }
          }
        }
        guard !state.dpi.isEmpty else { throw MouseProtocolError.malformed }
      }
      if model.hasDPIColors {
        read(SminthosLocalization.core("core.section.dpiColors", defaultValue: "DPI Colors")) {
          let p = try query(4, 3)
          for stage in 1...model.dpiCount {
            state.dpiColors[stage] = try p.rgb(5 + (stage - 1) * 3)
          }
        }
      }
    }
    if model.canSetPollingRate || model.hasDebounce || model.hasAngleSnapping {
      read(SminthosLocalization.core("core.section.performance", defaultValue: "Performance")) {
        let p = try query(4, 0)
        if model.canSetPollingRate {
          let raw = try p.byte(model.performanceLayout.pollingRate.readOffset)
          let index = booster && raw >> 4 != 0 ? raw >> 4 : raw & 7
          state.pollingRate = try codec.decodeRate(index)
        }
        if model.hasAngleSnapping {
          state.snapping = try p.byte(model.performanceLayout.angleSnapping.readOffset) == 1
        }
        if model.hasAngleTuning { state.angle = try Int(Int16(bitPattern: p.littleWord(19))) }
        if model.hasDebounce {
          state.debounce = try Int(p.byte(model.performanceLayout.debounce.readOffset))
        }
      }
    }
    if model.hasAcceleration || model.hasDeceleration {
      read(
        SminthosLocalization.core(
          "core.section.acceleration", defaultValue: "Acceleration & Deceleration")
      ) {
        let p = try query(4, 1)
        if model.hasAcceleration { state.acceleration = try Int(p.byte(5)) }
        if model.hasDeceleration { state.deceleration = try Int(p.byte(7)) }
      }
    }
    if model.hasLiftOff {
      read(
        SminthosLocalization.core("core.section.liftOff", defaultValue: "Lift-Off Distance")
      ) { state.liftOff = try Int(query(6).byte(codec.simpleLiftOff ? 5 : 8)) }
    }
    if model.hasMotionSync {
      read(SminthosLocalization.core("core.section.motionSync", defaultValue: "Motion Sync")) {
        state.motionSync = try query(4, 4).byte(5) == 1
      }
    }
    if model.hasZoneMode {
      read(SminthosLocalization.core("core.section.zoneMode", defaultValue: "Zone Mode")) {
        let p = try query(0x14)
        let mode = try p.byte(5)
        guard mode <= 1 else { throw MouseProtocolError.malformed }
        let rate = try codec.decodeRate(p.byte(6))
        let dpi = try (Int(p.littleWord(7)) + 1) * model.dpiStep
        state.zoneMode = mode == 1
        state.zonePollingRate = rate
        state.zoneDPI = dpi
      }
    }
    if model.hasRGB {
      for (index, zone) in model.lightingZones.enumerated() {
        let zoneNumber = index + 1
        read(
          SminthosLocalization.core(
            "core.section.lightingZone", defaultValue: "Lighting Zone \(zoneNumber)")
        ) {
          let p = try query(3, codec.usesCombinedLights ? 0 : UInt8(index))
          state.lighting[zone] = try codec.decodeLight(p, zone: zone)
        }
      }
    }
    if model.hasButtonBindings {
      for group in Set(model.buttonSlots.compactMap(\.readGroup)).sorted() {
        let groupNumber = group + 1
        read(
          SminthosLocalization.core(
            "core.section.buttonMapping", defaultValue: "Button Mapping \(groupNumber)")
        ) {
          let p = try query(5, UInt8(group))
          var bindings: [Int: UInt16] = [:]
          for slot in model.buttonSlots where slot.readGroup == group {
            if let pos = slot.readPosition { bindings[slot.id] = try p.littleWord(5 + pos * 2) }
          }
          state.bindings.merge(bindings) { _, new in new }
        }
      }
    }
    guard readSections > 0,
      !state.dpi.isEmpty || !state.bindings.isEmpty || state.battery != nil
        || !state.lighting.isEmpty
    else { throw MouseProtocolError.noSettings(state.warnings.first ?? "") }
    // Onboard controls can switch profiles during the query sequence. Discard a mixed snapshot.
    if model.profileCount > 1, let profile = state.profile {
      guard try codec.decodeProfile(exchange([0x12, 0, 0], matching: 4)) == profile else {
        throw MouseProtocolError.profileChanged
      }
    }
    return state
  }
}
