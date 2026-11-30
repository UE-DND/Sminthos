import AppKit
import Sparkle
import SwiftUI

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
  let controller = MouseController()
  let appUpdater = AppUpdater()
  private var sparkleUpdater: SPUUpdater?
  private var monitoring: Task<Void, Never>?

  func applicationDidFinishLaunching(_ notification: Notification) {
    #if !DEBUG
      sparkleUpdater = appUpdater.start()
    #endif
    monitoring = Task { await controller.monitor() }
  }

  func applicationDidBecomeActive(_ notification: Notification) {
    controller.setActive(true)
  }

  func applicationDidResignActive(_ notification: Notification) {
    controller.setActive(false)
  }

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    controller.prepareToQuit { sender.reply(toApplicationShouldTerminate: true) }
  }

  func applicationWillTerminate(_ notification: Notification) {
    controller.shortcuts.stop()
    monitoring?.cancel()
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    !controller.shortcuts.hasBindings
  }
}

@main
struct SminthosApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate

  var body: some Scene {
    let controller = delegate.controller
    let l10n = controller.l10n

    Window("Sminthos", id: "mouse-settings") {
      MouseSettingsView(controller: controller)
        .environment(\.l10n, l10n)
        .environment(\.locale, controller.locale)
        .focusedSceneValue(controller)
    }
    .windowToolbarStyle(.unified)
    .windowResizability(.contentMinSize)
    .defaultSize(width: 820, height: 640)
    .commands {
      SidebarCommands()
      SminthosCommands(l10n: l10n)
    }

    Settings {
      SettingsView(controller: controller, updater: delegate.appUpdater)
        .environment(\.l10n, l10n)
        .environment(\.locale, controller.locale)
    }

    MenuBarExtra(
      "Sminthos", systemImage: "computermouse",
      isInserted: .constant(controller.shortcuts.hasBindings)
    ) {
      ShortcutMenuBar(controller: controller)
        .environment(\.l10n, l10n)
        .environment(\.locale, controller.locale)
    }
  }
}

private struct ShortcutMenuBar: View {
  let controller: MouseController
  @Environment(\.openWindow) private var openWindow
  @Environment(\.openSettings) private var openSettings
  @Environment(\.l10n) private var l10n

  var body: some View {
    if !controller.shortcuts.hasPermission {
      Button(
        l10n.tr(
          .init("shortcuts.menu.permission", defaultValue: "Open Shortcut Authorization Settings…"))
      ) {
        controller.settingsTab = .shortcuts
        NSApp.activate()
        openSettings()
      }
    } else if !controller.shortcuts.hasActiveBindings {
      Text(l10n.tr(.init("shortcuts.menu.inactive", defaultValue: "Shortcuts inactive")))
    }
    Button(l10n.tr(.init("shortcuts.menu.open", defaultValue: "Open Sminthos"))) {
      openWindow(id: "mouse-settings")
      NSApp.activate()
    }
    SettingsLink {
      Text(l10n.tr(.init("shortcuts.menu.settings", defaultValue: "Settings…")))
    }
    Divider()
    Button(l10n.tr(.init("shortcuts.menu.quit", defaultValue: "Quit Sminthos"))) {
      NSApp.terminate(nil)
    }
  }
}
