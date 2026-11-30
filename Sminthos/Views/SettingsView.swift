import AppKit
import MouseCore
import ServiceManagement
import SwiftUI

enum SettingsTab: Hashable {
  case general, shortcuts, about
}

/// Native macOS Settings window (⌘,) for preferences, shortcuts, and application information.
struct SettingsView: View {
  @Bindable var controller: MouseController
  let updater: AppUpdater
  @Environment(\.l10n) private var l10n

  var body: some View {
    TabView(selection: $controller.settingsTab) {
      GeneralSettingsTab(controller: controller)
        .tabItem {
          Label(
            l10n.tr(.init("settings.tab.general", defaultValue: "General")),
            systemImage: "gearshape")
        }
        .tag(SettingsTab.general)

      Form {
        ShortcutSettingsSection(controller: controller)
      }
      .formStyle(.grouped)
      .frame(height: 330)
      .tabItem {
        Label(
          l10n.tr(.init("settings.tab.shortcuts", defaultValue: "Shortcuts")),
          systemImage: "keyboard")
      }
      .tag(SettingsTab.shortcuts)

      AboutSettingsTab(updater: updater)
        .tabItem {
          Label(
            l10n.tr(.init("settings.tab.about", defaultValue: "About")),
            systemImage: "info.circle")
        }
        .tag(SettingsTab.about)
    }
    .frame(width: 480)
  }
}

// MARK: - General

private struct GeneralSettingsTab: View {
  @Bindable var controller: MouseController
  @Environment(\.l10n) private var l10n

  private var cacheSummary: String {
    let count = controller.cachedBindingProfileCount
    switch count {
    case 0:
      return l10n.tr(.init("settings.bindingCache.empty", defaultValue: "None"))
    case 1:
      return l10n.tr(.init("settings.bindingCache.countOne", defaultValue: "1 cached profile"))
    default:
      return l10n.tr(
        .init("settings.bindingCache.count", defaultValue: "\(count) cached profiles"))
    }
  }

  var body: some View {
    Form {
      Section {
        Picker(
          l10n.tr(.init("settings.appearance", defaultValue: "Appearance")),
          selection: $controller.appearance
        ) {
          ForEach(MouseController.AppearanceMode.allCases) { mode in
            Text(mode.title(using: l10n)).tag(mode)
          }
        }
        .pickerStyle(.segmented)

        Picker(
          l10n.tr(.init("settings.language", defaultValue: "Language")),
          selection: $controller.language
        ) {
          Text(l10n.tr(.init("language.system", defaultValue: "Follow System"))).tag(
            AppLanguage.system)
          Text("简体中文").tag(AppLanguage.zhHans)
          Text("English").tag(AppLanguage.english)
        }
      } header: {
        Text(
          l10n.tr(
            .init("settings.section.appearanceAndLanguage", defaultValue: "Appearance & Language")))
      } footer: {
        if controller.language != .system {
          Text(
            l10n.tr(
              .init(
                "settings.language.systemNote",
                defaultValue:
                  "System menus and file dialogs follow the app language configured in macOS System Settings."
              ))
          )
          .font(.caption)
          .foregroundStyle(.secondary)
        }
      }

      Section {
        LabeledContent(
          l10n.tr(.init("settings.bindingCache.title", defaultValue: "Local Binding Cache"))
        ) {
          HStack(spacing: 10) {
            Text(cacheSummary)
              .foregroundStyle(.secondary)
              .monospacedDigit()
            Button(
              l10n.tr(.init("settings.bindingCache.clear", defaultValue: "Clear Cache")),
              role: .destructive
            ) {
              controller.clearLocalBindingCache()
            }
            .controlSize(.small)
            .disabled(controller.isWriting || controller.cachedBindingProfileCount == 0)
          }
        }
      } header: {
        Text(l10n.tr(.init("settings.section.localData", defaultValue: "Local Data")))
      } footer: {
        Text(
          l10n.tr(
            .init(
              "settings.bindingCache.footer",
              defaultValue:
                "Stores local records for write-only joystick slots and Speed Shift bindings that mouse firmware cannot read back."
            )))
      }

    }
    .formStyle(.grouped)
    .frame(height: 322)
  }
}

private struct ShortcutSettingsSection: View {
  let controller: MouseController
  @Environment(\.l10n) private var l10n
  @State private var status: SMAppService.Status = .notRegistered
  @State private var error: String?
  @State private var showManualPermission = false

