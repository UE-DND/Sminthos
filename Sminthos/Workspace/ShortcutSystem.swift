import AppKit
import Carbon
import CoreGraphics

struct ShortcutChord: Codable, Equatable {
  struct Modifiers: OptionSet, Codable {
    let rawValue: UInt8

    static let control = Self(rawValue: 1 << 0)
    static let option = Self(rawValue: 1 << 1)
    static let shift = Self(rawValue: 1 << 2)
    static let command = Self(rawValue: 1 << 3)
    static let all: Self = [.control, .option, .shift, .command]

    static let keys: [(Self, NSEvent.ModifierFlags, CGEventFlags, Int, String)] = [
      (.control, .control, .maskControl, kVK_Control, "⌃"),
      (.option, .option, .maskAlternate, kVK_Option, "⌥"),
      (.shift, .shift, .maskShift, kVK_Shift, "⇧"),
      (.command, .command, .maskCommand, kVK_Command, "⌘"),
    ]

    var symbols: String { Self.keys.filter { contains($0.0) }.map(\.4).joined() }
  }

  let keyCode: UInt16
  let modifiers: Modifiers
  let keyLabel: String

  var label: String { modifiers.symbols + keyLabel }

  var isValid: Bool {
    !modifiers.isEmpty && Modifiers.all.isSuperset(of: modifiers) && keyCode < 128
      && keyCode != kVK_CapsLock && keyCode != kVK_Function
      && !(kVK_Command...kVK_RightControl).contains(Int(keyCode))
      && keyCode != kVK_RightCommand && !ShortcutTrigger.keyCodes.contains(Int(keyCode))
      && !keyLabel.isEmpty
  }

  static func capture(_ event: NSEvent) -> Self? {
    let flags = event.modifierFlags
    let modifiers = Modifiers.keys.reduce(into: Modifiers()) { result, modifier in
      if flags.contains(modifier.1) { result.insert(modifier.0) }
    }
    let characters =
      event.characters(byApplyingModifiers: flags.intersection(.command))
      ?? event.charactersIgnoringModifiers ?? ""
    return capture(keyCode: event.keyCode, modifiers: modifiers, characters: characters)
  }

  static func capture(keyCode: UInt16, modifiers: Modifiers, characters: String) -> Self? {
    let keyLabel: String
    switch Int(keyCode) {
    case kVK_Escape: keyLabel = "⎋"
    case kVK_Return, kVK_ANSI_KeypadEnter: keyLabel = "↩"
    case kVK_Tab: keyLabel = "⇥"
    case kVK_Space: keyLabel = "␣"
    case kVK_Delete: keyLabel = "⌫"
    case kVK_ForwardDelete: keyLabel = "⌦"
    case kVK_LeftArrow: keyLabel = "←"
    case kVK_RightArrow: keyLabel = "→"
    case kVK_UpArrow: keyLabel = "↑"
    case kVK_DownArrow: keyLabel = "↓"
    case kVK_Home: keyLabel = "↖"
    case kVK_End: keyLabel = "↘"
    case kVK_PageUp: keyLabel = "⇞"
    case kVK_PageDown: keyLabel = "⇟"
    default:
      if let scalar = characters.unicodeScalars.first, (0xF704...0xF70F).contains(scalar.value) {
        keyLabel = "F\(scalar.value - 0xF703)"
      } else if characters.count == 1,
        characters.unicodeScalars.allSatisfy({ !CharacterSet.controlCharacters.contains($0) })
      {
        keyLabel = characters.uppercased()
      } else {
        return nil
      }
    }
    let chord = Self(keyCode: keyCode, modifiers: modifiers, keyLabel: keyLabel)
    return chord.isValid ? chord : nil
  }
}

enum ShortcutPreset: String, CaseIterable, Identifiable, Codable {
  case copy, paste, cut, undo, redo, selectAll

  var id: Self { self }

  var key: (character: String, ansi: Int) {
    switch self {
    case .copy: ("C", kVK_ANSI_C)
    case .paste: ("V", kVK_ANSI_V)
    case .cut: ("X", kVK_ANSI_X)
    case .undo, .redo: ("Z", kVK_ANSI_Z)
    case .selectAll: ("A", kVK_ANSI_A)
    }
  }

