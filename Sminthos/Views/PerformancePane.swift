import MouseCore
import SwiftUI

extension StandardPerformanceRestriction {
  func explanation(using l10n: AppL10n) -> String {
    switch self {
    case .zoneModeEnabled:
      l10n.tr(
        .init(
          "performance.dpi.footer.zoneLocked",
          defaultValue:
            "Zone Mode is currently active; standard DPI and polling rate cannot be adjusted."))
    case .zoneModeUnread:
      l10n.tr(
        .init(
          "performance.dpi.footer.zoneUnread",
          defaultValue:
            "Refresh the mouse settings to read Zone Mode before adjusting standard DPI or polling rate."
        ))
    }
  }
}

struct PerformancePane: View {
  let model: MouseModel
  let state: MouseState
  let booster: Bool
  let editable: Bool
  let isBusy: Bool
  let commitColor: (MouseColorSetting, MouseRGB) -> ColorSubmission
  let apply: (MouseChange) -> Void

  @Environment(\.l10n) private var l10n
  @State private var editingStage: Int?
  @State private var deleteStage: Int?

  private var count: Int { state.activeDPICount(for: model) ?? 0 }
  private var stage: Int? {
    guard count > 0 else { return nil }
    if !model.canChangeDPIProfile, let editingStage, editingStage <= count { return editingStage }
    if let selected = state.dpiStage, (1...count).contains(selected) { return selected }
    return count == 1 ? 1 : nil
  }

  private var hasSensorControls: Bool {
    model.canSetPollingRate || model.hasAngleSnapping || model.hasAngleTuning
      || model.hasLiftOff || model.hasDebounce || model.hasAcceleration
      || model.hasDeceleration || model.hasMotionSync
  }

  private var standardPerformanceRestriction: StandardPerformanceRestriction? {
    state.standardPerformanceRestriction(for: model)
  }

  private func linkedDPI(at stage: Int) -> Int? {
    try? state.linkedDPI(at: stage, for: model).get()
  }

  private func canEditDPI(_ stage: Int) -> Bool {
    linkedDPI(at: stage) != nil && (!model.hasDPIColors || state.dpiColors[stage] != nil)
  }

  private var canResize: Bool {
    guard model.canChangeDPICount, count > 0 else { return false }
    return (1...count).allSatisfy(canEditDPI)
  }

  var body: some View {
    if model.dpiCount == 0 && !hasSensorControls && !model.hasZoneMode {
      ContentUnavailableView(
        l10n.tr(
          .init("performance.empty.title", defaultValue: "No Adjustable Performance Settings")),
        systemImage: "scope",
        description: Text(
          l10n.tr(
            .init(
              "performance.empty.description",
              defaultValue: "This model has no configurable DPI or sensor parameters.")))
      )
    } else {
      Form {
        if model.dpiCount > 0 {
          dpiSection.disabled(!editable || standardPerformanceRestriction != nil)
        }
        if hasSensorControls { sensorSection.disabled(!editable) }
        if model.hasZoneMode { zoneSection.disabled(!editable) }
      }
      .formStyle(.grouped)
      .alert(
        l10n.tr(.init("performance.deleteDPI.title", defaultValue: "Delete DPI Stage?")),
        isPresented: Binding(get: { deleteStage != nil }, set: { if !$0 { deleteStage = nil } }),
        presenting: deleteStage
      ) { stage in
        Button(l10n.tr(.init("action.cancel", defaultValue: "Cancel")), role: .cancel) {}
        Button(
          l10n.tr(
            .init("performance.deleteDPI.confirm", defaultValue: "Delete Stage \(stage)")),
          role: .destructive
        ) {
          apply(.deleteDPI(stage: stage))
        }
      } message: { stage in
        Text(
          l10n.tr(
            .init(
              "performance.deleteDPI.message",
              defaultValue: "Removes DPI stage \(stage) and shifts subsequent stages forward.")))
      }
    }
  }

  // MARK: - DPI

