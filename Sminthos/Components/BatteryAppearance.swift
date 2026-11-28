import SwiftUI

enum BatteryAppearance {
  static func iconName(level: Int, charging: Bool) -> String {
    if charging { return "battery.100percent.bolt" }
    let bucket = min(4, max(0, Int((Double(level) / 25).rounded()))) * 25
    return "battery.\(bucket)percent"
  }

  static func tintColor(level: Int, charging: Bool) -> Color {
    if !charging && level <= 20 { return .red }
    return .green
  }

  static func statusDescription(level: Int, charging: Bool, using l10n: AppL10n) -> String {
    if charging {
      return level >= 100
        ? l10n.tr(.init("battery.fullyCharged", defaultValue: "Fully Charged (Plugged In)"))
        : l10n.tr(.init("battery.charging", defaultValue: "Charging"))
    }
    if level <= 20 {
      return l10n.tr(.init("battery.low", defaultValue: "Low Battery"))
    }
    return l10n.tr(.init("battery.onBattery", defaultValue: "On Battery"))
  }
}