  var chord: ShortcutChord {
    let modifiers: ShortcutChord.Modifiers = self == .redo ? [.command, .shift] : [.command]
    return ShortcutChord(
      keyCode: Self.commandKey(for: key.character) ?? UInt16(key.ansi),
      modifiers: modifiers, keyLabel: key.character)
  }

  func title(using l10n: AppL10n) -> String {
    switch self {
    case .copy: l10n.tr(.init("shortcuts.copy", defaultValue: "Copy"))
    case .paste: l10n.tr(.init("shortcuts.paste", defaultValue: "Paste"))
    case .cut: l10n.tr(.init("shortcuts.cut", defaultValue: "Cut"))
    case .undo: l10n.tr(.init("shortcuts.undo", defaultValue: "Undo"))
    case .redo: l10n.tr(.init("shortcuts.redo", defaultValue: "Redo"))
    case .selectAll: l10n.tr(.init("shortcuts.selectAll", defaultValue: "Select All"))
    }
  }

  private static func commandKey(for character: String) -> UInt16? {
    guard let source = TISCopyCurrentKeyboardLayoutInputSource()?.takeRetainedValue(),
      let property = TISGetInputSourceProperty(source, kTISPropertyUnicodeKeyLayoutData)
    else { return nil }
    // This input-source property is a borrowed CFData, valid while source is retained.
    let data = Unmanaged<CFData>.fromOpaque(property).takeUnretainedValue()
    return withExtendedLifetime(source) {
      guard let bytes = CFDataGetBytePtr(data) else { return nil }
      let layout = UnsafeRawPointer(bytes).assumingMemoryBound(to: UCKeyboardLayout.self)
      for keyCode in UInt16(0)..<128 {
        var deadKeyState: UInt32 = 0
        var length = 0
        var buffer = [UniChar](repeating: 0, count: 4)
        let status = UCKeyTranslate(
          layout, keyCode, UInt16(kUCKeyActionDown), UInt32(cmdKey >> 8),
          UInt32(LMGetKbdType()), UInt32(kUCKeyTranslateNoDeadKeysMask), &deadKeyState,
          buffer.count, &length, &buffer)
        if status == noErr
          && String(decoding: buffer.prefix(length), as: UTF16.self).uppercased() == character
        {
          return keyCode
        }
      }
      return nil
    }
  }
}

enum ShortcutAction: Codable, Equatable {
  case preset(ShortcutPreset)
  case custom(ShortcutChord)

  var chord: ShortcutChord {
    switch self {
    case .preset(let preset): preset.chord
    case .custom(let chord): chord
    }
  }

  var isValid: Bool {
    if case .custom(let chord) = self { return chord.isValid }
    return true
  }

  func label(using l10n: AppL10n) -> String {
    switch self {
    case .preset(let preset):
      "\(preset.title(using: l10n)) \(preset == .redo ? "⇧⌘" : "⌘")\(preset.key.character)"
    case .custom(let chord): chord.label
    }
  }
}

enum ShortcutTrigger {
  static let codes: ClosedRange<UInt16> = 0x68...0x6F
  static let keyCodes = [kVK_F13, kVK_F14, kVK_F15, kVK_F16, kVK_F17, kVK_F18, kVK_F19, kVK_F20]
}

@MainActor
protocol ShortcutSystem: AnyObject {
  func hasPermission() -> Bool
  func requestPermission()
  func register(_ code: UInt16, onPress: @escaping () -> Void) -> Bool
  func unregister(_ code: UInt16)
  func send(_ chord: ShortcutChord)
}

@MainActor
final class MacShortcutSystem: ShortcutSystem {
  private static let signature: OSType = 0x536D_6E74  // Smnt
  private var handler: EventHandlerRef?
  private var hotKeys: [UInt16: (EventHotKeyRef, () -> Void)] = [:]
  private var pressed: Set<UInt16> = []

  func hasPermission() -> Bool { CGPreflightPostEventAccess() }
  func requestPermission() { _ = CGRequestPostEventAccess() }

