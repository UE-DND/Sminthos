import MouseCore
import Observation
import SwiftUI
import UniformTypeIdentifiers

enum SettingsSection: String, Identifiable, Hashable {
  case performance, bindings, lighting, power

  var id: Self { self }

  func title(using l10n: AppL10n) -> String {
    switch self {
    case .performance: return l10n.tr(.init("section.performance", defaultValue: "Performance"))
    case .bindings: return l10n.tr(.init("section.bindings", defaultValue: "Bindings"))
    case .lighting: return l10n.tr(.init("section.lighting", defaultValue: "Lighting"))
    case .power: return l10n.tr(.init("section.power", defaultValue: "Power"))
    }
  }

  var symbol: String {
    switch self {
    case .performance: return "dot.scope"
    case .bindings: return "cursorarrow.click.2"
    case .lighting: return "lightbulb"
    case .power: return "battery.75percent"
    }
  }

  static func available(for model: MouseModel) -> [SettingsSection] {
    var result: [SettingsSection] = [.performance]
    if model.hasButtonBindings { result.append(.bindings) }
    if model.hasRGB { result.append(.lighting) }
    if model.hasBattery || model.hasAutoPowerOff || model.hasLowBatteryWarning {
      result.append(.power)
    }
    return result
  }
}

struct MouseSettingsView: View {
  let controller: MouseController
  @Environment(\.l10n) private var l10n

  private struct PendingImport {
    let url: URL
    let target: MouseProfileTarget
  }

  @State private var columnVisibility: NavigationSplitViewVisibility = .all
  @State private var selectedSection: SettingsSection? = .performance
  @State private var showWarnings = false
  @State private var showImporter = false
  @State private var showExporter = false
  @State private var exportDocument: GMPProfileDocument?
  @State private var exportFilename = "profile.gmp1"
  @State private var importContext: MouseProfileTarget?
  @State private var pendingImport: PendingImport?
  @State private var resetTarget: MouseProfileTarget?
  @State private var shortcutEditor: ShortcutEditorRequest?

  private var activeSections: [SettingsSection] {
    guard let model = controller.model else { return [] }
    return SettingsSection.available(for: model)
  }

  private var currentSection: SettingsSection {
    if let selectedSection, activeSections.contains(selectedSection) { return selectedSection }
    return activeSections.first ?? .performance
  }

  private var windowTitle: String {
    controller.model?.name ?? "Sminthos"
  }

  private var windowSubtitle: String {
    switch controller.activity {
    case .scanning:
      return l10n.tr(.init("status.scanningDevices", defaultValue: "Scanning for devices…"))
    case .syncing:
      return l10n.tr(.init("status.readingSettings", defaultValue: "Reading mouse settings…"))
    case .writing:
      return l10n.tr(.init("status.writingProfileShort", defaultValue: "Writing onboard profile…"))
    case .idle: break
    }
    if let notice = controller.transientNotice { return notice }
    guard let model = controller.model, let state = controller.state else { return "" }
    var parts = [controller.connectionSummary]
    if model.hasProfiles, model.profileCount > 1, let profile = state.profile {
      let profileNumber = profile + 1
      parts.append(l10n.tr(.init("profile.number", defaultValue: "Profile \(profileNumber)")))
    }
    if let rate = state.pollingRate {
      parts.append("\(rate) Hz")
    }
    return parts.joined(separator: " · ")
  }

  private var primaryDeviceActionTitle: String {
    if controller.selectedID == nil {
      return l10n.tr(.init("action.scanDevices", defaultValue: "Scan Devices"))
    }
    if controller.hasReadFailure {
      return l10n.tr(.init("action.retryRead", defaultValue: "Retry Reading"))
    }
    return l10n.tr(.init("action.readSettings", defaultValue: "Read Mouse Settings"))
  }

  private func performPrimaryDeviceAction() {
    if controller.selectedID == nil { controller.scan() } else { controller.refresh() }
  }