  private var dpiSection: some View {
    Section {
      if count > 0 {
        dpiStageStrip
      } else {
        LabeledContent(
          l10n.tr(.init("performance.dpi.enabledStages", defaultValue: "Enabled DPI Stages"))
        ) { UnknownValueText() }
      }
      if let stage {
        let stageSensitivityTitle = l10n.tr(
          .init("performance.dpi.stageSensitivity", defaultValue: "Stage \(stage) Sensitivity"))
        let sensitivity = linkedDPI(at: stage)
        if model.hasXYDPI && sensitivity == nil {
          LabeledContent(stageSensitivityTitle) {
            HStack(spacing: 12) {
              axisBadge("X", value: state.dpi[stage])
              axisBadge("Y", value: state.dpiY[stage])
            }
            .textSelection(.enabled)
          }
        } else {
          SettingSlider(
            title: stageSensitivityTitle,
            value: sensitivity,
            range: model.minDPI...model.maxDPI,
            step: model.dpiStep,
            unit: "DPI",
            logarithmic: true,
            textEntry: true,
            isBusy: isBusy
          ) { value in
            apply(.dpi(stage: stage, value: value, color: state.dpiColors[stage]))
          }
          .id("dpi-slider-\(stage)")
          .disabled(!canEditDPI(stage))
        }

        if model.hasDPIColors, state.dpi[stage] != nil {
          SettingColorRow(
            title: l10n.tr(.init("performance.dpi.stageColor", defaultValue: "Stage Color")),
            color: state.dpiColors[stage]
          ) { color in
            commitColor(.dpi(stage: stage), color)
          }
          .id("dpi-color-\(stage)")
          .disabled(!canEditDPI(stage))
        }
      }
    } header: {
      HStack {
        Text(l10n.tr(.init("performance.dpi.section", defaultValue: "DPI Sensitivity")))
        Spacer()
        if canResize {
          HStack(spacing: 4) {
            if count > 2, let stage {
              let deleteLabel = l10n.tr(
                .init("performance.deleteDPI.confirm", defaultValue: "Delete Stage \(stage)"))
              Button {
                deleteStage = stage
              } label: {
                Image(systemName: "minus")
              }
              .buttonStyle(.borderless)
              .help(deleteLabel)
              .accessibilityLabel(deleteLabel)
            }
            if count < model.dpiCount {
              let addLabel = l10n.tr(
                .init("performance.dpi.addStage", defaultValue: "Add DPI Stage"))
              Button {
                apply(.dpiCount(count + 1))
              } label: {
                Image(systemName: "plus")
              }
              .buttonStyle(.borderless)
              .help(addLabel)
              .accessibilityLabel(addLabel)
            }
          }
        }
      }
    } footer: {
      if let footer = dpiFooter {
        Text(footer)
      }
    }
  }

  private var dpiStageStrip: some View {
    HStack(spacing: 8) {
      ForEach(0..<count, id: \.self) { index in
        let number = index + 1
        let isSelected = stage == number
        Button {
          if model.canChangeDPIProfile {
            if state.dpiStage != number { apply(.dpiStage(number)) }
          } else {
            editingStage = number
          }
        } label: {
          VStack(spacing: 4) {
            HStack(spacing: 5) {
              if model.hasDPIColors, let color = state.dpiColors[number] {
                Circle()
                  .fill(color.uiColor)
                  .frame(width: 8, height: 8)
                  .overlay { Circle().strokeBorder(.primary.opacity(0.2), lineWidth: 0.5) }
              }
              Text("DPI \(number)")
                .font(.caption)
                .foregroundStyle(isSelected ? .primary : .secondary)
            }
            Text(state.dpi[number].map(String.init) ?? "—")
              .font(.system(.title3, design: .rounded, weight: .semibold))
              .monospacedDigit()
          }
          .frame(maxWidth: .infinity, minHeight: 52)
          .background(
            isSelected ? Color.accentColor.opacity(0.14) : Color.primary.opacity(0.035),
            in: RoundedRectangle(cornerRadius: 8)
          )
          .overlay {
            RoundedRectangle(cornerRadius: 8)
              .strokeBorder(
                isSelected ? Color.accentColor : Color.primary.opacity(0.08),
                lineWidth: isSelected ? 1.5 : 0.75
              )
          }
          .contentShape(RoundedRectangle(cornerRadius: 8))
        }
        .buttonStyle(.plain)
        .disabled(model.canChangeDPIProfile && state.dpiStage == nil)
        .accessibilityAddTraits(isSelected ? .isSelected : [])
        .contextMenu {
          if canResize, count > 2 {
            Button(
              l10n.tr(
                .init("performance.deleteDPI.confirm", defaultValue: "Delete Stage \(number)")),
              role: .destructive
            ) {
              deleteStage = number
            }
          }
        }
      }
    }
    .padding(.vertical, 2)
  }

