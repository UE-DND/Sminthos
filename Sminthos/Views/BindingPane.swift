import MouseCore
import SwiftUI

struct BindingPane: View {
  let model: MouseModel
  let state: MouseState
  let editable: Bool
  let isBusy: Bool
  let apply: (MouseChange) -> Void
  let requestReset: () -> Void

  @Environment(\.l10n) private var l10n
  @State private var shift = false
  @State private var hoveredSlot: Int?
  @State private var highlightedSlot: Int?
  @State private var highlightTask: Task<Void, Never>?

  private var activeSlot: Int? { hoveredSlot ?? highlightedSlot }

  var body: some View {
    ScrollViewReader { reader in
      Form {
        Section(l10n.tr(.init("bindings.section.diagram", defaultValue: "Button Layout"))) {
          ButtonDiagram(slots: model.buttonSlots, activeSlot: activeSlot) { slotID in
            focusSlot(slotID, using: reader)
          }
        }

        Section {
          if model.hasSpeedShift {
            let layerTitle = l10n.tr(.init("bindings.layer", defaultValue: "Button Layer"))
            LabeledContent(layerTitle) {
              Picker(layerTitle, selection: $shift) {
                Text(l10n.tr(.init("bindings.layer.standard", defaultValue: "Standard"))).tag(false)
                Text("Speed Shift").tag(true)
              }
              .pickerStyle(.segmented)
              .labelsHidden()
              .fixedSize()
            }
          }

          ForEach(model.buttonSlots) { slot in
            bindingRow(slot)
              .id(slot.id)
              .onHover { hovering in
                if hovering {
                  hoveredSlot = slot.id
                } else if hoveredSlot == slot.id {
                  hoveredSlot = nil
                }
              }
              .listRowBackground(
                highlightedSlot == slot.id
                  ? Color.accentColor.opacity(0.14)
                  : nil
              )
          }
        } header: {
          Text(l10n.tr(.init("bindings.section.mapping", defaultValue: "Button Bindings")))
        } footer: {
          VStack(alignment: .leading, spacing: 8) {
            if let footer = bindingFooter {
              Text(footer)
            }

            Button(
              l10n.tr(.init("action.resetBindings", defaultValue: "Restore Default Bindings…"))
            ) {
              requestReset()
            }
            .disabled(!editable || state.bindings.isEmpty || shift)
            .frame(maxWidth: .infinity, alignment: .trailing)

            if shift {
              Text(
                l10n.tr(
                  .init(
                    "bindings.footer.resetStandardOnly",
                    defaultValue:
                      "Default bindings can only be restored on the Standard button layer.")))
            }
          }
        }
      }
      .formStyle(.grouped)
      .onDisappear {
        highlightTask?.cancel()
        highlightTask = nil
      }
    }
  }

  private func focusSlot(_ slotID: Int, using reader: ScrollViewProxy) {
    highlightTask?.cancel()
    withAnimation(.easeOut(duration: 0.2)) {
      highlightedSlot = slotID
      reader.scrollTo(slotID, anchor: .center)
    }
    highlightTask = Task {
      try? await Task.sleep(for: .milliseconds(1600))
      guard !Task.isCancelled else { return }
      withAnimation(.easeOut(duration: 0.35)) {
        if highlightedSlot == slotID { highlightedSlot = nil }
      }
    }
  }

  private var bindingFooter: String? {
    var notes: [String] = []
    if shift {
      notes.append(
        l10n.tr(
          .init(
            "bindings.footer.shift",
            defaultValue:
              "Firmware does not support reading back Speed Shift bindings; locally saved bindings are shown."
          )))
    } else if model.buttonSlots.contains(where: { $0.readGroup == nil }) {
      notes.append(
        l10n.tr(
          .init(
            "bindings.footer.writeOnly",
            defaultValue: "Write-only joystick slots show locally saved bindings.")))
    }
    return notes.isEmpty ? nil : notes.joined(separator: " ")
  }

