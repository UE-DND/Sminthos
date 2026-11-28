import MouseCore
import SwiftUI

struct LightingPane: View {
  let model: MouseModel
  let state: MouseState
  let editable: Bool
  let isBusy: Bool
  let commitColor: (MouseColorSetting, MouseRGB) -> ColorSubmission
  let apply: (MouseChange) -> Void

  @Environment(\.l10n) private var l10n
  @State private var selectedZone: UInt8?

  private let all: UInt8 = 3

  private func zoneName(for zone: UInt8) -> String {
    switch zone {
    case 0: return l10n.tr(.init("lighting.zone.logo", defaultValue: "Logo"))
    case 1: return l10n.tr(.init("lighting.zone.scroll", defaultValue: "Scroll Wheel"))
    case 2: return l10n.tr(.init("lighting.zone.underglow", defaultValue: "Underglow"))
    case 3: return l10n.tr(.init("lighting.zone.all", defaultValue: "All"))
    case 4: return l10n.tr(.init("lighting.zone.dock", defaultValue: "Dock"))
    default:
      let value = Int(zone)
      return l10n.tr(.init("lighting.zone.numbered", defaultValue: "Zone \(value)"))
    }
  }

  private func modeName(for mode: Int) -> String {
    switch UInt8(clamping: mode) {
    case 0: return l10n.tr(.init("lighting.mode.static", defaultValue: "Static"))
    case 1: return l10n.tr(.init("lighting.mode.breathing", defaultValue: "Breathing"))
    case 2: return l10n.tr(.init("lighting.mode.colorCycle", defaultValue: "Color Cycle"))
    case 3: return l10n.tr(.init("lighting.mode.rainbow", defaultValue: "Rainbow"))
    case 4: return l10n.tr(.init("lighting.mode.reactive", defaultValue: "Reactive"))
    case 5: return l10n.tr(.init("lighting.mode.comet", defaultValue: "Comet"))
    case 6: return l10n.tr(.init("lighting.mode.battery", defaultValue: "Battery"))
    case 0xF0: return l10n.tr(.init("lighting.mode.off", defaultValue: "Off"))
    default:
      return l10n.tr(.init("lighting.mode.unknown", defaultValue: "Unknown Effect \(mode)"))
    }
  }

  private var zones: [UInt8] { [all] + model.lightingZones.filter { $0 != all } }
  private var zone: UInt8 {
    if let selectedZone { return selectedZone }
    if let first = model.lightingZones.first,
      !model.lightingZones.allSatisfy({
        model.hasSameAppearance(state.lighting[first], as: state.lighting[$0])
      })
    {
      return first
    }
    return all
  }
  private var light: MouseLighting? {
    if zone == all, let first = model.lightingZones.first { return state.lighting[first] }
    return state.lighting[zone]
  }

  var body: some View {
    Form {
      if model.lightingZones.count > 1 {
        let zoneTitle = l10n.tr(.init("lighting.zone.section", defaultValue: "Lighting Zone"))
        Section(zoneTitle) {
          Picker(zoneTitle, selection: Binding(get: { zone }, set: { selectedZone = $0 })) {
            ForEach(zones, id: \.self) { z in
              Text(zoneName(for: z)).tag(z)
            }
          }
          .pickerStyle(.segmented)
          .labelsHidden()
          .accessibilityLabel(zoneTitle)
        }
      }

      Section {
        if let light {
          ValuePicker(
            title: l10n.tr(.init("lighting.effect", defaultValue: "Effect")),
            value: Int(light.mode),
            choices: model.lightingModes(for: zone).map(Int.init),
            label: { modeName(for: $0) }
          ) { mode in
            update(light) { $0.mode = UInt8(mode) }
          }

          if light.mode != 0xF0 {
            if model.maxBrightness == 4 {
              ValuePicker(
                title: l10n.tr(.init("lighting.brightness", defaultValue: "Brightness")),
                value: light.brightness,
                choices: [0, 1, 2, 3, 4],
                segmented: true,
                label: { "\($0 * 25)%" }
              ) { brightness in
                update(light) { $0.brightness = brightness }
              }
            } else {
              SettingSlider(
                title: l10n.tr(.init("lighting.brightness", defaultValue: "Brightness")),
                value: light.brightness,
                range: 0...model.maxBrightness,
                unit: model.maxBrightness == 100 ? "%" : "",
                isBusy: isBusy
              ) { brightness in
                update(light) { $0.brightness = brightness }
              }
            }

            if model.supportsRandomColor(for: light.mode) {
              SettingToggle(
                title: l10n.tr(.init("lighting.randomColor", defaultValue: "Random Color")),
                value: light.random
              ) { random in
                update(light) { $0.random = random }
              }
            }

            if model.supportsColor(for: light.mode)
              && !(model.supportsRandomColor(for: light.mode) && light.random)
            {
              let setting = MouseColorSetting.lighting(zone: zone, mode: light.mode)
              SettingColorRow(
                title: l10n.tr(.init("lighting.color", defaultValue: "Lighting Color")),
                color: light.color
              ) { color in
                commitColor(setting, color)
              }
              .id("light-color-\(zone)-\(light.mode)")
            }

            if model.supportsSpeed(for: light.mode) {
              ValuePicker(
                title: l10n.tr(.init("lighting.speed", defaultValue: "Animation Speed")),
                value: light.speed,
                choices: [9, 7, 5],
                segmented: true,
                label: { speed in
                  switch speed {
                  case 9: l10n.tr(.init("lighting.speed.slow", defaultValue: "Slow"))
                  case 7: l10n.tr(.init("lighting.speed.medium", defaultValue: "Medium"))
                  case 5: l10n.tr(.init("lighting.speed.fast", defaultValue: "Fast"))
                  default:
                    l10n.tr(
                      .init("lighting.speed.unknown", defaultValue: "Unknown Speed \(speed)"))
                  }
                }
              ) { speed in
                update(light) { $0.speed = speed }
              }
            }

            if model.supportsDirection(for: light.mode) {
              ValuePicker(
                title: l10n.tr(.init("lighting.direction", defaultValue: "Animation Direction")),
                value: light.direction,
                choices: [0, 1],
                segmented: true,
                label: { direction in
                  switch direction {
                  case 0:
                    l10n.tr(.init("lighting.direction.clockwise", defaultValue: "Clockwise"))
                  case 1:
                    l10n.tr(
                      .init(
                        "lighting.direction.counterclockwise", defaultValue: "Counterclockwise"))
                  default:
                    l10n.tr(
                      .init(
                        "lighting.direction.unknown",
                        defaultValue: "Unknown Direction \(direction)"))
                  }
                }
              ) { direction in
                update(light) { $0.direction = direction }
              }
            }
          }
        } else {
          LabeledContent(l10n.tr(.init("lighting.currentEffect", defaultValue: "Current Effect"))) {
            UnknownValueText()
          }
        }
      } header: {
        Text(l10n.tr(.init("lighting.section.effect", defaultValue: "Lighting Effects")))
      } footer: {
        if light?.mode == 0xF0 {
          Text(
            l10n.tr(
              .init(
                "lighting.footer.off",
                defaultValue:
                  "Mouse lighting is turned off. Switch to another effect to adjust brightness and color."
              )))
        }
      }
      .disabled(!editable)
    }
    .formStyle(.grouped)
  }

  private func update(_ current: MouseLighting, mutation: (inout MouseLighting) -> Void) {
    var next = current
    mutation(&next)
    if next != current { apply(.lighting(zone: zone, setting: next)) }
  }
}
