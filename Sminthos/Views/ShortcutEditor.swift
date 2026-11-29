import AppKit
import Carbon
import SwiftUI

struct ShortcutEditorRequest: Identifiable {
  let id = UUID()
  let target: ShortcutTarget
  var action: ShortcutAction?
  var notice: String?
  var recordsNextKey = false
  var allowsRecording = true
}

enum ShortcutMenuChoice {
  case preset(ShortcutPreset)
  case record, reapply
}

enum ShortcutRecording: Equatable {
  case ignored, cancelled, invalid
  case recorded(ShortcutChord)

  static func capture(_ event: NSEvent) -> Self {
    if event.isARepeat { return .ignored }
    let hasModifier = ShortcutChord.Modifiers.keys.contains { event.modifierFlags.contains($0.1) }
    if event.keyCode == kVK_Escape && !hasModifier { return .cancelled }
    return ShortcutChord.capture(event).map(Self.recorded) ?? .invalid
  }
}

struct ShortcutEditor: View {
  let controller: MouseController
  let request: ShortcutEditorRequest
  @Environment(\.dismiss) private var dismiss
  @Environment(\.l10n) private var l10n
  @Environment(\.openSettings) private var openSettings
  @State private var action: ShortcutAction?
  @State private var isRecording: Bool
  @State private var isSaving = false
  @State private var error: String?
  @State private var targetChanged = false

  init(controller: MouseController, request: ShortcutEditorRequest) {
    self.controller = controller
    self.request = request
    _action = State(initialValue: request.action)
    _isRecording = State(
      initialValue: request.allowsRecording && (request.recordsNextKey || request.action == nil))
    _error = State(initialValue: request.notice)
  }

  private var isCurrent: Bool {
    controller.isDevelopmentPreview
      || (!targetChanged && controller.isCurrentShortcutTarget(request.target))
  }

  var body: some View {
    VStack(alignment: .leading, spacing: 16) {
      VStack(alignment: .leading, spacing: 4) {
        Text(l10n.tr(.init("shortcuts.editor.title", defaultValue: "Keyboard Shortcut")))
          .font(.headline)
        let layer =
          request.target.shift
          ? "Speed Shift"
          : l10n.tr(.init("bindings.layer.standard", defaultValue: "Standard"))
        Text(
          l10n.tr(
            .init("shortcuts.editor.target", defaultValue: "\(request.target.slot.name) · \(layer)")
          )
        )
        .foregroundStyle(.secondary)
      }

      VStack(alignment: .leading, spacing: 10) {
        HStack {
          Text(
            action?.label(using: l10n)
              ?? l10n.tr(
                .init(
                  "shortcuts.editor.press", defaultValue: "Press a shortcut"))
          )
          .font(.system(.title3, design: .monospaced, weight: .medium))
          .foregroundStyle(action == nil ? .secondary : .primary)
          .accessibilityIdentifier("shortcut-preview")
          Spacer()
          if request.allowsRecording && !isRecording {
            Button(l10n.tr(.init("shortcuts.editor.rerecord", defaultValue: "Record Again"))) {
              error = nil
              isRecording = true
            }
            .disabled(isSaving || !isCurrent)
          }
        }
        .padding(12)
        .frame(minHeight: 52)
        .background(.quaternary.opacity(0.45), in: RoundedRectangle(cornerRadius: 8))

        if isRecording, action != nil {
          Text(l10n.tr(.init("shortcuts.editor.press", defaultValue: "Press a shortcut")))
            .font(.callout)
            .foregroundStyle(.secondary)
        }
        Text(
          l10n.tr(
            .init(
              "shortcuts.triggerNote",
              defaultValue:
                "Sminthos uses F13–F20 as triggers. Pressing an assigned key on a keyboard also runs its shortcut."
            ))
        )
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
        Text(
          l10n.tr(
            .init(
              "shortcuts.background.note",
              defaultValue:
                "With shortcuts configured, Sminthos keeps running in the menu bar when you close its windows. Quitting Sminthos stops the shortcuts."
            ))
        )
        .font(.callout)
        .foregroundStyle(.secondary)
        .fixedSize(horizontal: false, vertical: true)
      }

      if !isCurrent {
        message(ShortcutIssue.stale.text(using: l10n))
      } else if let error {
        message(error)
      }
      if !controller.isDevelopmentPreview && isCurrent && !controller.shortcuts.hasPermission {
        VStack(alignment: .leading, spacing: 6) {
          Text(ShortcutIssue.permission.text(using: l10n)).fixedSize(
            horizontal: false, vertical: true)
          Button(
            l10n.tr(.init("shortcuts.settings.openApp", defaultValue: "Open Sminthos Settings"))
          ) {
            controller.settingsTab = .shortcuts
            openSettings()
          }
          .accessibilityIdentifier("shortcut-settings-link")
        }
        .font(.callout)
      }

      HStack {
        Spacer()
        Button(l10n.tr(.init("action.cancel", defaultValue: "Cancel"))) { dismiss() }
          .keyboardShortcut(.cancelAction)
          .disabled(isSaving)
        Button(l10n.tr(.init("shortcuts.save", defaultValue: "Save"))) { save() }
          .keyboardShortcut(.defaultAction)
          .disabled(
            isSaving || isRecording || !isCurrent || action == nil || controller.isBusy
              || controller.isDevelopmentPreview || !controller.shortcuts.hasPermission)
      }
    }
    .padding(22)
    .frame(width: 460)
    .background {
      ShortcutKeyMonitor(enabled: isRecording && isCurrent && !isSaving, capture: record)
        .frame(width: 0, height: 0)
        .accessibilityHidden(true)
    }
    .interactiveDismissDisabled(isSaving)
    .onChange(of: controller.profileTarget) { _, target in
      if target != request.target.profile && !controller.isDevelopmentPreview && !isSaving {
        targetChanged = true
      }
    }
  }

