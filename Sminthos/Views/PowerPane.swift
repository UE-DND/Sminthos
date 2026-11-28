import MouseCore
import SwiftUI

struct PowerPane: View {
  let model: MouseModel
  let state: MouseState
  let editable: Bool
  let isBusy: Bool
  let apply: (MouseChange) -> Void

  @Environment(\.l10n) private var l10n

  private var powerReadingsIncomplete: Bool {
    (model.hasAutoPowerOff && state.lowBattery == nil)
      || (model.hasLowBatteryWarning && state.powerOff == nil)
  }

  var body: some View {
    Form {
      if model.hasBattery {
        Section(l10n.tr(.init("power.section.battery", defaultValue: "Battery Status"))) {
          if let level = state.battery {
            let charging = state.charging == true
            let tint = BatteryAppearance.tintColor(level: level, charging: charging)
            let batteryLevelTitle = l10n.tr(
              .init("power.batteryLevel", defaultValue: "Battery Level"))
            VStack(alignment: .leading, spacing: 10) {
              HStack(alignment: .firstTextBaseline, spacing: 8) {
                Image(systemName: BatteryAppearance.iconName(level: level, charging: charging))
                  .font(.title2)
                  .foregroundStyle(tint)
                Text("\(level)%")
                  .font(.system(.title2, design: .rounded, weight: .semibold))
                  .monospacedDigit()
                Spacer()
                Text(
                  BatteryAppearance.statusDescription(
                    level: level, charging: charging, using: l10n)
                )
                .font(.callout)
                .foregroundStyle(.secondary)
              }
              VStack(spacing: 6) {
                Gauge(value: Double(min(100, max(0, level))), in: 0...100) {
                  EmptyView()
                }
                .gaugeStyle(.linearCapacity)
                .tint(tint)
                .labelsHidden()
                .accessibilityLabel(batteryLevelTitle)
                .accessibilityValue("\(level)%")

                Text(batteryLevelTitle)
                  .font(.caption)
                  .foregroundStyle(.secondary)
              }
            }
            .padding(.vertical, 2)
          } else {
            LabeledContent(l10n.tr(.init("power.currentBattery", defaultValue: "Current Battery")))
            { UnknownValueText() }
          }
        }
      }

      if model.hasAutoPowerOff || model.hasLowBatteryWarning {
        Section {
          if model.hasAutoPowerOff {
            ValuePicker(
              title: l10n.tr(.init("power.autoSleep", defaultValue: "Auto Sleep After Idle")),
              value: state.powerOff,
              choices: [0, 1, 2, 3, 4, 255],
              label: { code in
                if code == 255 {
                  return l10n.tr(.init("power.autoSleep.never", defaultValue: "Never"))
                }
                let minutes = [1, 2, 3, 5, 10]
                if minutes.indices.contains(code) {
                  let count = minutes[code]
                  return l10n.tr(
                    .init("power.autoSleep.minutes", defaultValue: "\(count) min"))
                }
                return l10n.tr(
                  .init("performance.sensor.unknownLevel", defaultValue: "Unknown Level \(code)"))
              }
            ) { off in
              if let warning = state.lowBattery { apply(.power(off: off, warning: warning)) }
            }
            .disabled(state.lowBattery == nil)
          }

          if model.hasLowBatteryWarning {
            SettingSlider(
              title: l10n.tr(
                .init("power.lowBatteryWarning", defaultValue: "Low Battery Warning")),
              value: state.lowBattery,
              range: 0...model.batteryMax,
              step: model.batteryStep,
              unit: "%",
              isBusy: isBusy,
              valueText: {
                $0 == 0 ? l10n.tr(.init("power.off", defaultValue: "Off")) : "\($0)%"
              }
            ) { warning in
              if let off = state.powerOff { apply(.power(off: off, warning: warning)) }
            }
            .disabled(state.powerOff == nil)
          }
        } header: {
          Text(l10n.tr(.init("power.section.saving", defaultValue: "Power Saving & Alerts")))
        } footer: {
          if powerReadingsIncomplete {
            Text(
              l10n.tr(
                .init(
                  "power.footer.incomplete",
                  defaultValue:
                    "Auto sleep and low battery warning share the same firmware command; both values must be read before editing."
                )))
          }
        }
        .disabled(!editable)
      }
    }
    .formStyle(.grouped)
  }
}
