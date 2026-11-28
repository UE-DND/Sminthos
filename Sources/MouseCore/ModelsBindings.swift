import Foundation

public struct MouseButtonSlot: Identifiable, Hashable, Sendable {
  public let id: Int
  public let sourceCode: UInt16
  public let name: String
  /// Position in the two-byte action table after the five-byte report header.
  /// The firmware does not return joystick bindings in this table.
  public let readGroup: Int?
  public let readPosition: Int?
}

public struct MouseBindingAction: Identifiable, Hashable, Sendable {
  public let code: UInt16
  public let name: String
  public var id: UInt16 { code }

  fileprivate init(_ code: UInt16, _ name: String) {
    self.code = code
    self.name = name
  }
}

public struct MouseBindingGroup: Identifiable, Hashable, Sendable {
  public let id: String
  public let name: String
  public let actions: [MouseBindingAction]
}

private enum ButtonLayout {
  case standard, chakram, chakramX, spathaX, speedShift

  private typealias Action = MouseBindingAction

  private static var buttons: [Action] {
    [
      .init(0x01F0, SminthosLocalization.core("core.button.left", defaultValue: "Left Button")),
      .init(0x01F1, SminthosLocalization.core("core.button.right", defaultValue: "Right Button")),
      .init(
        0x01F2, SminthosLocalization.core("core.button.middle", defaultValue: "Middle Button")),
      .init(
        0x01E4, SminthosLocalization.core("core.button.back", defaultValue: "Back Side Button")),
      .init(
        0x01E5,
        SminthosLocalization.core("core.button.forward", defaultValue: "Forward Side Button")),
      .init(0x01E6, SminthosLocalization.core("core.button.dpi", defaultValue: "DPI Button")),
      .init(
        0x01E8, SminthosLocalization.core("core.button.scrollUp", defaultValue: "Scroll Up")),
      .init(
        0x01E9, SminthosLocalization.core("core.button.scrollDown", defaultValue: "Scroll Down")),
    ]
  }

  private static var joystick: [Action] {
    [
      .init(
        0x01D0, SminthosLocalization.core("core.button.joystickUp", defaultValue: "Joystick Up")),
      .init(
        0x01D1,
        SminthosLocalization.core("core.button.joystickDown", defaultValue: "Joystick Down")),
      .init(
        0x01D2,
        SminthosLocalization.core("core.button.joystickForward", defaultValue: "Joystick Forward")),
      .init(
        0x01D3,
        SminthosLocalization.core("core.button.joystickBackward", defaultValue: "Joystick Backward")
      ),
    ]
  }

  private static var axes: [Action] {
    [
      .init(
        0x01D7,
        SminthosLocalization.core("core.button.joystickNegY", defaultValue: "Joystick −Y")),
      .init(
        0x01D8,
        SminthosLocalization.core("core.button.joystickPosY", defaultValue: "Joystick +Y")),
      .init(
        0x01DA,
        SminthosLocalization.core("core.button.joystickNegX", defaultValue: "Joystick −X")),
      .init(
        0x01DB,
        SminthosLocalization.core("core.button.joystickPosX", defaultValue: "Joystick +X")),
    ]
  }

  private static var rapidFire: [Action] {
    [
      .init(
        0x01C0,
        SminthosLocalization.core(
          "core.action.rapidFireToggle", defaultValue: "Rapid Fire (Toggle)")),
      .init(
        0x01C1,
        SminthosLocalization.core("core.action.rapidFireHold", defaultValue: "Rapid Fire (Hold)")),
    ]
  }

  private static func sideButtons(_ suffixes: [String]) -> [Action] {
    suffixes.enumerated().map {
      let suffix = $0.element
      return .init(
        0x01EA + UInt16($0.offset),
        SminthosLocalization.core("core.button.side", defaultValue: "Side Button \(suffix)"))
    }
  }
  private static var numberedSides: [Action] { sideButtons(["1", "2", "3", "4", "5", "6"]) }
  private static var letteredSides: [Action] { sideButtons(["A", "B", "C", "D", "E", "F"]) }