  var body: some View {
    Group {
      if let model = controller.model, let state = controller.state {
        NavigationSplitView(columnVisibility: $columnVisibility) {
          sidebar(model: model, state: state)
            .navigationSplitViewColumnWidth(min: 190, ideal: 215, max: 250)
        } detail: {
          detailPane(model: model, state: state)
            .id(controller.selectedID ?? model.id)
            .navigationTitle(windowTitle)
            .navigationSubtitle(windowSubtitle)
            .toolbarTitleMenu { deviceMenuContent }
        }
      } else {
        connectionView
          .frame(maxWidth: .infinity, maxHeight: .infinity)
          .navigationTitle(windowTitle)
          .navigationSubtitle(windowSubtitle)
          .toolbarTitleMenu { deviceMenuContent }
      }
    }
    .frame(minWidth: 680, minHeight: 500)
    .toolbar { toolbarContent }
    .sheet(item: $shortcutEditor) { request in
      ShortcutEditor(controller: controller, request: request)
    }
    .onChange(of: controller.model?.id) { _, _ in
      if let current = selectedSection, !activeSections.contains(current) {
        selectedSection = activeSections.first ?? .performance
      } else if selectedSection == nil {
        selectedSection = activeSections.first ?? .performance
      }
    }
    .onChange(of: controller.importRequestID) { _, _ in beginImport() }
    .onChange(of: controller.exportRequestID) { _, _ in beginExport() }
    .onChange(of: controller.resetBindingsRequestID) { _, _ in
      if controller.canResetBindings { resetTarget = controller.profileTarget }
    }
    .fileImporter(isPresented: $showImporter, allowedContentTypes: [.gmp1]) { result in
      handleImportSelection(result)
    }
    .fileExporter(
      isPresented: $showExporter,
      document: exportDocument,
      contentType: .gmp1,
      defaultFilename: exportFilename
    ) { result in
      exportDocument = nil
      switch result {
      case .success(let url):
        controller.reportExportSuccess(url.lastPathComponent)
      case .failure(let error):
        if (error as? CocoaError)?.code != .userCancelled {
          controller.reportExportFailure(error)
        }
      }
    }
    .alert(
      l10n.tr(.init("alert.import.title", defaultValue: "Import to Current Onboard Profile?")),
      isPresented: Binding(
        get: { pendingImport != nil }, set: { if !$0 { pendingImport = nil } }),
      presenting: pendingImport
    ) { request in
      Button(l10n.tr(.init("action.cancel", defaultValue: "Cancel")), role: .cancel) {}
      Button(l10n.tr(.init("action.importConfirm", defaultValue: "Import Profile"))) {
        Task { await controller.importProfile(from: request.url, target: request.target) }
      }
    } message: { request in
      let filename = request.url.lastPathComponent
      let profileNumber = request.target.profile + 1
      Text(
        l10n.tr(
          .init(
            "alert.import.message",
            defaultValue:
              "Write the settings saved in “\(filename)” to Profile \(profileNumber) on the current mouse."
          )))
    }
    .alert(
      l10n.tr(.init("alert.resetBindings.title", defaultValue: "Restore Default Bindings?")),
      isPresented: Binding(get: { resetTarget != nil }, set: { if !$0 { resetTarget = nil } }),
      presenting: resetTarget
    ) { target in
      Button(l10n.tr(.init("action.cancel", defaultValue: "Cancel")), role: .cancel) {}
      Button(
        l10n.tr(.init("action.resetBindingsConfirm", defaultValue: "Restore Default Bindings")),
        role: .destructive
      ) {
        controller.resetBindings(target: target)
      }
    } message: { target in
      let profileNumber = target.profile + 1
      Text(
        l10n.tr(
          .init(
            "alert.resetBindings.message",
            defaultValue:
              "Restore standard button bindings on Profile \(profileNumber) to this model’s defaults."
          )))
    }
    .alert(
      l10n.tr(.init("alert.error.title", defaultValue: "Operation Could Not Be Completed")),
      isPresented: Binding(
        get: { controller.alertError != nil }, set: { if !$0 { controller.alertError = nil } }),
      presenting: controller.alertError
    ) { _ in
      Button(l10n.tr(.init("action.ok", defaultValue: "OK")), role: .cancel) {}
    } message: { message in
      Text(message)
    }
  }

