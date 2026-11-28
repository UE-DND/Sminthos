import AppKit
import SwiftUI

@MainActor
private final class AppDelegate: NSObject, NSApplicationDelegate {
  weak var controller: MouseController?

  func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
    controller?.prepareToQuit { sender.reply(toApplicationShouldTerminate: true) } ?? .terminateNow
  }

  func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool {
    true
  }
}

@main
struct SminthosApp: App {
  @NSApplicationDelegateAdaptor(AppDelegate.self) private var delegate
  @Environment(\.scenePhase) private var phase
  @State private var controller = MouseController()

  var body: some Scene {
    let l10n = controller.l10n

    Window("Sminthos", id: "mouse-settings") {
      MouseSettingsView(controller: controller)
        .environment(\.l10n, l10n)
        .environment(\.locale, controller.locale)
        .focusedSceneValue(controller)
        .onChange(of: phase, initial: true) { _, phase in
          controller.setActive(phase == .active)
        }
        .task {
          delegate.controller = controller
          await controller.monitor()
        }
    }
    .windowToolbarStyle(.unified)
    .windowResizability(.contentMinSize)
    .defaultSize(width: 820, height: 640)
    .commands {
      SidebarCommands()
      SminthosCommands(l10n: l10n)
    }

    Settings {
      SettingsView(controller: controller)
        .environment(\.l10n, l10n)
        .environment(\.locale, controller.locale)
    }
  }
}
