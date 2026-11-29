import Foundation

/// A readable or locally cached field with its protocol-specific equality rules.
private struct MutationField {
  let matches: (MouseState, MouseState) -> Bool
  let copy: (inout MouseState, MouseState) -> Void

  init<Value: Equatable>(
    _ field: WritableKeyPath<MouseState, Value>, equals: @escaping (Value, Value) -> Bool = (==)
  ) {
    matches = { equals($0[keyPath: field], $1[keyPath: field]) }
    copy = { $0[keyPath: field] = $1[keyPath: field] }
  }

  static func dpiStage(_ stage: Int) -> [Self] {
    [Self(\.dpi[stage]), Self(\.dpiY[stage]), Self(\.dpiColors[stage])]
  }
}

private enum MutationScope {
  case fields(dependencies: [MutationField], writes: [MutationField])
  case selectProfile(Int)

  /// A direct assignment does not rely on the previous value of its destination.
  static func set(_ field: MutationField) -> Self { .fields(dependencies: [], writes: [field]) }

  /// A compound edit depends on the previous values of all its fields.
  static func edit(_ fields: [MutationField]) -> Self {
    .fields(dependencies: fields, writes: fields)
  }

  func check(_ expected: MouseState, against live: MouseState) throws {
    if case .fields(let dependencies, _) = self,
      !dependencies.allSatisfy({ $0.matches(expected, live) })
    {
      throw MouseProtocolError.stale
    }
  }

  func expectedProfile(after live: MouseState) -> Int? {
    if case .selectProfile(let index) = self { return index }
    return live.profile
  }

  func advance(_ expected: inout MouseState, from readback: MouseState, previousProfile: Int?) {
    switch self {
    case .fields(_, let writes):
      for field in writes { field.copy(&expected, readback) }
    case .selectProfile(let index):
      // Reselecting the same profile cannot authorize concurrent edits to its settings.
      if previousProfile != index { expected = readback }
    }
  }
}

/// All fallible value conversions and compound command construction run before the first device mutation.
private struct Mutation {
  let packets: [[UInt8]]
  let scope: MutationScope
  let verify: (MouseState) -> Bool
  var writeOnly: [Int: UInt16] = [:]
  var shift: [Int: UInt16] = [:]

  init(_ packets: [[UInt8]], scope: MutationScope, verify: @escaping (MouseState) -> Bool) {
    self.packets = packets
    self.scope = scope
    self.verify = verify
  }
}

/// A batch stopped after the indicated number of changes had passed readback verification.
package struct PartialMouseWriteError: Error {
  package let applied: Int
  package let total: Int
  package let underlying: any Error
}

extension MouseSession {
  /// Check capabilities, ranges and any required companion values without communicating with the device.
  public func validate(_ change: MouseChange, against state: MouseState) throws {
    _ = try codec.plan(change, state: state)
  }

  public static func validate(
    _ change: MouseChange, model: MouseModel, booster: Bool, state: MouseState
  ) throws {
    _ = try MouseCodec(model: model, booster: booster).plan(change, state: state)
  }

  /// Check the device and active profile, issue each command once, save once, then read the actual configuration.
  public func apply(_ change: MouseChange, to current: MouseState) throws -> MouseState {
    try apply([change], to: current)
  }

  /// Applies changes in order, advancing conflict checks only for fields written by this batch.
  package func apply(_ changes: [MouseChange], to expected: MouseState) throws -> MouseState {
    var baseline = expected
    var latest = expected
    for (applied, change) in changes.enumerated() {
      do {
        latest = try apply(change, current: latest, baseline: &baseline)
      } catch  where applied > 0 {
        throw PartialMouseWriteError(applied: applied, total: changes.count, underlying: error)
      }
    }
    return latest
  }