  var slots: [MouseButtonSlot] {
    var result = [MouseButtonSlot]()
    func append(_ button: Action, group: Int? = nil, position: Int? = nil) {
      result.append(
        MouseButtonSlot(
          id: result.count, sourceCode: button.code, name: button.name,
          readGroup: group, readPosition: position))
    }
    for (position, button) in Self.buttons.enumerated() {
      if self == .chakramX, [3, 4].contains(position) { continue }
      append(button, group: 0, position: position)
    }
    if self == .chakram || self == .chakramX {
      for button in Self.joystick { append(button) }
    }
    if self == .chakramX {
      for (index, button) in Self.letteredSides.prefix(4).enumerated() {
        append(button, group: 1, position: index + 2)
      }
    }
    if self == .spathaX {
      for (index, button) in Self.numberedSides.enumerated() {
        append(button, group: 1, position: index)
      }
    }
    return result
  }

  var actions: [MouseBindingAction] {
    var result: [Action] = [
      .init(
        0x01F0, SminthosLocalization.core("core.action.leftClick", defaultValue: "Left Click")),
      .init(
        0x01F1, SminthosLocalization.core("core.action.rightClick", defaultValue: "Right Click")),
      .init(
        0x01F2, SminthosLocalization.core("core.action.middleClick", defaultValue: "Middle Click")),
      .init(
        0x01E3, SminthosLocalization.core("core.action.doubleClick", defaultValue: "Double Click")),
      .init(
        0x01E4,
        self == .chakramX
          ? SminthosLocalization.core("core.action.backLeft", defaultValue: "Back (Left)")
          : SminthosLocalization.core("core.action.back", defaultValue: "Back")),
      .init(
        0x01E5,
        self == .chakramX
          ? SminthosLocalization.core("core.action.forwardLeft", defaultValue: "Forward (Left)")
          : SminthosLocalization.core("core.action.forward", defaultValue: "Forward")),
    ]
    if self == .chakramX {
      result += [
        .init(
          0x01E1, SminthosLocalization.core("core.action.backRight", defaultValue: "Back (Right)")),
        .init(
          0x01E2,
          SminthosLocalization.core("core.action.forwardRight", defaultValue: "Forward (Right)")),
      ]
    }
    result += [
      .init(0x01E6, SminthosLocalization.core("core.action.dpiCycle", defaultValue: "Cycle DPI")),
      .init(0x01E7, SminthosLocalization.core("core.action.sniper", defaultValue: "Sniper Mode")),
      .init(
        0x01E8, SminthosLocalization.core("core.button.scrollUp", defaultValue: "Scroll Up")),
      .init(
        0x01E9, SminthosLocalization.core("core.button.scrollDown", defaultValue: "Scroll Down")),
    ]
    if self == .spathaX { result += Self.numberedSides }
    if self == .chakramX {
      result += Self.letteredSides
    } else {
      result += Self.rapidFire
    }
    if self == .chakramX || self == .chakram { result += Self.joystick + Self.axes }
    if self == .speedShift { result.append(.init(0x00FD, "Speed Shift")) }
    result.append(
      .init(0x0000, SminthosLocalization.core("core.action.disabled", defaultValue: "Disabled")))
    return result
  }
}

private var mediaGroup: MouseBindingGroup {
  MouseBindingGroup(
    id: "media",
    name: SminthosLocalization.core("core.binding.group.media", defaultValue: "Media"),
    actions: [
      .init(0xF6, SminthosLocalization.core("core.media.volumeUp", defaultValue: "Volume Up")),
      .init(0xF5, SminthosLocalization.core("core.media.volumeDown", defaultValue: "Volume Down")),
      .init(0xF2, SminthosLocalization.core("core.media.nextTrack", defaultValue: "Next Track")),
      .init(
        0xF3,
        SminthosLocalization.core("core.media.previousTrack", defaultValue: "Previous Track")),
      .init(0xF4, SminthosLocalization.core("core.media.mute", defaultValue: "Mute")),
      .init(
        0xF0, SminthosLocalization.core("core.media.playPause", defaultValue: "Play / Pause")),
      .init(0xF1, SminthosLocalization.core("core.media.stop", defaultValue: "Stop")),
    ])
}