  private func axisBadge(_ axis: String, value: Int?) -> some View {
    HStack(spacing: 4) {
      Text(axis)
        .font(.caption.weight(.semibold))
        .foregroundStyle(.secondary)
      Text(
        value.map(String.init) ?? l10n.tr(.init("control.notRead", defaultValue: "Not Read"))
      )
      .monospacedDigit()
    }
    .padding(.horizontal, 8)
    .padding(.vertical, 3)
    .background(.quaternary, in: RoundedRectangle(cornerRadius: 5))
  }

  private var dpiFooter: String? {
    var notes: [String] = []
    if let standardPerformanceRestriction {
      notes.append(standardPerformanceRestriction.explanation(using: l10n))
    }
    if let stage, model.hasXYDPI, linkedDPI(at: stage) == nil {
      notes.append(
        l10n.tr(
          .init(
            "performance.dpi.footer.independentXY",
            defaultValue:
              "Linked sensitivity and stage color can only be edited when X and Y axes have matching values."
          )))
    }
    if !model.canChangeDPIProfile, count > 1 {
      notes.append(
        l10n.tr(
          .init(
            "performance.dpi.footer.viewOnlyStage",
            defaultValue:
              "On this model, selecting a stage above edits it without switching the active stage on the mouse."
          )))
    }
    return notes.isEmpty ? nil : notes.joined(separator: " ")
  }

  // MARK: - Sensor

  private var sensorSection: some View {
    Section {
      if model.canSetPollingRate {
        ValuePicker(
          title: l10n.tr(.init("performance.sensor.pollingRate", defaultValue: "Polling Rate")),
          value: state.pollingRate,
          choices: model.pollingRates(booster: booster),
          label: { "\($0) Hz" }
        ) { apply(.pollingRate($0)) }
        .disabled(standardPerformanceRestriction != nil)
      }

      if model.hasLiftOff {
        ValuePicker(
          title: l10n.tr(.init("performance.sensor.liftOff", defaultValue: "Lift-Off Distance")),
          value: state.liftOff,
          choices: [0, 1],
          segmented: true,
          label: { level in
            switch level {
            case 0:
              l10n.tr(.init("performance.sensor.liftOff.low", defaultValue: "Low"))
            case 1:
              l10n.tr(.init("performance.sensor.liftOff.high", defaultValue: "High"))
            default:
              l10n.tr(
                .init("performance.sensor.unknownLevel", defaultValue: "Unknown Level \(level)"))
            }
          }
        ) { apply(.liftOff($0)) }
      }

      if model.hasAngleSnapping {
        SettingToggle(
          title: l10n.tr(.init("performance.sensor.angleSnapping", defaultValue: "Angle Snapping")),
          value: state.snapping
        ) { apply(.snapping($0)) }
      }

      if model.hasAngleTuning {
        SettingSlider(
          title: l10n.tr(.init("performance.sensor.angleTuning", defaultValue: "Angle Tuning")),
          value: state.angle,
          range: model.angleMin...model.angleMax,
          step: model.angleStep,
          unit: "°",
          isBusy: isBusy,
          showResetToZero: true,
          valueText: { $0 > 0 ? "+\($0)°" : "\($0)°" }
        ) { apply(.angle($0)) }
      }

      if model.hasMotionSync {
        SettingToggle(
          title: l10n.tr(.init("performance.sensor.motionSync", defaultValue: "Motion Sync")),
          value: state.pollingRate == 8000 ? false : state.motionSync
        ) { apply(.motionSync($0)) }
        .disabled(state.pollingRate == 8000 || state.pollingRate == nil)
      }

      if model.hasDebounce {
        ValuePicker(
          title: l10n.tr(.init("performance.sensor.debounce", defaultValue: "Button Debounce")),
          value: state.debounce,
          choices: Array(model.debounceMin...model.debounceMax),
          label: { "\(model.debounceMilliseconds($0)) ms" }
        ) { apply(.debounce($0)) }
      }

      if model.hasAcceleration {
        SettingSlider(
          title: l10n.tr(.init("performance.sensor.acceleration", defaultValue: "Acceleration")),
          value: state.acceleration,
          range: 0...model.maxAcceleration,
          isBusy: isBusy
        ) { apply(.acceleration($0)) }
      }

      if model.hasDeceleration {
        SettingSlider(
          title: l10n.tr(.init("performance.sensor.deceleration", defaultValue: "Deceleration")),
          value: state.deceleration,
          range: 0...model.maxDeceleration,
          isBusy: isBusy
        ) { apply(.deceleration($0)) }
      }
    } header: {
      Text(l10n.tr(.init("performance.sensor.section", defaultValue: "Sensor")))
    } footer: {
      if let footer = sensorFooter {
        Text(footer)
      }
    }
  }

