import AppKit
import MouseCore
import SwiftUI

/// Native macOS Settings window (⌘,) organizing appearance, language, local binding cache,
/// and application information.
struct SettingsView: View {
  @Bindable var controller: MouseController
  @Environment(\.l10n) private var l10n

  var body: some View {
    TabView {
      GeneralSettingsTab(controller: controller)
        .tabItem {
          Label(
            l10n.tr(.init("settings.tab.general", defaultValue: "General")),
            systemImage: "gearshape")
        }

      AboutSettingsTab()
        .tabItem {
          Label(
            l10n.tr(.init("settings.tab.about", defaultValue: "About")),
            systemImage: "info.circle")
        }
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
    .frame(height: 310)
  }
}

// MARK: - About

private struct AboutSettingsTab: View {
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
    }
    .formStyle(.grouped)
    .frame(height: 220)
  }
}
