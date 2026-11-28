import SwiftUI

struct UnknownValueText: View {
  var text: String?
  @Environment(\.l10n) private var l10n

  var body: some View {
    Text(text ?? l10n.tr(.init("control.notRead", defaultValue: "Not Read")))
      .foregroundStyle(.secondary)
  }
}

struct ValuePicker: View {
  let title: String
  let value: Int?
  let choices: [Int]
  var segmented = false
  var label: (Int) -> String = { String($0) }
  let select: (Int) -> Void

  var body: some View {
    if let value {
      let effectiveChoices = choices.contains(value) ? choices : [value] + choices
      let binding = Binding<Int>(
        get: { value },
        set: { if $0 != value { select($0) } }
      )
      if segmented {
        LabeledContent(title) {
          Picker(title, selection: binding) {
            ForEach(effectiveChoices, id: \.self) { item in
              Text(label(item)).tag(item)
            }
          }
          .pickerStyle(.segmented)
          .labelsHidden()
          .fixedSize()
        }
      } else {
        Picker(title, selection: binding) {
          ForEach(effectiveChoices, id: \.self) { item in
            Text(label(item)).tag(item)
          }
        }
        .pickerStyle(.menu)
      }
    } else {
      LabeledContent(title) { UnknownValueText() }
    }
  }
}

struct SettingToggle: View {
  let title: String
  let value: Bool?
  let select: (Bool) -> Void

  var body: some View {
    if let value {
      Toggle(title, isOn: Binding(get: { value }, set: { if $0 != value { select($0) } }))
    } else {
      LabeledContent(title) { UnknownValueText() }
    }
  }
}

struct SettingSlider: View {
  let title: String
  let value: Int?
  let range: ClosedRange<Int>
  var step = 1
  var unit = ""
  var logarithmic = false
  var textEntry = false
  var isBusy = false
  var showResetToZero = false
  var valueText: ((Int) -> String)?
  let commit: (Int) -> Void

  @Environment(\.l10n) private var l10n
  @State private var dragValue: Int?
  @State private var pendingCommit: Int?
  @State private var field = ""
  @State private var fieldError = false
  @FocusState private var isFieldFocused: Bool