  // MARK: - Sidebar

  private func sidebar(model: MouseModel, state: MouseState) -> some View {
    List(selection: $selectedSection) {
      Section {
        deviceSidebarHeader(model: model, state: state)
      }
      Section(l10n.tr(.init("sidebar.mouseSettings", defaultValue: "Mouse Settings"))) {
        ForEach(SettingsSection.available(for: model)) { section in
          NavigationLink(value: section) {
            Label(section.title(using: l10n), systemImage: section.symbol)
          }
        }
      }
    }
    .listStyle(.sidebar)
  }

  private func deviceSidebarHeader(model: MouseModel, state: MouseState) -> some View {
    HStack(spacing: 10) {
      Image(systemName: "computermouse.fill")
        .font(.system(size: 16, weight: .medium))
        .foregroundStyle(.tint)
        .frame(width: 32, height: 32)
        .background(.tint.opacity(0.14), in: RoundedRectangle(cornerRadius: 8))

      VStack(alignment: .leading, spacing: 2) {
        Text(model.name)
          .font(.subheadline.weight(.semibold))
          .lineLimit(2)
          .fixedSize(horizontal: false, vertical: true)
        Text(controller.connectionSummary)
          .font(.caption)
          .foregroundStyle(.secondary)
      }
      .frame(maxWidth: .infinity, alignment: .leading)

      Menu {
        deviceMenuContent
      } label: {
        Image(systemName: "chevron.up.chevron.down")
          .font(.caption.weight(.semibold))
          .foregroundStyle(.secondary)
          .frame(width: 22, height: 22)
          .contentShape(Rectangle())
      }
      .menuStyle(.borderlessButton)
      .menuIndicator(.hidden)
      .fixedSize()
      .disabled(!controller.canScanDevices)
      .help(l10n.tr(.init("sidebar.switchDevice", defaultValue: "Switch mouse device")))
      .accessibilityLabel(
        l10n.tr(.init("sidebar.switchDevice", defaultValue: "Switch mouse device")))
    }
    .padding(.vertical, 4)
  }

