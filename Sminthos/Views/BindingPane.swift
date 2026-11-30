import MouseCore
import SwiftUI

struct BindingPane: View {
  let model: MouseModel
  let state: MouseState
  let controller: MouseController
  let editShortcut: (ShortcutTarget, ShortcutMenuChoice) -> Void

  @Environment(\.l10n) private var l10n
  @State private var shift = false
  @State private var selectedSlotID: Int?

  var body: some View {
    let groups = model.bindingGroups
    let bindings = model.buttonSlots.map { slot in
      ButtonBindingDetails(
        slot: slot, groups: groups, state: state, controller: controller, shift: shift, l10n: l10n)
    }
    let selected = bindings.first { $0.id == selectedSlotID } ?? bindings.first

    GeometryReader { geometry in
      let inspectorWidth = min(320, max(188, geometry.size.width * 0.37))
      HStack(spacing: 0) {
        VStack(alignment: .trailing, spacing: 8) {
          GroupBox(l10n.tr(.init("bindings.section.diagram", defaultValue: "Button Layout"))) {
            ButtonDiagram(bindings: bindings, selectedSlotID: selected?.id) { selectedSlotID = $0 }
              .frame(height: max(280, min(420, geometry.size.height - 104)))
          }

          Button(l10n.tr(.init("action.resetBindings", defaultValue: "Restore Default Bindings…")))
          {
            controller.requestResetBindings()
          }
          .controlSize(.small)
          .disabled(!controller.canResetBindings || shift)
        }
        .padding(.horizontal, 12)
        .padding(.top, 18)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .top)

        Divider()

        ScrollView {
          inspector(bindings: bindings, selected: selected, groups: groups)
            .padding(16)
            .frame(maxWidth: .infinity, alignment: .leading)
        }
        .frame(width: inspectorWidth)
      }
    }
  }

  private func inspector(
    bindings: [ButtonBindingDetails], selected: ButtonBindingDetails?, groups: [MouseBindingGroup]
  ) -> some View {
    let buttonTitle = l10n.tr(.init("bindings.inspector.button", defaultValue: "Button"))
    return VStack(alignment: .leading, spacing: 16) {
      if let selected {
        Text(selected.slot.name).font(.title2.weight(.semibold))
      }

      VStack(alignment: .leading, spacing: 6) {
        Text(buttonTitle).font(.callout).foregroundStyle(.secondary)
        Picker(buttonTitle, selection: Binding(get: { selected?.id }, set: { selectedSlotID = $0 }))
        {
          ForEach(bindings) { binding in
            Text(binding.slot.name).tag(Optional(binding.id))
          }
        }
        .labelsHidden()
      }

      if model.hasSpeedShift {
        let layerTitle = l10n.tr(.init("bindings.layer", defaultValue: "Button Layer"))
        VStack(alignment: .leading, spacing: 6) {
          Text(layerTitle).font(.callout).foregroundStyle(.secondary)
          Picker(layerTitle, selection: $shift) {
            Text(l10n.tr(.init("bindings.layer.standard", defaultValue: "Standard"))).tag(false)
            Text("Speed Shift").tag(true)
          }
          .pickerStyle(.segmented)
          .labelsHidden()
        }
      }

      if let selected {
        GroupBox(l10n.tr(.init("bindings.inspector.action", defaultValue: "Current Action"))) {
          BindingActionControl(
            binding: selected, groups: groups, state: state, controller: controller,
            shift: shift, editShortcut: editShortcut
          )
          .id("\(selected.id)-\(shift)")
        }
      }

      let footer = bindingFooter
      let hasShortcuts = controller.shortcuts.hasBindings
      if footer != nil || hasShortcuts || shift {
        Divider()
        VStack(alignment: .leading, spacing: 8) {
          if let footer {
            Text(footer)
          }
          if hasShortcuts {
            Text(
              l10n.tr(
                .init(
                  "shortcuts.background.note",
                  defaultValue:
                    "With shortcuts configured, Sminthos keeps running in the menu bar when you close its windows. Quitting Sminthos stops the shortcuts."
                )))
          }
          if shift {
            Text(
              l10n.tr(
                .init(
                  "bindings.footer.resetStandardOnly",
                  defaultValue:
                    "Default bindings can only be restored on the Standard button layer.")))
          }
        }
        .font(.callout)
        .foregroundStyle(.secondary)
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
}

private struct ButtonBindingDetails: Identifiable {
  let slot: MouseButtonSlot
  let locked: Bool
  let code: UInt16?
  let ordinaryLabel: String
  let record: ShortcutRecord?
  let label: String
  var id: Int { slot.id }

  @MainActor
  init(
    slot: MouseButtonSlot, groups: [MouseBindingGroup], state: MouseState,
    controller: MouseController, shift: Bool, l10n: AppL10n
  ) {
    self.slot = slot
    locked = shift && state.bindings[slot.id] == 0xFD
    code = (shift && !locked ? state.shiftBindings : state.bindings)[slot.id]
    record = locked ? nil : controller.shortcutRecord(for: slot.id, shift: shift)
    if let code {
      let action = groups.lazy.compactMap { group in
        group.actions.first { $0.code == code }
      }.first
      let hex = String(format: "0x%04X", code)
      ordinaryLabel =
        action?.name
        ?? l10n.tr(.init("bindings.unknownCode", defaultValue: "Unknown (\(hex))"))
    } else if shift || slot.readGroup == nil {
      ordinaryLabel = l10n.tr(.init("bindings.noLocalRecord", defaultValue: "No Local Record"))
    } else {
      ordinaryLabel = l10n.tr(.init("control.notRead", defaultValue: "Not Read"))
    }
    let confirmed = record?.confirmed
    let current = confirmed?.code == code ? confirmed : nil
    label = (record?.pending ?? current)?.action.label(using: l10n) ?? ordinaryLabel
  }
}

private struct BindingActionControl: View {
  private struct PickerRequest: Identifiable {
    let target: ShortcutTarget
    let record: ShortcutRecord?
    var id: Int { target.slot.id }
  }

  let binding: ButtonBindingDetails
  let groups: [MouseBindingGroup]
  let state: MouseState
  let controller: MouseController
  let shift: Bool
  let editShortcut: (ShortcutTarget, ShortcutMenuChoice) -> Void

  @Environment(\.l10n) private var l10n
  @State private var pickerRequest: PickerRequest?

  private var slot: MouseButtonSlot { binding.slot }
  private var record: ShortcutRecord? { binding.record }

  var body: some View {
    let issue = record.flatMap { controller.shortcuts.issue(at: $0.address) }
    VStack(alignment: .leading, spacing: 6) {
      Button(action: openPicker) {
        HStack(spacing: 6) {
          Text(binding.label).multilineTextAlignment(.leading)
          Spacer(minLength: 0)
          Image(systemName: "chevron.up.chevron.down")
            .imageScale(.small)
            .accessibilityHidden(true)
        }
        .frame(maxWidth: .infinity, alignment: .leading)
      }
      .buttonStyle(.bordered)
      .disabled(
        (!controller.canEdit && !controller.isDevelopmentPreview) || controller.isBusy
          || binding.locked || state.bindings.isEmpty
          || (slot.readGroup != nil && state.bindings[slot.id] == nil)
      )
      .accessibilityLabel(
        l10n.tr(.init("bindings.inspector.action", defaultValue: "Current Action"))
      )
      .accessibilityValue(binding.label)
      .popover(item: $pickerRequest, arrowEdge: .trailing) { request in
        let confirmed = request.record?.confirmed
        let currentShortcut = confirmed?.code == request.target.expectedCode ? confirmed : nil
        BindingActionPicker(
          title: slot.name,
          currentAction: currentShortcut?.action.label(using: l10n) ?? binding.ordinaryLabel,
          groups: pickerGroups(for: request, currentShortcut: currentShortcut),
          choose: { choose($0, for: request) }
        )
      }
      if binding.locked {
        Text(
          l10n.tr(
            .init(
              "bindings.shiftToggleHelp",
              defaultValue: "This button switches to the Speed Shift layer."))
        )
        .font(.caption)
        .foregroundStyle(.secondary)
      }
      if let issue {
        Text(
          record?.pending != nil
            ? l10n.tr(
              .init(
                "bindings.pending.recovery",
                defaultValue:
                  "Awaiting confirmation. Reapply the shortcut or choose a regular action."))
            : issue.text(using: l10n)
        )
        .font(.caption)
        .foregroundStyle(.secondary)
      }
    }
  }

  private func openPicker() {
    let target: ShortcutTarget
    if controller.isDevelopmentPreview {
      target = ShortcutTarget(
        profile: MouseProfileTarget(deviceID: "preview", profile: state.profile ?? 0),
        slot: slot, shift: shift, expectedCode: binding.code)
    } else if let current = controller.shortcutTarget(for: slot, shift: shift) {
      target = current
    } else {
      return
    }
    pickerRequest = PickerRequest(target: target, record: record)
  }

  private func pickerGroups(
    for request: PickerRequest, currentShortcut: ShortcutBinding?
  ) -> [BindingActionPicker.Group] {
    let preview = controller.isDevelopmentPreview
    let awaitingConfirmation = request.record?.pending != nil
    var shortcuts: [BindingActionPicker.Option] = []
    if !awaitingConfirmation {
      shortcuts = ShortcutPreset.allCases.map { preset in
        .init(
          id: .shortcutPreset(preset), title: ShortcutAction.preset(preset).label(using: l10n),
          isCurrent: currentShortcut?.action == .preset(preset), isAvailable: !preview)
      }
      shortcuts.append(
        .init(
          id: .recordShortcut,
          title: l10n.tr(.init("shortcuts.record", defaultValue: "Record Shortcut…")),
          isCurrent: false, isAvailable: true))
    }
    if let record = request.record, controller.shortcuts.issue(at: record.address) == .pending {
      shortcuts.append(
        .init(
          id: .reapplyShortcut,
          title: l10n.tr(.init("shortcuts.reapply", defaultValue: "Reapply Shortcut")),
          isCurrent: false, isAvailable: !preview))
    }
    let firmware = groups.map { group in
      BindingActionPicker.Group(
        id: group.id, title: group.name,
        options: group.actions.filter { !request.target.shift || $0.code != 0xFD }.map { action in
          .init(
            id: .ordinary(action.code), title: action.name,
            isCurrent: currentShortcut == nil && request.target.expectedCode == action.code,
            isAvailable: !preview && !controller.shortcuts.reserves(action.code))
        })
    }
    return [
      .init(
        id: "shortcuts", title: l10n.tr(.init("shortcuts.menu", defaultValue: "Keyboard Shortcut")),
        options: shortcuts)
    ] + firmware
  }

  private func choose(_ choice: BindingPickerChoice, for request: PickerRequest) {
    guard pickerRequest != nil else { return }
    pickerRequest = nil
    let target = request.target
    if controller.isDevelopmentPreview {
      if choice == .recordShortcut { editShortcut(target, .record) }
      return
    }
    guard !controller.isBusy, shift == target.shift, controller.isCurrentShortcutTarget(target),
      record == request.record
    else {
      controller.showAlertError(ShortcutIssue.stale.text(using: l10n))
      return
    }
    switch choice {
    case .shortcutPreset(let preset): editShortcut(target, .preset(preset))
    case .recordShortcut: editShortcut(target, .record)
    case .reapplyShortcut: editShortcut(target, .reapply)
    case .ordinary(let action):
      if let record = request.record {
        Task {
          do {
            try await controller.replaceShortcut(record, with: action, target: target)
          } catch let issue as ShortcutIssue {
            controller.showAlertError(issue.text(using: l10n))
          } catch {
            controller.showAlertError(error.localizedDescription)
          }
        }
      } else if target.expectedCode != action {
        controller.apply(.guardedBinding(slot: target.slot.id, action: action, shift: target.shift))
      }
    }
  }
}

private struct ButtonDiagram: View {
  private struct Marker: Identifiable {
    let binding: ButtonBindingDetails
    let x: CGFloat
    let y: CGFloat
    let onLeft: Bool
    let labelY: CGFloat
    var id: Int { binding.id }
  }

  let bindings: [ButtonBindingDetails]
  let selectedSlotID: Int?
  let select: (Int) -> Void

  @Environment(\.l10n) private var l10n

  private var markers: [Marker] {
    let locations: [(UInt16, CGFloat, CGFloat, Bool, CGFloat)] = [
      (0x01F0, 0.26, 0.18, true, 0.27),
      (0x01F1, 0.74, 0.18, false, 0.34),
      (0x01F2, 0.54, 0.24, false, 0.56),
      (0x01E5, 0.03, 0.39, true, 0.50),
      (0x01E4, 0.03, 0.55, true, 0.71),
    ]
    return locations.compactMap { sourceCode, x, y, onLeft, labelY in
      bindings.first { $0.slot.sourceCode == sourceCode }.map {
        Marker(binding: $0, x: x, y: y, onLeft: onLeft, labelY: labelY)
      }
    }
  }

  var body: some View {
    GeometryReader { geometry in
      let width = geometry.size.width
      let height = geometry.size.height
      let bothSides = width >= 300
      let gap: CGFloat = 14
      let cardWidth = bothSides ? min(132, width * 0.29) : min(124, width * 0.48)
      let imageArea = max(0, width - (bothSides ? 2 : 1) * (cardWidth + gap))
      let aspect: CGFloat = 705.0 / 1376.0
      let imageWidth = min(imageArea, (height - 24) * aspect)
      let imageHeight = imageWidth / aspect
      let imageX = bothSides ? width / 2 : imageArea / 2
      let imageY = height / 2
      let markers = markers

      ZStack(alignment: .topLeading) {
        Image(.mouseLayout)
          .renderingMode(.template)
          .resizable()
          .aspectRatio(contentMode: .fit)
          .foregroundStyle(.primary.opacity(0.82))
          .frame(width: imageWidth, height: imageHeight)
          .position(x: imageX, y: imageY)
          .accessibilityLabel(
            l10n.tr(
              .init(
                "bindings.diagram.accessibility",
                defaultValue: "Top-view mouse button layout diagram")))

        ForEach(Array(markers.enumerated()), id: \.element.id) { index, marker in
          let isSelected = marker.id == selectedSlotID
          let onLeft = bothSides && marker.onLeft
          let cardX = onLeft ? cardWidth / 2 : width - cardWidth / 2
          let cardY =
            bothSides
            ? height * marker.labelY
            : imageY + (CGFloat(index) - CGFloat(markers.count - 1) / 2) * 51
          let dot = CGPoint(
            x: imageX + (marker.x - 0.5) * imageWidth,
            y: imageY + (marker.y - 0.5) * imageHeight)
          let edge = CGPoint(x: onLeft ? cardWidth : width - cardWidth, y: cardY)
          let bend = CGPoint(x: edge.x + (onLeft ? 8 : -8), y: bothSides ? dot.y : edge.y)

          Path { path in
            path.move(to: dot)
            path.addLine(to: bend)
            path.addLine(to: edge)
          }
          .stroke(
            isSelected ? Color.accentColor : Color.secondary.opacity(0.5),
            style: StrokeStyle(lineWidth: isSelected ? 1.5 : 1, lineJoin: .round)
          )
          .allowsHitTesting(false)

          Button {
            select(marker.id)
          } label: {
            Circle()
              .fill(isSelected ? Color.accentColor : .secondary)
              .frame(width: isSelected ? 9 : 7, height: isSelected ? 9 : 7)
              .frame(width: 20, height: 20)
              .contentShape(Rectangle())
          }
          .buttonStyle(.plain)
          .accessibilityLabel(marker.binding.slot.name)
          .accessibilityHidden(true)
          .position(dot)

          callout(marker.binding, width: cardWidth, isSelected: isSelected)
            .position(x: cardX, y: cardY)
        }
      }
    }
  }

  private func callout(
    _ binding: ButtonBindingDetails, width: CGFloat, isSelected: Bool
  ) -> some View {
    let name = binding.slot.name
    let shape = RoundedRectangle(cornerRadius: 7)
    return Button {
      select(binding.id)
    } label: {
      VStack(alignment: .leading, spacing: 2) {
        Text(name).font(.caption).foregroundStyle(isSelected ? .primary : .secondary)
        Text(binding.label).font(.callout)
      }
      .lineLimit(1)
      .padding(.horizontal, 7)
      .frame(width: width, height: 42, alignment: .leading)
      .background(isSelected ? Color.accentColor.opacity(0.14) : .clear, in: shape)
      .background(.background, in: shape)
      .overlay {
        if isSelected {
          shape.strokeBorder(Color.accentColor, lineWidth: 1.5)
        } else {
          shape.strokeBorder(.quaternary)
        }
      }
      .contentShape(Rectangle())
    }
    .buttonStyle(.plain)
    .accessibilityLabel(name)
    .accessibilityValue(binding.label)
    .accessibilityAddTraits(isSelected ? .isSelected : [])
    .help(l10n.tr(.init("bindings.diagram.selectHelp", defaultValue: "Select “\(name)”")))
  }
}