  private func apply(_ change: MouseChange, current: MouseState, baseline: inout MouseState) throws
    -> MouseState
  {
    try validate(change, against: current)
    let live = try readState()
    if model.hasProfiles && model.profileCount > 1 {
      guard baseline.profile != nil, live.profile != nil else {
        throw MouseProtocolError.unavailable
      }
      guard live.profile == baseline.profile else { throw MouseProtocolError.profileChanged }
    }
    let mutation = try codec.plan(change, state: live)
    try mutation.scope.check(baseline, against: live)
    var sent = 0
    let refreshed: MouseState
    do {
      for body in mutation.packets {
        try exchange(body)
        sent += 1
      }
      try exchange([0x50, 0x03])
      refreshed = try readState()
    } catch MouseProtocolError.rejected where sent == 0 {
      throw MouseProtocolError.rejected
    } catch {
      throw MouseProtocolError.writeUncertain(error.localizedDescription)
    }
    guard refreshed.profile == mutation.scope.expectedProfile(after: live),
      mutation.verify(refreshed)
    else {
      throw MouseProtocolError.verification
    }
    var result = refreshed
    if current.profile == refreshed.profile {
      result.shiftBindings = current.shiftBindings
      for slot in model.buttonSlots where slot.readGroup == nil {
        result.bindings[slot.id] = current.bindings[slot.id]
      }
    }
    result.bindings.merge(mutation.writeOnly) { _, new in new }
    result.shiftBindings.merge(mutation.shift) { _, new in new }
    mutation.scope.advance(&baseline, from: result, previousProfile: live.profile)
    return result
  }

}

extension MouseCodec {
  private func dpiWord(_ value: Int) throws -> UInt16 {
    guard (model.minDPI...model.maxDPI).contains(value), value % model.dpiStep == 0,
      let word = UInt16(exactly: value / model.dpiStep - 1)
    else { throw MouseProtocolError.invalid }
    return word
  }

  private func rateByte(_ value: Int) throws -> UInt8 {
    guard model.pollingRates(booster: booster).contains(value),
      let index = (0..<8).first(where: { (125 << $0) == value })
    else { throw MouseProtocolError.invalid }
    return UInt8(index)
  }

  private func requireLinkedDPI(_ state: MouseState, stage: Int) throws {
    switch state.linkedDPI(at: stage, for: model) {
    case .success: return
    case .failure(.missingX), .failure(.missingY): throw MouseProtocolError.unavailable
    case .failure(.independentAxes): throw MouseProtocolError.independentDPI
    }
  }

  private func requireZoneModeOff(_ state: MouseState) throws {
    switch state.standardPerformanceRestriction(for: model) {
    case nil: return
    case .zoneModeUnread: throw MouseProtocolError.zoneModeUnavailable
    case .zoneModeEnabled: throw MouseProtocolError.invalid
    }
  }

  private func dpiPacket(stage: Int, value: Int, color: MouseRGB?) throws -> [UInt8] {
    guard stage >= 1, stage <= model.dpiCount else { throw MouseProtocolError.invalid }
    var packet: [UInt8] = [0x51, 0x31, UInt8(stage - 1), 0]
    packet += try dpiWord(value).littleBytes
    if model.hasDPIColors {
      guard let color else { throw MouseProtocolError.unavailable }
      packet += [color.r, color.g, color.b]
    }
    return packet
  }

