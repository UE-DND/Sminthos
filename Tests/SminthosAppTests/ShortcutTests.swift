import AppKit
import Carbon
import MouseCore
import MouseHID
import Testing

@testable import Sminthos

@MainActor
final class TestShortcutSystem: ShortcutSystem {
  var authorized = true
  var unavailable: Set<UInt16> = []
  var requests = 0
  private var handlers: [UInt16: () -> Void] = [:]
  private(set) var sent: [ShortcutChord] = []
  var registered: Set<UInt16> { Set(handlers.keys) }

  func hasPermission() -> Bool { authorized }
  func requestPermission() { requests += 1 }
  func register(_ code: UInt16, onPress: @escaping () -> Void) -> Bool {
    guard !unavailable.contains(code) else { return false }
    handlers[code] = onPress
    return true
  }

  func unregister(_ code: UInt16) { handlers[code] = nil }
  func send(_ chord: ShortcutChord) { sent.append(chord) }
  func press(_ code: UInt16) { handlers[code]?() }
}