private var keyboardGroup: MouseBindingGroup {
  var actions = [MouseBindingAction]()
  func add(_ start: UInt16, _ names: [String]) {
    actions += names.enumerated().map { MouseBindingAction(start + UInt16($0.offset), $0.element) }
  }
  add(0x04, "ABCDEFGHIJKLMNOPQRSTUVWXYZ".map(String.init))
  add(0x1E, "1234567890".map(String.init))
  add(
    0x28,
    [
      "Return", "Escape", "Backspace", "Tab",
      SminthosLocalization.core("core.key.space", defaultValue: "Space"),
      "-", "=", "[", "]",
    ])
  add(0x33, [";", "'"])
  add(0x36, [",", ".", "/"])
  add(0x3A, (1...12).map { "F\($0)" })
  // G-Helper's Windows host shortcut dispatcher intercepts these same twelve HID keycodes.
  // The firmware binding remains a normal F13–F24 key on macOS.
  add(0x68, (13...24).map { "F\($0)" })
  add(0x46, ["Print Screen"])
  add(0x49, ["Insert", "Home", "Page Up", "Delete", "End", "Page Down", "→", "←", "↓", "↑"])
  add(
    0x59,
    (1...9).map { digit in
      SminthosLocalization.core("core.key.numpadDigit", defaultValue: "Numpad \(digit)")
    } + [
      SminthosLocalization.core("core.key.numpadZero", defaultValue: "Numpad 0"),
      SminthosLocalization.core("core.key.numpadDot", defaultValue: "Numpad ."),
    ])
  add(
    0xE0,
    [
      SminthosLocalization.core("core.key.leftControl", defaultValue: "Left Control"),
      SminthosLocalization.core("core.key.leftShift", defaultValue: "Left Shift"),
      SminthosLocalization.core("core.key.leftOption", defaultValue: "Left Option"),
      SminthosLocalization.core("core.key.leftCommand", defaultValue: "Left Command"),
      SminthosLocalization.core("core.key.rightControl", defaultValue: "Right Control"),
      SminthosLocalization.core("core.key.rightShift", defaultValue: "Right Shift"),
      SminthosLocalization.core("core.key.rightOption", defaultValue: "Right Option"),
      SminthosLocalization.core("core.key.rightCommand", defaultValue: "Right Command"),
    ])
  return MouseBindingGroup(
    id: "keyboard",
    name: SminthosLocalization.core("core.binding.group.keyboard", defaultValue: "Keyboard"),
    actions: actions)
}

extension MouseModel {
  private var layout: ButtonLayout {
    if isKind(of: "ChakramX") { return .chakramX }
    if isKind(of: "Chakram") { return .chakram }
    if isKind(of: "SpathaX") { return .spathaX }
    return hasSpeedShift ? .speedShift : .standard
  }

  public var buttonSlots: [MouseButtonSlot] { layout.slots }
  public var bindingGroups: [MouseBindingGroup] {
    [
      MouseBindingGroup(
        id: "mouse",
        name: SminthosLocalization.core("core.binding.group.mouse", defaultValue: "Mouse"),
        actions: layout.actions),
      mediaGroup,
      keyboardGroup,
    ]
  }

  public func supportsBinding(_ code: UInt16) -> Bool {
    bindingGroups.contains { $0.actions.contains { $0.code == code } }
  }

  public func bindingName(for code: UInt16) -> String {
    for group in bindingGroups {
      if let action = group.actions.first(where: { $0.code == code }) { return action.name }
    }
    let hex = String(format: "0x%04X", code)
    return SminthosLocalization.core(
      "core.binding.unknown", defaultValue: "Unknown Action (\(hex))")
  }
}
