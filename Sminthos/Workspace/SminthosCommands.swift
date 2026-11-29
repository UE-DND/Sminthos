import SwiftUI

struct SminthosCommands: Commands {
  let l10n: AppL10n
  @FocusedValue(MouseController.self) private var controller
  @Environment(\.openURL) private var openURL

  var body: some Commands {
    CommandGroup(replacing: .importExport) {
      Button(l10n.tr(.init("action.importProfile", defaultValue: "Import Profile…"))) {
        controller?.requestImport()
      }
      .keyboardShortcut("i", modifiers: .command)
      .disabled(controller?.canManageProfileFiles != true)
      Button(l10n.tr(.init("action.exportProfile", defaultValue: "Export Profile…"))) {
        controller?.requestExport()
      }
      .keyboardShortcut("e", modifiers: [.command, .shift])
      .disabled(controller?.canManageProfileFiles != true)
    }

    CommandMenu(l10n.tr(.init("menu.device", defaultValue: "Device"))) {
      Button(l10n.tr(.init("action.readSettings", defaultValue: "Read Mouse Settings"))) {
        controller?.refresh()
      }
      .keyboardShortcut("r", modifiers: .command)
      .disabled(controller?.canReadDevice != true)

      Button(l10n.tr(.init("action.scanDevices", defaultValue: "Scan Devices"))) {
        controller?.scan()
      }
      .keyboardShortcut("r", modifiers: [.command, .shift])
      .disabled(controller?.canScanDevices != true)

      Divider()

      if let controller, !controller.devices.isEmpty {
        ForEach(controller.devices) { device in
          Button {
            controller.select(device.id)
          } label: {
            if device.id == controller.selectedID {
              Label(device.name, systemImage: "checkmark")
            } else {
              Text(device.name)
            }
          }
          .disabled(controller.isBusy)
        }
        Divider()
      }

      if let controller, let model = controller.model, model.hasProfiles, model.profileCount > 1 {
        Divider()
        Menu(l10n.tr(.init("menu.onboardProfile", defaultValue: "Onboard Profile"))) {
          ForEach(0..<model.profileCount, id: \.self) { index in
            profileCommandButton(index: index, controller: controller)
          }
        }
        .disabled(!controller.canEdit || controller.isBusy || controller.state?.profile == nil)
      }

      if let controller, let model = controller.model, model.hasButtonBindings {
        Divider()
        Button(l10n.tr(.init("action.resetBindings", defaultValue: "Restore Default Bindings…"))) {
          controller.requestResetBindings()
        }
        .disabled(!controller.canResetBindings)
      }
    }

    CommandGroup(replacing: .help) {
      Button(l10n.tr(.init("help.documentation", defaultValue: "Sminthos Documentation"))) {
        if let url = URL(string: "https://github.com/UE-DND/Sminthos#readme") { openURL(url) }
      }
      Button(l10n.tr(.init("help.reportIssue", defaultValue: "Report an Issue…"))) {
        if let url = URL(string: "https://github.com/UE-DND/Sminthos/issues") { openURL(url) }
      }

      Divider()
      Button(l10n.tr(.init("action.copyDiagnostics", defaultValue: "Copy Diagnostics"))) {
        controller?.copyDiagnostics()
      }
      .disabled(controller == nil)
    }
  }

  @ViewBuilder
  private func profileCommandButton(index: Int, controller: MouseController) -> some View {
    let number = index + 1
    let labelText = l10n.tr(.init("profile.number", defaultValue: "Profile \(number)"))
    let button = Button {
      if controller.state?.profile != index { controller.apply(.profile(index)) }
    } label: {
      if controller.state?.profile == index {
        Label(labelText, systemImage: "checkmark")
      } else {
        Text(labelText)
      }
    }
    if index < 9, let scalar = String(index + 1).first {
      button.keyboardShortcut(KeyEquivalent(scalar), modifiers: .command)
    } else {
      button
    }
  }
}