  private func bindingRow(_ slot: MouseButtonSlot) -> some View {
    let locked = shift && state.bindings[slot.id] == 0xFD
    let code = (shift && !locked ? state.shiftBindings : state.bindings)[slot.id]
    let cached = shift || slot.readGroup == nil
    let label =
      code.map { model.bindingName(for: $0) }
      ?? (cached
        ? l10n.tr(.init("bindings.noLocalRecord", defaultValue: "No Local Record"))
        : l10n.tr(.init("control.notRead", defaultValue: "Not Read")))
    let menuLabel =
      if let code, !model.supportsBinding(code) {
        {
          let hex = String(format: "0x%04X", code)
          return l10n.tr(.init("bindings.unknownCode", defaultValue: "Unknown (\(hex))"))
        }()
      } else {
        label
      }

    return LabeledContent {
      Menu {
        ForEach(model.bindingGroups) { group in
          if group.id == "keyboard" {
            Menu(group.name) {
              ForEach(Self.categorizeKeyboard(group.actions, using: l10n)) { sub in
                Menu(sub.name) {
                  actionButtons(sub.actions, slot: slot, currentCode: code)
                }
              }
            }
          } else {
            Menu(group.name) {
              actionButtons(group.actions, slot: slot, currentCode: code)
            }
          }
        }
      } label: {
        Text(menuLabel)
      }
      .fixedSize()
      .disabled(
        !editable || locked || state.bindings.isEmpty
          || (slot.readGroup != nil && state.bindings[slot.id] == nil)
      )
      .accessibilityLabel(slot.name)
      .accessibilityValue(label)
      .help(
        locked
          ? l10n.tr(
            .init(
              "bindings.shiftToggleHelp",
              defaultValue: "This button switches to the Speed Shift layer."))
          : "\(slot.name) · \(label)")
    } label: {
      HStack(spacing: 6) {
        Text(slot.name)
        if locked {
          Text(l10n.tr(.init("bindings.shiftToggleBadge", defaultValue: "Layer Switch")))
            .font(.caption2)
            .foregroundStyle(.secondary)
            .padding(.horizontal, 5)
            .padding(.vertical, 1)
            .background(.quaternary, in: Capsule())
        }
      }
    }
  }

  @ViewBuilder
  private func actionButtons(
    _ actions: [MouseBindingAction],
    slot: MouseButtonSlot,
    currentCode: UInt16?
  ) -> some View {
    ForEach(actions.filter { !shift || $0.code != 0xFD }) { item in
      Button {
        if currentCode != item.code {
          apply(.binding(slot: slot.id, action: item.code, shift: shift))
        }
      } label: {
        if currentCode == item.code {
          Label(item.name, systemImage: "checkmark")
        } else {
          Text(item.name)
        }
      }
    }
  }

  private struct KeyboardSubgroup: Identifiable {
    let name: String
    let actions: [MouseBindingAction]
    var id: String { name }
  }

  private static func categorizeKeyboard(
    _ actions: [MouseBindingAction], using l10n: AppL10n
  ) -> [KeyboardSubgroup] {
    var letters: [MouseBindingAction] = []
    var digits: [MouseBindingAction] = []
    var functions: [MouseBindingAction] = []
    var symbols: [MouseBindingAction] = []
    var navigation: [MouseBindingAction] = []
    var numpad: [MouseBindingAction] = []
    var modifiers: [MouseBindingAction] = []
    var other: [MouseBindingAction] = []

    for action in actions {
      switch action.code {
      case 0x04...0x1D: letters.append(action)
      case 0x1E...0x27: digits.append(action)
      case 0x3A...0x45, 0x68...0x73: functions.append(action)
      case 0x28...0x38: symbols.append(action)
      case 0x46...0x52: navigation.append(action)
      case 0x59...0x63: numpad.append(action)
      case 0xE0...0xE7: modifiers.append(action)
      default: other.append(action)
      }
    }

    let pairs: [(String, [MouseBindingAction])] = [
      (l10n.tr(.init("bindings.keyboard.letters", defaultValue: "Letters A–Z")), letters),
      (l10n.tr(.init("bindings.keyboard.digits", defaultValue: "Digits 0–9")), digits),
      (
        l10n.tr(.init("bindings.keyboard.functions", defaultValue: "Function Keys F1–F24")),
        functions
      ),
      (l10n.tr(.init("bindings.keyboard.symbols", defaultValue: "Common & Symbols")), symbols),
      (
        l10n.tr(.init("bindings.keyboard.navigation", defaultValue: "Arrows & Navigation")),
        navigation
      ),
      (l10n.tr(.init("bindings.keyboard.numpad", defaultValue: "Numpad")), numpad),
      (l10n.tr(.init("bindings.keyboard.modifiers", defaultValue: "Modifiers")), modifiers),
      (l10n.tr(.init("bindings.keyboard.other", defaultValue: "Other")), other),
    ]
    return pairs.compactMap { name, list in
      list.isEmpty ? nil : KeyboardSubgroup(name: name, actions: list)
    }
  }
}

/// Interactive generic top-view mouse outline. Callouts link bidirectionally with the binding list.
private struct ButtonDiagram: View {
  let slots: [MouseButtonSlot]
  let activeSlot: Int?
  let select: (Int) -> Void

  @Environment(\.l10n) private var l10n

  private enum Side { case leading, trailing }