  func register(_ code: UInt16, onPress: @escaping () -> Void) -> Bool {
    guard ShortcutTrigger.codes.contains(code), installHandler() else { return false }
    let keyCode = ShortcutTrigger.keyCodes[Int(code - ShortcutTrigger.codes.lowerBound)]
    let id = EventHotKeyID(signature: Self.signature, id: UInt32(code))
    var ref: EventHotKeyRef?
    let result = RegisterEventHotKey(
      UInt32(keyCode), 0, id, GetEventDispatcherTarget(), UInt32(kEventHotKeyExclusive), &ref)
    guard result == noErr, let ref else {
      removeIdleHandler()
      return false
    }
    hotKeys[code] = (ref, onPress)
    return true
  }

  func unregister(_ code: UInt16) {
    if let (ref, _) = hotKeys.removeValue(forKey: code) { UnregisterEventHotKey(ref) }
    pressed.remove(code)
    removeIdleHandler()
  }

  private func removeIdleHandler() {
    if hotKeys.isEmpty, let handler {
      RemoveEventHandler(handler)
      self.handler = nil
    }
  }

  private func installHandler() -> Bool {
    if handler != nil { return true }
    let types = [kEventHotKeyPressed, kEventHotKeyReleased].map {
      EventTypeSpec(eventClass: OSType(kEventClassKeyboard), eventKind: UInt32($0))
    }
    return InstallEventHandler(
      GetEventDispatcherTarget(),
      { _, event, context in
        guard let event, let context else { return OSStatus(eventNotHandledErr) }
        // The application dispatcher delivers Carbon events on the main thread.
        return MainActor.assumeIsolated {
          Unmanaged<MacShortcutSystem>.fromOpaque(context).takeUnretainedValue().handle(event)
        }
      },
      types.count, types, Unmanaged.passUnretained(self).toOpaque(), &handler) == noErr
  }

  private func handle(_ event: EventRef) -> OSStatus {
    var id = EventHotKeyID()
    guard
      GetEventParameter(
        event, OSType(kEventParamDirectObject), OSType(typeEventHotKeyID), nil,
        MemoryLayout<EventHotKeyID>.size, nil, &id) == noErr,
      id.signature == Self.signature, let code = UInt16(exactly: id.id),
      let (_, onPress) = hotKeys[code]
    else { return OSStatus(eventNotHandledErr) }
    if GetEventKind(event) == kEventHotKeyReleased {
      pressed.remove(code)
    } else if pressed.insert(code).inserted {
      onPress()
    }
    return noErr
  }

  func send(_ chord: ShortcutChord) {
    guard let source = CGEventSource(stateID: .hidSystemState) else { return }
    let events = Self.keyEvents(
      for: chord, source: source, physicalFlags: CGEventSource.flagsState(.hidSystemState))
    for event in events { event.post(tap: .cghidEventTap) }
  }

  static func keyEvents(
    for chord: ShortcutChord, source: CGEventSource, physicalFlags: CGEventFlags
  ) -> [CGEvent] {
    guard chord.isValid else { return [] }
    let modifierKeys = ShortcutChord.Modifiers.keys
    let wanted = modifierKeys.filter { chord.modifiers.contains($0.0) }
    var flags = modifierKeys.reduce(into: CGEventFlags()) { flags, modifier in
      if physicalFlags.contains(modifier.2) { flags.insert(modifier.2) }
    }
    let added = wanted.filter { !flags.contains($0.2) }
    var events: [CGEvent] = []
    func append(_ key: Int, down: Bool, flags: CGEventFlags) -> Bool {
      guard
        let event = CGEvent(keyboardEventSource: source, virtualKey: CGKeyCode(key), keyDown: down)
      else { return false }
      let keyFlags = event.flags.intersection([.maskNumericPad, .maskSecondaryFn, .maskHelp])
      event.flags = keyFlags.union(flags)
      events.append(event)
      return true
    }
    for modifier in added {
      flags.insert(modifier.2)
      guard append(modifier.3, down: true, flags: flags) else { return [] }
    }
    let key = Int(chord.keyCode)
    let chordFlags = wanted.reduce(into: CGEventFlags()) { $0.insert($1.2) }
    guard append(key, down: true, flags: chordFlags), append(key, down: false, flags: chordFlags)
    else { return [] }
    for modifier in added.reversed() {
      flags.remove(modifier.2)
      guard append(modifier.3, down: false, flags: flags) else { return [] }
    }
    return events
  }
}