  private var sensorFooter: String? {
    var notes: [String] = []
    if booster && model.pollingRates(booster: true).contains(8000) {
      notes.append(
        l10n.tr(
          .init(
            "performance.sensor.footer.booster",
            defaultValue: "OMNI Polling Rate Booster detected; up to 8000 Hz supported.")))
    }
    if model.hasMotionSync && state.pollingRate == 8000 {
      notes.append(
        l10n.tr(
          .init(
            "performance.sensor.footer.motionSync8k",
            defaultValue: "Motion Sync is automatically disabled and unavailable at 8000 Hz.")))
    }
    return notes.isEmpty ? nil : notes.joined(separator: " ")
  }

  // MARK: - Zone Mode

  private var zoneSection: some View {
    Section {
      if let mode = state.zoneMode, let dpi = state.zoneDPI, let rate = state.zonePollingRate {
        SettingToggle(
          title: l10n.tr(.init("performance.zone.enable", defaultValue: "Enable Zone Mode")),
          value: mode
        ) {
          apply(.zone(enabled: $0, dpi: dpi, pollingRate: rate))
        }
        if mode {
          SettingSlider(
            title: l10n.tr(.init("performance.zone.dpi", defaultValue: "Zone Mode Sensitivity")),
            value: dpi,
            range: model.minDPI...model.maxDPI,
            step: model.dpiStep,
            unit: "DPI",
            logarithmic: true,
            textEntry: true,
            isBusy: isBusy
          ) {
            apply(.zone(enabled: true, dpi: $0, pollingRate: rate))
          }
          ValuePicker(
            title: l10n.tr(
              .init("performance.zone.pollingRate", defaultValue: "Zone Mode Polling Rate")),
            value: rate,
            choices: [1000, 2000, 4000, 8000],
            label: { "\($0) Hz" }
          ) {
            apply(.zone(enabled: true, dpi: dpi, pollingRate: $0))
          }
        }
      } else {
        LabeledContent("Zone Mode") { UnknownValueText() }
      }
    } header: {
      Text("Zone Mode")
    } footer: {
      Text(
        l10n.tr(
          .init(
            "performance.zone.footer",
            defaultValue:
              "When enabled, Zone Mode overrides standard settings with dedicated esports sensitivity and high polling rate."
          )))
    }
  }
}