  var body: some View {
    Section {
      LabeledContent(
        l10n.tr(.init("shortcuts.settings.permission", defaultValue: "Send Keystrokes"))
      ) {
        if controller.shortcuts.hasPermission {
          Label(
            l10n.tr(.init("shortcuts.settings.authorized", defaultValue: "Authorized")),
            systemImage: "checkmark.circle.fill"
          )
          .foregroundStyle(.secondary)
        } else {
          Button(l10n.tr(.init("shortcuts.authorize", defaultValue: "Allow Sending Keystrokes"))) {
            controller.shortcuts.requestPermission()
            showManualPermission = !controller.shortcuts.hasPermission
          }
          .accessibilityIdentifier("shortcut-authorization-request")
          .disabled(controller.isDevelopmentPreview)
        }
      }

      if showManualPermission && !controller.shortcuts.hasPermission {
        VStack(alignment: .leading, spacing: 8) {
          Text(permissionInstructions)
            .fixedSize(horizontal: false, vertical: true)
          HStack {
            Button(
              l10n.tr(.init("shortcuts.settings.openSystem", defaultValue: "Open System Settings"))
            ) {
              if let pane = permissionSettingsURL, NSWorkspace.shared.open(pane) {
                return
              }
              if let settings = NSWorkspace.shared.urlForApplication(
                withBundleIdentifier: "com.apple.systempreferences")
              {
                NSWorkspace.shared.open(settings)
              }
            }
            Button(l10n.tr(.init("shortcuts.settings.check", defaultValue: "Check Again"))) {
              controller.shortcuts.refreshPermission()
            }
          }
        }
        .font(.callout)
      }

      Toggle(
        l10n.tr(.init("shortcuts.login.toggle", defaultValue: "Open at Login")),
        isOn: Binding(
          get: { status == .enabled || status == .requiresApproval },
          set: update)
      )
      .disabled(controller.isDevelopmentPreview)
      .help(
        l10n.tr(
          .init(
            "shortcuts.login.help", defaultValue: "Automatically open Sminthos on your next login.")
        ))
      if status == .requiresApproval {
        Button(l10n.tr(.init("shortcuts.login.approve", defaultValue: "Open Login Items Settings")))
        {
          SMAppService.openSystemSettingsLoginItems()
        }
      }
      if let error {
        Text(error).font(.callout).foregroundStyle(.secondary)
      }
    } header: {
      Text(l10n.tr(.init("shortcuts.login.section", defaultValue: "Background Shortcuts")))
    }
    .onAppear(perform: refresh)
    .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification))
    {
      _ in refresh()
    }
  }

  private var permissionSettingsURL: URL? {
    if #available(macOS 27.3, *) {
      return URL(string: "x-apple.systempreferences:com.apple.settings.PrivacySecurity.extension")
    }
    return URL(
      string: "x-apple.systempreferences:com.apple.preference.security?Privacy_Accessibility")
  }

  private var permissionInstructions: String {
    let pane: String
    if #available(macOS 27.3, *) {
      pane = l10n.tr(
        .init(
          "shortcuts.settings.protectionOverride", defaultValue: "System & App Protection Override")
      )
    } else if #available(macOS 27, *) {
      pane = l10n.tr(
        .init(
          "shortcuts.settings.deviceControl", defaultValue: "Device Control and Data Access"))
    } else {
      pane = l10n.tr(.init("shortcuts.settings.accessibility", defaultValue: "Accessibility"))
    }
    return l10n.tr(
      .init(
        "shortcuts.settings.manual",
        defaultValue:
          "If no prompt appeared, open System Settings → Privacy & Security → \(pane) and allow Sminthos. If it is missing from the list, add this copy of Sminthos."
      ))
  }

  private func refresh() {
    guard !controller.isDevelopmentPreview else { return }
    controller.shortcuts.refreshPermission()
    status = SMAppService.mainApp.status
  }

  private func update(_ enabled: Bool) {
    guard !controller.isDevelopmentPreview else { return }
    error = nil
    do {
      if enabled {
        try SMAppService.mainApp.register()
      } else {
        try SMAppService.mainApp.unregister()
      }
    } catch let failure {
      error = l10n.tr(
        .init(
          "shortcuts.login.failure",
          defaultValue: "Could not update the login item: \(failure.localizedDescription)"))
    }
    refresh()
  }
}

// MARK: - About

private struct AboutSettingsTab: View {
  let updater: AppUpdater
  @Environment(\.l10n) private var l10n

  private var version: String {
    Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "0.1.0"
  }

  var body: some View {
    Form {
      Section(l10n.tr(.init("settings.section.about", defaultValue: "About"))) {
        VStack(alignment: .leading, spacing: 10) {
          HStack(spacing: 12) {
            Image(nsImage: NSApp.applicationIconImage)
              .resizable()
              .frame(width: 40, height: 40)
            VStack(alignment: .leading, spacing: 2) {
              Text("Sminthos \(version)")
                .font(.headline)
              Text(
                l10n.tr(
                  .init(
                    "settings.about.subtitle",
                    defaultValue: "Read and configure onboard ASUS mouse settings on macOS"))
              )
              .font(.callout)
              .foregroundStyle(.secondary)
            }
          }

          Text(
            l10n.tr(
              .init(
                "settings.about.attribution",
                defaultValue:
                  "Mouse protocol and original layout adapted from G-Helper (seerge and contributors). Licensed under GPLv3."
              ))
          )
          .font(.caption)
          .foregroundStyle(.secondary)
          .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.vertical, 4)
      }
      AppUpdateSettingsSection(updater: updater)
    }
    .formStyle(.grouped)
    .frame(height: 360)
  }
}