  @ViewBuilder
  private var deviceMenuContent: some View {
    if !controller.devices.isEmpty {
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
        .disabled(!controller.canScanDevices)
      }
      Divider()
    }
    Button(
      l10n.tr(.init("action.scanDevices", defaultValue: "Scan Devices")), action: controller.scan
    )
    .disabled(!controller.canScanDevices)
  }

  // MARK: - Detail Pane

  private func detailPane(model: MouseModel, state: MouseState) -> some View {
    let target = controller.profileTarget
    let commitColor: (MouseColorSetting, MouseRGB) -> ColorSubmission = { setting, color in
      guard let target, target == controller.profileTarget else { return .finished }
      if controller.isBusy {
        let (changes, continuation) = AsyncStream<Void>.makeStream()
        withObservationTracking {
          _ = controller.isBusy
        } onChange: {
          continuation.finish()
        }
        return .waitingForDevice(changes)
      }
      if controller.canEdit, let latest = controller.state,
        let change = setting.change(to: color, model: model, state: latest)
      {
        controller.apply(change)
      }
      return .finished
    }
    return Group {
      switch currentSection {
      case .performance:
        PerformancePane(
          model: model,
          state: state,
          booster: controller.booster,
          editable: controller.canEdit,
          isBusy: controller.isBusy,
          commitColor: commitColor,
          apply: controller.apply
        )
      case .bindings:
        BindingPane(
          model: model,
          state: state,
          controller: controller,
          editShortcut: editShortcut
        )
      case .lighting:
        LightingPane(
          model: model,
          state: state,
          editable: controller.canEdit,
          isBusy: controller.isBusy,
          commitColor: commitColor,
          apply: controller.apply
        )
      case .power:
        PowerPane(
          model: model,
          state: state,
          editable: controller.canEdit,
          isBusy: controller.isBusy,
          apply: controller.apply
        )
      }
    }
    .id("\(currentSection.rawValue)-\(state.profile ?? -1)")
    .disabled(controller.isBusy)
    .safeAreaInset(edge: .top, spacing: 0) {
      VStack(spacing: 0) {
        if let error = controller.errorBanner {
          errorBannerView(error)
          Divider()
        }
      }
    }
  }

  private func editShortcut(_ target: ShortcutTarget, choice: ShortcutMenuChoice) {
    if controller.isDevelopmentPreview {
      shortcutEditor = ShortcutEditorRequest(target: target)
      return
    }
    guard controller.isCurrentShortcutTarget(target) else { return }
    let record = controller.shortcutRecord(for: target.slot.id, shift: target.shift)
    let current = record?.pending ?? record?.confirmed
    let allowsRecording = record?.pending == nil
    controller.shortcuts.refreshPermission()
    let action: ShortcutAction?
    switch choice {
    case .preset(let preset):
      guard allowsRecording else { return }
      action = .preset(preset)
    case .record:
      guard allowsRecording else { return }
      shortcutEditor = ShortcutEditorRequest(
        target: target, action: current?.action, recordsNextKey: true)
      return
    case .reapply: action = current?.action
    }
    guard let action else { return }
    guard controller.shortcuts.hasPermission else {
      shortcutEditor = ShortcutEditorRequest(
        target: target, action: action, allowsRecording: allowsRecording)
      return
    }
    Task {
      do {
        try await controller.saveShortcut(action, target: target)
      } catch {
        let issue = error as? ShortcutIssue
        let notice =
          issue == .permission ? nil : issue?.text(using: l10n) ?? error.localizedDescription
        shortcutEditor = ShortcutEditorRequest(
          target: target, action: action, notice: notice,
          allowsRecording: controller.shortcutRecord(for: target.slot.id, shift: target.shift)?
            .pending == nil)
      }
    }
  }

  private func errorBannerView(_ message: String) -> some View {
    HStack(spacing: 10) {
      Image(systemName: "exclamationmark.triangle.fill")
        .foregroundStyle(.orange)
      Text(message)
        .font(.callout)
        .lineLimit(2)
        .textSelection(.enabled)
      Spacer(minLength: 8)
      Button(
        l10n.tr(.init("action.readSettings", defaultValue: "Read Mouse Settings")),
        action: controller.refresh
      )
      .controlSize(.small)
      .disabled(!controller.canReadDevice)
      Button {
        controller.dismissError()
      } label: {
        Image(systemName: "xmark")
          .font(.caption.weight(.semibold))
      }
      .buttonStyle(.borderless)
      .help(l10n.tr(.init("action.dismissNotice", defaultValue: "Dismiss notice")))
      .accessibilityLabel(l10n.tr(.init("action.dismissNotice", defaultValue: "Dismiss notice")))
    }
    .padding(.horizontal, 16)
    .padding(.vertical, 8)
    .background(.orange.opacity(0.10))
  }

  // MARK: - Toolbar

  @ToolbarContentBuilder
  private var toolbarContent: some ToolbarContent {
    if let model = controller.model, let state = controller.state {
      if model.hasBattery, let level = state.battery {
        ToolbarItem(placement: .automatic) {
          let charging = state.charging == true
          let statusText = BatteryAppearance.statusDescription(
            level: level, charging: charging, using: l10n)
          Button {
            if activeSections.contains(.power) { selectedSection = .power }
          } label: {
            HStack(spacing: 4) {
              Image(systemName: BatteryAppearance.iconName(level: level, charging: charging))
                .foregroundStyle(BatteryAppearance.tintColor(level: level, charging: charging))
              Text("\(level)%")
                .monospacedDigit()
            }
          }
          .help(statusText)
          .accessibilityLabel(
            l10n.tr(
              .init(
                "battery.accessibility", defaultValue: "Battery \(level)%, \(statusText)")))
        }
      }

      if model.hasProfiles {
        ToolbarItem(placement: .automatic) {
          Menu {
            if model.profileCount > 1 {
              Section(l10n.tr(.init("menu.onboardProfile", defaultValue: "Onboard Profile"))) {
                ForEach(0..<model.profileCount, id: \.self) { index in
                  let number = index + 1
                  let label = l10n.tr(.init("profile.number", defaultValue: "Profile \(number)"))
                  Button {
                    if state.profile != index { controller.apply(.profile(index)) }
                  } label: {
                    if index == state.profile {
                      Label(label, systemImage: "checkmark")
                    } else {
                      Text(label)
                    }
                  }
                }
              }
              .disabled(!controller.canEdit || controller.isBusy || state.profile == nil)
              Divider()
            }
            Button {
              beginImport()
            } label: {
              Label(
                l10n.tr(.init("action.importProfile", defaultValue: "Import Profile…")),
                systemImage: "square.and.arrow.down")
            }
            .disabled(!controller.canManageProfileFiles)

            Button {
              beginExport()
            } label: {
              Label(
                l10n.tr(.init("action.exportProfile", defaultValue: "Export Profile…")),
                systemImage: "square.and.arrow.up")
            }
            .disabled(!controller.canManageProfileFiles)
          } label: {
            if model.profileCount > 1 {
              let title =
                state.profile.map { profile in
                  let number = profile + 1
                  return l10n.tr(.init("profile.number", defaultValue: "Profile \(number)"))
                } ?? l10n.tr(.init("menu.onboardProfile", defaultValue: "Onboard Profile"))
              Label(title, systemImage: "square.stack.3d.up")
            } else {
              Label(
                l10n.tr(.init("profile.file", defaultValue: "Profile File")),
                systemImage: "square.stack.3d.up")
            }
          }
          .help(
            l10n.tr(
              .init(
                "profile.toolbarHelp",
                defaultValue: "Switch onboard profile or import/export .gmp1 profile files")))
        }
      }

    }

    let diagnostics = controller.diagnosticItems
    if !diagnostics.isEmpty {
      ToolbarItem(placement: .automatic) {
        Button {
          showWarnings.toggle()
        } label: {
          Label(
            l10n.tr(.init("toolbar.readDetails", defaultValue: "Read Details")),
            systemImage: "exclamationmark.triangle.fill"
          )
          .symbolRenderingMode(.multicolor)
        }
        .help(
          l10n.tr(
            .init(
              "toolbar.readDetailsHelp",
              defaultValue: "View device read details (\(diagnostics.count) items)"))
        )
        .popover(isPresented: $showWarnings) {
          warningsPopover(diagnostics)
        }
      }
    }

    ToolbarItem(placement: .primaryAction) {
      if controller.activity == .scanning || controller.activity == .syncing {
        ProgressView()
          .controlSize(.small)
          .frame(width: 28)
          .help(
            controller.activity == .scanning
              ? l10n.tr(.init("status.scanningDevices", defaultValue: "Scanning for devices…"))
              : l10n.tr(.init("status.readingSettings", defaultValue: "Reading mouse settings…")))
      } else {
        Button(action: performPrimaryDeviceAction) {
          Label(primaryDeviceActionTitle, systemImage: "arrow.clockwise")
        }
        .disabled(!controller.canScanDevices)
        .help(primaryDeviceActionTitle)
      }
    }
  }

  private func warningsPopover(_ diagnostics: [String]) -> some View {
    VStack(alignment: .leading, spacing: 10) {
      Label(
        l10n.tr(.init("toolbar.readDetailsTitle", defaultValue: "Device Read Details")),
        systemImage: "exclamationmark.triangle.fill"
      )
      .font(.headline)
      ScrollView {
        VStack(alignment: .leading, spacing: 10) {
          ForEach(diagnostics, id: \.self) { detail in
            Text(detail).font(.callout)
          }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .textSelection(.enabled)
      }
      Button(l10n.tr(.init("action.copyDiagnostics", defaultValue: "Copy Diagnostics"))) {
        controller.copyDiagnostics()
        showWarnings = false
      }
    }
    .padding()
    .frame(width: 360, height: 206)
  }

  // MARK: - Disconnected State

  @ViewBuilder
  private var connectionView: some View {
    if controller.isBusy {
      VStack(spacing: 12) {
        ProgressView()
          .controlSize(.large)
        Text(controller.status)
          .foregroundStyle(.secondary)
      }
    } else {
      let selected = controller.selectedID != nil
      ContentUnavailableView {
        Label(
          connectionTitle(hasSelectedDevice: selected),
          systemImage: controller.hasReadFailure ? "exclamationmark.triangle" : "computermouse"
        )
      } description: {
        VStack(spacing: 6) {
          if !selected || controller.hasReadFailure {
            Text(controller.status)
              .textSelection(.enabled)
          }
          if !selected {
            Text(
              l10n.tr(
                .init(
                  "connection.connectHint",
                  defaultValue:
                    "Connect your mouse via USB cable or 2.4 GHz receiver, wake it up, and scan again."
                )))
          }
        }
      } actions: {
        VStack(spacing: 8) {
          Button(primaryDeviceActionTitle, action: performPrimaryDeviceAction)
            .buttonStyle(.borderedProminent)
            .disabled(!controller.canScanDevices)
          if !controller.diagnosticItems.isEmpty {
            Button(
              l10n.tr(.init("action.copyDiagnostics", defaultValue: "Copy Diagnostics")),
              action: controller.copyDiagnostics
            )
            .buttonStyle(.borderless)
          }
        }
      }
    }
  }

  private func connectionTitle(hasSelectedDevice: Bool) -> String {
    guard hasSelectedDevice else {
      return l10n.tr(.init("connection.emptyTitle", defaultValue: "No Supported Mouse Connected"))
    }
    if controller.hasReadFailure {
      return l10n.tr(
        .init("connection.readFailedTitle", defaultValue: "Could Not Read Mouse Settings"))
    }
    return l10n.tr(.init("connection.unreadTitle", defaultValue: "Mouse Settings Not Read Yet"))
  }

  // MARK: - Profile Import / Export

  private func beginImport() {
    guard controller.canManageProfileFiles, let target = controller.profileTarget else { return }
    importContext = target
    showImporter = true
  }

  private func handleImportSelection(_ result: Result<URL, Error>) {
    let context = importContext
    importContext = nil
    switch result {
    case .success(let url):
      guard let context, controller.profileTarget == context else {
        controller.showAlertError(
          l10n.tr(
            .init(
              "error.importCanceled",
              defaultValue: "Device or onboard profile changed. Import canceled.")))
        return
      }
      pendingImport = PendingImport(url: url, target: context)
    case .failure(let error):
      if (error as? CocoaError)?.code != .userCancelled {
        controller.showAlertError(error.localizedDescription)
      }
    }
  }

  private func beginExport() {
    guard controller.canManageProfileFiles else { return }
    do {
      let prepared = try controller.prepareExport()
      exportDocument = GMPProfileDocument(data: prepared.data)
      exportFilename = prepared.defaultFilename
      showExporter = true
    } catch {
      controller.showAlertError(error.localizedDescription)
    }
  }
}