  private struct CalloutItem: Identifiable {
    let slot: MouseButtonSlot
    let side: Side
    let targetXRatio: CGFloat
    let targetYRatio: CGFloat
    let labelYRatio: CGFloat
    var id: Int { slot.id }
  }

  private var callouts: [CalloutItem] {
    func slot(code: UInt16) -> MouseButtonSlot? {
      slots.first { $0.sourceCode == code }
    }
    var items: [CalloutItem] = []
    if let left = slot(code: 0x01F0) {
      items.append(
        .init(
          slot: left, side: .leading, targetXRatio: -0.24, targetYRatio: 0.18, labelYRatio: 0.18))
    }
    if let front = slot(code: 0x01E5) {
      items.append(
        .init(
          slot: front, side: .leading, targetXRatio: -0.47, targetYRatio: 0.39, labelYRatio: 0.46))
    }
    if let back = slot(code: 0x01E4) {
      items.append(
        .init(
          slot: back, side: .leading, targetXRatio: -0.47, targetYRatio: 0.55, labelYRatio: 0.72))
    }
    if let right = slot(code: 0x01F1) {
      items.append(
        .init(
          slot: right, side: .trailing, targetXRatio: 0.24, targetYRatio: 0.18, labelYRatio: 0.18))
    }
    if let middle = slot(code: 0x01F2) {
      items.append(
        .init(
          slot: middle, side: .trailing, targetXRatio: 0.04, targetYRatio: 0.24, labelYRatio: 0.46))
    }
    return items
  }

  var body: some View {
    GeometryReader { geometry in
      let padY: CGFloat = 10
      let h = max(100, geometry.size.height - padY * 2)
      let w = h * 705 / 1376
      let centerX = geometry.size.width / 2
      let centerY = geometry.size.height / 2

      ZStack(alignment: .topLeading) {
        Image(.mouseLayout)
          .renderingMode(.template)
          .resizable()
          .aspectRatio(contentMode: .fit)
          .foregroundStyle(.primary.opacity(0.82))
          .frame(width: w, height: h)
          .position(x: centerX, y: centerY)
          .accessibilityLabel(
            l10n.tr(
              .init(
                "bindings.diagram.accessibility",
                defaultValue: "Top-view mouse button layout diagram")))

        ForEach(callouts) { item in
          calloutView(item, centerX: centerX, topY: padY, width: w, height: h)
        }
      }
    }
    .frame(height: 184)
    .padding(.vertical, 4)
  }

  private func calloutView(
    _ item: CalloutItem,
    centerX: CGFloat,
    topY: CGFloat,
    width w: CGFloat,
    height h: CGFloat
  ) -> some View {
    let isHighlighted = activeSlot == item.slot.id
    let target = CGPoint(x: centerX + item.targetXRatio * w, y: topY + item.targetYRatio * h)
    let labelY = topY + item.labelYRatio * h
    let sign: CGFloat = item.side == .leading ? -1 : 1
    let elbowX = centerX + sign * (0.68 * w)
    let lineEndX = centerX + sign * (0.94 * w)
    let labelWidth: CGFloat = 112
    let labelCenterX = lineEndX + sign * (labelWidth / 2 + 6)
    let slotName = item.slot.name

    return ZStack(alignment: .topLeading) {
      Path { path in
        path.move(to: CGPoint(x: lineEndX, y: labelY))
        path.addLine(to: CGPoint(x: elbowX, y: labelY))
        path.addLine(to: target)
      }
      .stroke(
        isHighlighted ? Color.accentColor : Color.secondary.opacity(0.45),
        style: StrokeStyle(
          lineWidth: isHighlighted ? 1.4 : 0.85, lineCap: .round, lineJoin: .round)
      )

      Circle()
        .fill(isHighlighted ? Color.accentColor : Color.accentColor.opacity(0.85))
        .frame(width: isHighlighted ? 7 : 5, height: isHighlighted ? 7 : 5)
        .position(target)

      Button {
        select(item.slot.id)
      } label: {
        Text(slotName)
          .font(.callout.weight(isHighlighted ? .semibold : .regular))
          .foregroundStyle(isHighlighted ? Color.accentColor : .secondary)
          .lineLimit(1)
          .minimumScaleFactor(0.85)
          .frame(width: labelWidth, alignment: item.side == .leading ? .trailing : .leading)
          .contentShape(Rectangle())
      }
      .buttonStyle(.plain)
      .position(x: labelCenterX, y: labelY)
      .help(l10n.tr(.init("bindings.diagram.locateHelp", defaultValue: "Locate “\(slotName)”")))
    }
    .animation(.easeOut(duration: 0.14), value: isHighlighted)
  }
}