  var body: some View {
    if let value {
      let displayed = dragValue ?? pendingCommit ?? value
      VStack(alignment: .leading, spacing: 6) {
        LabeledContent(title) {
          if textEntry {
            HStack(spacing: 6) {
              TextField(title, text: $field)
                .labelsHidden()
                .multilineTextAlignment(.trailing)
                .monospacedDigit()
                .frame(width: 72)
                .textFieldStyle(.roundedBorder)
                .focused($isFieldFocused)
                .onSubmit { submit(current: value) }
                .onExitCommand { cancelEdit(current: value) }
              if !unit.isEmpty {
                Text(unit).foregroundStyle(.secondary)
              }
              Stepper(
                title,
                value: Binding(
                  get: { displayed },
                  set: { next in
                    let clamped = min(range.upperBound, max(range.lowerBound, next))
                    guard !isBusy, clamped != value else { return }
                    isFieldFocused = false
                    fieldError = false
                    pendingCommit = clamped
                    field = String(clamped)
                    commit(clamped)
                  }
                ),
                in: range,
                step: step
              )
              .labelsHidden()
              .controlSize(.small)
            }
          } else {
            HStack(spacing: 8) {
              if showResetToZero, range.contains(0), displayed != 0 {
                Button(l10n.tr(.init("action.resetToZero", defaultValue: "Reset"))) {
                  guard !isBusy else { return }
                  pendingCommit = 0
                  commit(0)
                }
                .buttonStyle(.borderless)
                .font(.caption)
                .foregroundStyle(.tint)
              }
              Text(formatted(displayed))
                .monospacedDigit()
                .foregroundStyle(.secondary)
            }
          }
        }

        if range.upperBound > range.lowerBound {
          Slider(
            value: Binding(
              get: { position(displayed) },
              set: { newPosition in
                let quantized = quantize(newPosition)
                dragValue = quantized
                fieldError = false
                if textEntry { field = String(quantized) }
              }
            ),
            in: 0...1,
            onEditingChanged: { active in
              if !active, let target = dragValue {
                dragValue = nil
                if !isBusy, target != value {
                  pendingCommit = target
                  if textEntry { field = String(target) }
                  commit(target)
                } else if textEntry {
                  field = String(value)
                }
              }
            }
          )
          .labelsHidden()
          .accessibilityLabel(title)
          .accessibilityValue(formatted(displayed))
          .accessibilityAdjustableAction { direction in
            let delta = direction == .increment ? step : -step
            let next = min(range.upperBound, max(range.lowerBound, value + delta))
            if !isBusy, next != value {
              pendingCommit = next
              commit(next)
            }
          }

          if range.lowerBound < 0 && range.upperBound > 0 {
            HStack {
              Text("\(range.lowerBound)\(unit)")
              Spacer()
              Text("0\(unit)")
              Spacer()
              Text("+\(range.upperBound)\(unit)")
            }
            .font(.caption2)
            .monospacedDigit()
            .foregroundStyle(.secondary)
          } else if textEntry {
            HStack {
              Text("\(range.lowerBound)")
              Spacer()
              Text("\(range.upperBound)")
            }
            .font(.caption2)
            .monospacedDigit()
            .foregroundStyle(.secondary)
          }
        }

        if fieldError {
          let lower = range.lowerBound
          let upper = range.upperBound
          Text(
            l10n.tr(
              .init(
                "control.rangeError",
                defaultValue: "Enter a value between \(lower) and \(upper) in steps of \(step)."))
          )
          .font(.caption)
          .foregroundStyle(.red)
        }
      }
      .onChange(of: value, initial: true) { _, next in
        pendingCommit = nil
        dragValue = nil
        fieldError = false
        if !isFieldFocused { field = String(next) }
      }
      .onChange(of: isBusy) { _, busy in
        if !busy, pendingCommit != nil {
          pendingCommit = nil
          if !isFieldFocused { field = String(value) }
        }
      }
      .onChange(of: isFieldFocused) { _, focused in
        if !focused, textEntry {
          let trimmed = field.trimmingCharacters(in: .whitespaces)
          if trimmed.isEmpty {
            cancelEdit(current: value)
          } else if trimmed != String(displayed) {
            submit(current: value)
          }
        }
      }
    } else {
      LabeledContent(title) { UnknownValueText() }
    }
  }

  private func formatted(_ number: Int) -> String {
    if let valueText { return valueText(number) }
    return "\(number)\(unit)"
  }

  private func position(_ value: Int) -> Double {
    let v = Double(min(range.upperBound, max(value, range.lowerBound)))
    let lo = Double(range.lowerBound)
    let hi = Double(range.upperBound)
    if logarithmic && lo > 0 { return log(v / lo) / log(hi / lo) }
    return (v - lo) / (hi - lo)
  }

  private func quantize(_ position: Double) -> Int {
    let lo = Double(range.lowerBound)
    let hi = Double(range.upperBound)
    let v = logarithmic && lo > 0 ? lo * pow(hi / lo, position) : lo + (hi - lo) * position
    let ticks = Int(((v - lo) / Double(step)).rounded())
    return min(range.upperBound, max(range.lowerBound, range.lowerBound + ticks * step))
  }

  private func submit(current: Int) {
    let trimmed = field.trimmingCharacters(in: .whitespaces)
    guard let parsed = Int(trimmed), range.contains(parsed),
      (parsed - range.lowerBound).isMultiple(of: step)
    else {
      fieldError = true
      return
    }
    fieldError = false
    guard !isBusy else {
      field = String(current)
      return
    }
    if parsed != current {
      pendingCommit = parsed
      field = String(parsed)
      commit(parsed)
    } else {
      field = String(current)
    }
  }

  private func cancelEdit(current: Int) {
    field = String(current)
    fieldError = false
    isFieldFocused = false
  }
}