  private func resize(_ state: MouseState, count: Int, remove: Int? = nil) throws -> Mutation {
    try requireZoneModeOff(state)
    guard model.canChangeDPICount, let original = state.activeDPICount(for: model),
      (2...model.dpiCount).contains(count)
    else { throw MouseProtocolError.invalid }
    if let remove, !(1...original).contains(remove) { throw MouseProtocolError.invalid }
    if model.hasXYDPI {
      for stage in 1...original { try requireLinkedDPI(state, stage: stage) }
    }
    var values: [Int: Int] = [:]
    var colors: [Int: MouseRGB] = [:]
    var packets: [[UInt8]] = [[0x51, 0x31, 0x0A, 0, UInt8(count)]]
    for stage in 1...count {
      let source = remove.map { stage >= $0 ? stage + 1 : stage } ?? stage
      if source > original {
        guard stage == 3 || stage == 4 else { throw MouseProtocolError.invalid }
        values[stage] = stage == 3 ? 1600 : 3200
        colors[stage] = stage == 3 ? MouseRGB(r: 0, g: 0, b: 255) : MouseRGB(r: 0, g: 128, b: 0)
      } else {
        values[stage] = state.dpi[source]
        colors[stage] = state.dpiColors[source]
      }
      guard let value = values[stage] else { throw MouseProtocolError.unavailable }
      packets.append(try dpiPacket(stage: stage, value: value, color: colors[stage]))
    }
    // Resizing depends on the full table, but only the count and the reissued stages are written.
    let table = [
      MutationField(\.dpi), MutationField(\.dpiY), MutationField(\.dpiColors),
      MutationField(\.dpiCount),
    ]
    let written = [MutationField(\.dpiCount)] + (1...count).flatMap(MutationField.dpiStage)
    return Mutation(packets, scope: .fields(dependencies: table, writes: written)) { after in
      after.dpiCount == count && values.allSatisfy { after.dpi[$0.key] == $0.value }
        && (!self.model.hasXYDPI || values.allSatisfy { after.dpiY[$0.key] == $0.value })
        && (!self.model.hasDPIColors || colors.allSatisfy { after.dpiColors[$0.key] == $0.value })
    }
  }

  private func bindingPacket(_ source: UInt16, _ destination: UInt16, shift: Bool = false)
    -> [UInt8]
  {
    [0x51, shift ? 0x23 : 0x21, 0, 0] + source.littleBytes + destination.littleBytes
  }

  private enum BindingGuard { case destination, shortcutTrigger }

  private func bind(
    _ state: MouseState, slot id: Int, action: UInt16, shift: Bool,
    rapidIntervals: [Int] = [50, 0, 0], guarding bindingGuard: BindingGuard? = nil
  ) throws -> Mutation {
    guard model.hasButtonBindings, model.supportsBinding(action),
      let slot = model.buttonSlots.first(where: { $0.id == id }),
      !shift || (model.hasSpeedShift && action != 0xFD && state.bindings[id] != 0xFD)
    else { throw MouseProtocolError.invalid }
    guard !state.bindings.isEmpty, slot.readGroup == nil || state.bindings[id] != nil else {
      throw MouseProtocolError.unavailable
    }
    var packets = [bindingPacket(slot.sourceCode, action, shift: shift)]
    if !shift, action == 0x01C0 || action == 0x01C1 {
      let words = try rapidIntervals.map { value -> UInt16 in
        guard let word = UInt16(exactly: value) else { throw MouseProtocolError.invalid }
        return word
      }
      packets.append([0x51, 0x22, 0, 0] + words.flatMap(\.littleBytes))
    }
    let field = MutationField(shift ? \.shiftBindings[id] : \.bindings[id])
    var dependencies =
      bindingGuard != nil && slot.readGroup != nil ? [MutationField(\.bindings[id])] : []
    if bindingGuard == .shortcutTrigger {
      for other in model.buttonSlots where other.readGroup != nil && other.id != id {
        guard state.bindings[other.id] != nil else { throw MouseProtocolError.unavailable }
        dependencies.append(
          MutationField(\.bindings[other.id], equals: { ($0 == action) == ($1 == action) }))
      }
    }
    var result = Mutation(packets, scope: .fields(dependencies: dependencies, writes: [field])) {
      after in
      shift || slot.readGroup == nil || after.bindings[id] == action
    }
    if shift {
      result.shift[id] = action
    } else if slot.readGroup == nil {
      result.writeOnly[id] = action
    }
    return result
  }