  private func message(_ text: String) -> some View {
    Label(text, systemImage: "exclamationmark.circle")
      .font(.callout)
      .foregroundStyle(.secondary)
      .fixedSize(horizontal: false, vertical: true)
  }

  private func record(_ event: NSEvent) {
    switch ShortcutRecording.capture(event) {
    case .ignored: break
    case .cancelled:
      if action == nil { dismiss() } else { isRecording = false }
    case .invalid:
      error = ShortcutIssue.invalid.text(using: l10n)
    case .recorded(let chord):
      action = .custom(chord)
      error = nil
      isRecording = false
    }
  }

  private func save() {
    guard let action else { return }
    isSaving = true
    error = nil
    Task {
      defer { isSaving = false }
      do {
        try await controller.saveShortcut(action, target: request.target)
        dismiss()
      } catch let issue as ShortcutIssue {
        error = issue == .permission ? nil : issue.text(using: l10n)
      } catch let failure {
        error = failure.localizedDescription
      }
    }
  }
}

private struct ShortcutKeyMonitor: NSViewRepresentable {
  let enabled: Bool
  let capture: (NSEvent) -> Void

  func makeNSView(context: Context) -> MonitorView { MonitorView() }

  func updateNSView(_ view: MonitorView, context: Context) {
    view.capture = enabled ? capture : nil
    view.updateMonitor()
  }

  static func dismantleNSView(_ view: MonitorView, coordinator: ()) {
    view.capture = nil
    view.updateMonitor()
  }

  final class MonitorView: NSView {
    var capture: ((NSEvent) -> Void)?
    private var monitor: Any?

    override func viewDidMoveToWindow() {
      super.viewDidMoveToWindow()
      updateMonitor()
    }

    func updateMonitor() {
      if capture == nil || window == nil {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
      } else if monitor == nil {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { [weak self] event in
          guard let self, let window, window.isKeyWindow, event.window == window,
            let capture
          else { return event }
          capture(event)
          return nil
        }
      }
    }
  }
}