  fileprivate func plan(_ change: MouseChange, state: MouseState) throws -> Mutation {
    func scalar(
      _ key: UInt8, _ value: UInt8, writing field: MutationField,
      _ verified: @escaping (MouseState) -> Bool
    )
      -> Mutation
    {
      Mutation([[0x51, 0x31, key, 0, value]], scope: .set(field), verify: verified)
    }
    switch change {
    case .profile(let index):
      guard model.hasProfiles, (0..<model.profileCount).contains(index), state.profile != nil else {
        throw MouseProtocolError.invalid
      }
      return Mutation([[0x50, 0x02, UInt8(index)]], scope: .selectProfile(index)) {
        $0.profile == index
      }
    case .dpiStage(let stage):
      try requireZoneModeOff(state)
      guard model.canChangeDPIProfile, let count = state.activeDPICount(for: model),
        stage >= 1, stage <= count, state.dpiStage != nil
      else { throw MouseProtocolError.invalid }
      return scalar(
        0x09, try model.profileLayout.encodedDPIStage(stage), writing: MutationField(\.dpiStage)
      ) { $0.dpiStage == stage }
    case .dpi(let stage, let value, let color):
      try requireZoneModeOff(state)
      guard let count = state.activeDPICount(for: model), stage >= 1, stage <= count
      else {
        throw MouseProtocolError.unavailable
      }
      try requireLinkedDPI(state, stage: stage)
      let color = color ?? state.dpiColors[stage]
      let packet = try dpiPacket(stage: stage, value: value, color: color)
      return Mutation([packet], scope: .edit(MutationField.dpiStage(stage))) { after in
        after.dpi[stage] == value && (!self.model.hasXYDPI || after.dpiY[stage] == value)
          && (!self.model.hasDPIColors || after.dpiColors[stage] == color)
      }
    case .dpiCount(let count): return try resize(state, count: count)
    case .deleteDPI(let stage):
      guard let current = state.activeDPICount(for: model), current > 2 else {
        throw MouseProtocolError.unavailable
      }
      return try resize(state, count: current - 1, remove: stage)
    case .pollingRate(let rate):
      try requireZoneModeOff(state)
      guard model.canSetPollingRate, state.pollingRate != nil else {
        throw MouseProtocolError.unavailable
      }
      return scalar(
        model.performanceLayout.pollingRate.writeKey, try rateByte(rate),
        writing: MutationField(\.pollingRate)
      ) { $0.pollingRate == rate }
    case .power(let off, let warning):
      guard model.hasAutoPowerOff || model.hasLowBatteryWarning, state.powerOff != nil,
        state.lowBattery != nil,
        [0, 1, 2, 3, 4, 255].contains(off), (0...255).contains(warning), warning % energyScale == 0,
        !model.hasLowBatteryWarning
          || ((0...model.batteryMax).contains(warning) && warning % model.batteryStep == 0),
        model.hasAutoPowerOff || state.powerOff == off,
        model.hasLowBatteryWarning || state.lowBattery == warning
      else { throw MouseProtocolError.invalid }
      return Mutation(
        [[0x51, 0x37, 0, 0, UInt8(off), 0, UInt8(warning / energyScale)]],
        scope: .edit([MutationField(\.powerOff), MutationField(\.lowBattery)])
      ) {
        (!self.model.hasAutoPowerOff || $0.powerOff == off)
          && (!self.model.hasLowBatteryWarning || $0.lowBattery == warning)
      }
    case .liftOff(let lift):
      guard model.hasLiftOff, state.liftOff != nil, (0...1).contains(lift) else {
        throw MouseProtocolError.invalid
      }
      let packet: [UInt8] =
        simpleLiftOff ? [0x51, 0x35, 0, 0, UInt8(lift)] : [0x51, 0x35, 255, 0, 255, UInt8(lift)]
      return Mutation([packet], scope: .set(MutationField(\.liftOff))) { $0.liftOff == lift }
    case .snapping(let enabled):
      guard model.hasAngleSnapping, state.snapping != nil else {
        throw MouseProtocolError.unavailable
      }
      return scalar(
        model.performanceLayout.angleSnapping.writeKey, enabled ? 1 : 0,
        writing: MutationField(\.snapping)
      ) { $0.snapping == enabled }
    case .angle(let angle):
      guard model.hasAngleTuning, state.angle != nil,
        (model.angleMin...model.angleMax).contains(angle),
        (angle - model.angleMin) % model.angleStep == 0
      else { throw MouseProtocolError.invalid }
      let word = UInt16(bitPattern: Int16(angle))
      return Mutation(
        [[0x51, 0x31, 0x0B, 0] + word.littleBytes], scope: .set(MutationField(\.angle))
      ) { $0.angle == angle }
    case .debounce(let value):
      guard model.hasDebounce, state.debounce != nil,
        (model.debounceMin...model.debounceMax).contains(value)
      else { throw MouseProtocolError.invalid }
      return scalar(
        model.performanceLayout.debounce.writeKey, UInt8(value), writing: MutationField(\.debounce)
      ) { $0.debounce == value }
    case .acceleration(let value):
      guard model.hasAcceleration, state.acceleration != nil,
        (0...model.maxAcceleration).contains(value)
      else { throw MouseProtocolError.invalid }
      return scalar(7, UInt8(value), writing: MutationField(\.acceleration)) {
        $0.acceleration == value
      }
    case .deceleration(let value):
      guard model.hasDeceleration, state.deceleration != nil,
        (0...model.maxDeceleration).contains(value)
      else { throw MouseProtocolError.invalid }
      return scalar(8, UInt8(value), writing: MutationField(\.deceleration)) {
        $0.deceleration == value
      }
    case .motionSync(let enabled):
      guard model.hasMotionSync, state.motionSync != nil,
        !enabled || (state.pollingRate != nil && state.pollingRate != 8000)
      else { throw MouseProtocolError.invalid }
      return scalar(0x12, enabled ? 1 : 0, writing: MutationField(\.motionSync)) {
        $0.motionSync == enabled
      }
    case .zone(let enabled, let dpi, let rate):
      guard model.hasZoneMode, state.zoneMode != nil, [1000, 2000, 4000, 8000].contains(rate) else {
        throw MouseProtocolError.invalid
      }
      let packet: [UInt8] =
        [0x51, 0x44, 0, 0, enabled ? 1 : 0, try rateByte(rate)] + (try dpiWord(dpi).littleBytes)
      return Mutation(
        [packet],
        scope: .edit([
          MutationField(\.zoneMode), MutationField(\.zoneDPI), MutationField(\.zonePollingRate),
        ])
      ) {
        $0.zoneMode == enabled && $0.zoneDPI == dpi && $0.zonePollingRate == rate
      }
    case .lighting(let zone, let setting):
      let zones = zone == 3 ? model.lightingZones : [zone]
      guard zones.allSatisfy({ state.lighting[$0] != nil }) else {
        throw MouseProtocolError.unavailable
      }
      let fields = zones.map { zone in
        MutationField(\.lighting[zone], equals: model.hasSameAppearance)
      }
      return Mutation([try lightPacket(zone: zone, setting: setting)], scope: .edit(fields)) {
        after in
        zones.allSatisfy { self.model.hasSameAppearance(after.lighting[$0], as: setting) }
      }
    case .binding(let slot, let action, let shift):
      return try bind(state, slot: slot, action: action, shift: shift)
    case .guardedBinding(let slot, let action, let shift):
      return try bind(state, slot: slot, action: action, shift: shift, guarding: .destination)
    case .shortcutTrigger(let slot, let code, let shift):
      return try bind(state, slot: slot, action: code, shift: shift, guarding: .shortcutTrigger)
    case .rapidFire(let slot, let action, let left, let right, let middle):
      guard [0x01C0, 0x01C1].contains(action) else { throw MouseProtocolError.invalid }
      return try bind(
        state, slot: slot, action: action, shift: false, rapidIntervals: [left, right, middle])
    case .resetBindings:
      guard model.hasButtonBindings, !model.buttonSlots.isEmpty else {
        throw MouseProtocolError.invalid
      }
      let slots = model.buttonSlots
      guard slots.allSatisfy({ $0.readGroup == nil || state.bindings[$0.id] != nil }) else {
        throw MouseProtocolError.unavailable
      }
      let fields = slots.map { slot in MutationField(\.bindings[slot.id]) }
      var result = Mutation(
        slots.map { bindingPacket($0.sourceCode, $0.sourceCode) },
        scope: .fields(dependencies: [], writes: fields)
      ) { after in
        slots.allSatisfy { $0.readGroup == nil || after.bindings[$0.id] == $0.sourceCode }
      }
      for slot in slots where slot.readGroup == nil { result.writeOnly[slot.id] = slot.sourceCode }
      return result
    }
  }
}
