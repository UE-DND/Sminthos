import AppKit
import MouseCore
import MouseHID
import Observation

struct DeviceChoice: Identifiable {
  let id: String
  let name: String
}

struct MouseProfileTarget: Equatable, Sendable {
  let deviceID: String
  let profile: Int
}

protocol MouseDeviceService: Sendable {
  func discover() async -> MouseSearch
  func read(_ mouse: AttachedMouse) async throws -> MouseReading
  func apply(_ changes: [MouseChange], to mouse: AttachedMouse, expected: MouseState) async throws
    -> MouseReading
  func connectionChanges() -> AsyncStream<Void>
}

extension MouseHardwareClient: MouseDeviceService {}

@MainActor @Observable
final class MouseController {
  enum Activity: Equatable {
    case idle, scanning, syncing, writing
  }

  enum AppearanceMode: String, CaseIterable, Identifiable {
    case system, light, dark

    var id: Self { self }

    func title(using l10n: AppL10n) -> String {
      switch self {
      case .system: l10n.tr(.init("appearance.system", defaultValue: "System"))
      case .light: l10n.tr(.init("appearance.light", defaultValue: "Light"))
      case .dark: l10n.tr(.init("appearance.dark", defaultValue: "Dark"))
      }
    }

    var appAppearance: NSAppearance? {
      switch self {
      case .system: nil
      case .light: NSAppearance(named: .aqua)
      case .dark: NSAppearance(named: .darkAqua)
      }
    }
  }

  private enum StatusMessage: Equatable {
    case findingMouse
    case scanningInterfaces
    case syncingDevice
    case writingProfile
    case noMouseDetected
    case readComplete
    case readFailed(String)
    case writeComplete
    case previewBanner
    case custom(String)

    func text(using l10n: AppL10n) -> String {
      switch self {
      case .findingMouse:
        l10n.tr(.init("status.findingMouse", defaultValue: "Looking for mouse…"))
      case .scanningInterfaces:
        l10n.tr(
          .init("status.scanningInterfaces", defaultValue: "Scanning configuration interfaces…"))
      case .syncingDevice:
        l10n.tr(.init("status.readingSettings", defaultValue: "Reading mouse settings…"))
      case .writingProfile:
        l10n.tr(.init("status.writingProfile", defaultValue: "Writing onboard profile…"))
      case .noMouseDetected:
        l10n.tr(.init("status.noMouseDetected", defaultValue: "No supported ASUS mouse detected."))
      case .readComplete:
        l10n.tr(
          .init("status.readComplete", defaultValue: "Current configuration read from mouse."))
      case .writeComplete:
        l10n.tr(
          .init(
            "status.writeComplete",
            defaultValue: "Device acknowledged; current configuration refreshed."))
      case .previewBanner:
        l10n.tr(
          .init(
            "status.previewBanner",
            defaultValue: "Read-Only Preview · ROG Keris II Ace Sample Profile"))
      case .readFailed(let message), .custom(let message):
        message
      }
    }
  }

  private enum TransientNotice: Equatable {
    case settingsRead
    case diagnosticsCopied
    case profileMatches
    case imported(String)
    case exported(String)

    func text(using l10n: AppL10n) -> String {
      switch self {
      case .settingsRead:
        l10n.tr(.init("notice.settingsRead", defaultValue: "Mouse settings read"))
      case .diagnosticsCopied:
        l10n.tr(.init("notice.diagnosticsCopied", defaultValue: "Diagnostics copied"))
      case .profileMatches:
        l10n.tr(
          .init("notice.profileMatches", defaultValue: "Mouse settings already match the file"))
      case .imported(let filename):
        l10n.tr(.init("notice.imported", defaultValue: "Imported \(filename)"))
      case .exported(let filename):
        l10n.tr(.init("notice.exported", defaultValue: "Exported \(filename)"))
      }
    }
  }

  // MARK: - Preferences

  var appearance: AppearanceMode {
    didSet {
      preferences.set(appearance.rawValue, forKey: "appearanceMode")
      NSApplication.shared.appearance = appearance.appAppearance
    }
  }

  var language: AppLanguage {
    didSet {
      preferences.set(language.rawValue, forKey: "appLanguage")
      SminthosLocalization.language = language
    }
  }

  var l10n: AppL10n { AppL10n(language: language) }
  var locale: Locale { language.locale }

  var settingsTab: SettingsTab = .general
  private(set) var cachedBindingProfileCount = 0

  // MARK: - Device State

  private(set) var model: MouseModel?
  private(set) var state: MouseState?
  private(set) var devices: [DeviceChoice] = []
  private(set) var selectedID: String?
  #if DEBUG
    private(set) var isDevelopmentPreview = false
  #else
    var isDevelopmentPreview: Bool { false }
  #endif
  private(set) var activity: Activity = .idle
  private(set) var booster = false
  private var statusMessage: StatusMessage = .findingMouse
  private(set) var discoveryNotes: [String] = []
  private(set) var errorBanner: String?
  private var transientNoticeState: TransientNotice?
  var alertError: String?

  private(set) var importRequestID = 0
  private(set) var exportRequestID = 0
  private(set) var resetBindingsRequestID = 0

  var status: String { statusMessage.text(using: l10n) }
  var transientNotice: String? { transientNoticeState?.text(using: l10n) }

  var isBusy: Bool { activity != .idle }
  var isWriting: Bool { activity == .writing }
  var canScanDevices: Bool { !isBusy && !isDevelopmentPreview }
  var canReadDevice: Bool { canScanDevices && selectedID != nil }

  var hasReadFailure: Bool {
    selectedID != nil && state == nil && deviceError != nil
  }

  private var deviceError: String? {
    if let errorBanner { return errorBanner }
    switch statusMessage {
    case .readFailed(let message): return message
    case .custom(let message) where selectedID != nil: return message
    default: return nil
    }
  }

  var diagnosticItems: [String] {
    let items = [deviceError].compactMap { $0 } + (state?.warnings ?? []) + discoveryNotes
    var seen: Set<String> = []
    return items.filter { !$0.isEmpty && seen.insert($0).inserted }
  }

  var diagnosticReport: String {
    let version = Bundle.main.object(forInfoDictionaryKey: "CFBundleShortVersionString") as? String
    var lines = [version.map { "Sminthos \($0)" } ?? "Sminthos"]
    if let model {
      lines.append("\(model.name) · \(connectionSummary)")
    }
    let details = diagnosticItems
    lines.append(contentsOf: details.isEmpty ? [status] : details)
    return lines.joined(separator: "\n")
  }

  var canEdit: Bool {
    state != nil && selectedID != nil && (model?.profileCount == 1 || state?.profile != nil)
  }

  var canManageProfileFiles: Bool {
    canEdit && !isBusy && model?.hasProfiles == true && state?.profile != nil
  }

  var canResetBindings: Bool {
    canEdit && !isBusy && model?.hasButtonBindings == true && !(state?.bindings.isEmpty ?? true)
  }

  var connectionSummary: String {
    guard let model else { return "" }
    #if DEBUG
      if isDevelopmentPreview {
        return l10n.tr(.init("connection.preview", defaultValue: "Read-Only Development Preview"))
      }
    #endif
    if model.isOmni { return booster ? "OMNI · 8K" : "OMNI" }
    return model.wireless
      ? "2.4 GHz"
      : l10n.tr(.init("connection.wired", defaultValue: "Wired"))
  }

  var profileTarget: MouseProfileTarget? {
    guard let selectedID, let model, let state,
      let profile = state.profile ?? (model.profileCount == 1 ? 0 : nil)
    else { return nil }
    return MouseProfileTarget(deviceID: selectedID, profile: profile)
  }

  @ObservationIgnored private let preferences: UserDefaults
  let shortcuts: ShortcutBindings
  private let worker: any MouseDeviceService
  private let waitForReread: @Sendable (Duration) async throws -> Void
  private let readProfile: @Sendable (URL) async throws -> Data
  @ObservationIgnored private var hasConfigurationEndpoint = false
  @ObservationIgnored private var attached: [AttachedMouse] = []
  private var selection: AttachedMouse? { attached.first { $0.id == selectedID } }
  @ObservationIgnored private var generation = 0
  @ObservationIgnored private var isMonitoring = false
  @ObservationIgnored private var isActive = true
  @ObservationIgnored private var backgroundScan = false
  @ObservationIgnored private var pendingScan = false
  @ObservationIgnored private var rereadTask: Task<Void, Never>?
  @ObservationIgnored private var noticeTask: Task<Void, Never>?
  @ObservationIgnored private var terminationReply: (() -> Void)?

  init(
    worker: any MouseDeviceService = MouseHardwareClient(),
    preferences: UserDefaults = .standard,
    shortcutSystem: any ShortcutSystem = MacShortcutSystem(),
    waitForReread: @escaping @Sendable (Duration) async throws -> Void = {
      try await Task.sleep(for: $0)
    },
    readProfile: @escaping @Sendable (URL) async throws -> Data = ProfileFileReader.read
  ) {
    self.worker = worker
    self.preferences = preferences
    shortcuts = ShortcutBindings(preferences: preferences, system: shortcutSystem)
    self.waitForReread = waitForReread
    self.readProfile = readProfile
    let initialAppearance =
      preferences.string(forKey: "appearanceMode")
      .flatMap(AppearanceMode.init(rawValue:)) ?? .system
    appearance = initialAppearance
    // Property observers do not run during initialization. Apply the saved mode before creating windows.
    NSApplication.shared.appearance = initialAppearance.appAppearance
    let initialLanguage =
      preferences.string(forKey: "appLanguage")
      .flatMap(AppLanguage.init(rawValue:)) ?? .system
    language = initialLanguage
    SminthosLocalization.language = initialLanguage
    cachedBindingProfileCount = Self.bindingCacheKeys(in: preferences).count
  }

  // MARK: - Monitoring & Discovery

  func monitor(arguments: [String] = CommandLine.arguments) async {
    guard !isMonitoring else { return }
    #if DEBUG
      if arguments.contains("--preview") {
        loadDevelopmentPreview()
        return
      }
    #endif
    shortcuts.start()
    isMonitoring = true
    defer {
      shortcuts.stop()
      isMonitoring = false
      pendingScan = false
      rereadTask?.cancel()
    }
    var initial = true
    while !Task.isCancelled {
      for await _ in worker.connectionChanges() {
        guard !Task.isCancelled else { return }
        if initial && !isBusy && !backgroundScan {
          scan()
        } else {
          requestBackgroundScan()
        }
        initial = false
      }
      // Retry if IOKit could not install its event source.
      do { try await Task.sleep(for: .seconds(6)) } catch { return }
    }
  }

  func setActive(_ active: Bool) {
    if active { shortcuts.refreshPermission() }
    guard active != isActive else { return }
    isActive = active
    if active {
      requestBackgroundScan()
    } else {
      scheduleReread()
    }
  }

  private func requestBackgroundScan() {
    guard isMonitoring, isActive || shortcuts.hasBindings else { return }
    guard !isBusy, !backgroundScan else {
      pendingScan = true
      return
    }
    discover(manual: false)
  }

  private func scheduleReread() {
    rereadTask?.cancel()
    guard isMonitoring, hasConfigurationEndpoint, isActive || shortcuts.hasBindings else { return }
    // Onboard settings and a sleeping paired mouse can change without a USB event.
    let delay: Duration = state == nil ? .seconds(6) : .seconds(20)
    rereadTask = Task {
      do { try await waitForReread(delay) } catch { return }
      guard !Task.isCancelled else { return }
      requestBackgroundScan()
    }
  }

  func scan() {
    guard !isDevelopmentPreview else { return }
    discover(manual: true)
  }

  func dismissError() { errorBanner = nil }

  func copyDiagnostics() {
    let pasteboard = NSPasteboard.general
    pasteboard.clearContents()
    if pasteboard.setString(diagnosticReport, forType: .string) {
      showTransientNotice(.diagnosticsCopied)
    }
  }

  func requestImport() {
    guard canManageProfileFiles else { return }
    importRequestID += 1
  }

  func requestExport() {
    guard canManageProfileFiles else { return }
    exportRequestID += 1
  }

  func requestResetBindings() {
    guard canResetBindings else { return }
    resetBindingsRequestID += 1
  }

  private func discover(manual: Bool) {
    guard !isBusy else { return }
    rereadTask?.cancel()
    generation += 1
    let token = generation
    if manual {
      activity = .scanning
      errorBanner = nil
      clearTransientNotice()
      statusMessage = .scanningInterfaces
      if selectedID == nil {
        state = nil
        model = nil
      }
    }
    backgroundScan = !manual
    Task {
      let found = await worker.discover()
      guard token == generation else { return }
      hasConfigurationEndpoint = !found.endpointIDs.isEmpty
      discoveryNotes = found.messages
      attached = found.mice
      shortcuts.updateConnections(
        attached.map { ($0.cacheID, $0.registryID) }, endpointIDs: found.endpointIDs)
      let counts = Dictionary(grouping: attached, by: { $0.model.name })
      devices = attached.map { mouse in
        let label =
          (counts[mouse.model.name]?.count ?? 0) > 1
          ? "\(mouse.model.name) · \(String(mouse.registryID, radix: 16))" : mouse.model.name
        return DeviceChoice(id: mouse.id, name: label)
      }
      guard let mouse = selection ?? attached.first else {
        selectedID = nil
        state = nil
        model = nil
        booster = false
        errorBanner = nil
        statusMessage =
          discoveryNotes.isEmpty
          ? .noMouseDetected : .custom(discoveryNotes.joined(separator: "\n"))
        finish()
        return
      }
      if selectedID != mouse.id {
        state = nil
        booster = false
        errorBanner = nil
        clearTransientNotice()
        statusMessage = .syncingDevice
      }
      selectedID = mouse.id
      model = mouse.model
      if shortcuts.hasBindings {
        await observeOtherMice(than: mouse)
        guard token == generation else { return }
      }
      await load(mouse, token: token, notifySuccess: manual)
    }
  }

  func select(_ id: String) {
    guard !isBusy, let mouse = attached.first(where: { $0.id == id }) else { return }
    selectedID = id
    model = mouse.model
    state = nil
    booster = false
    errorBanner = nil
    clearTransientNotice()
    refresh()
  }

  func refresh() {
    guard canReadDevice, let mouse = selection else { return }
    rereadTask?.cancel()
    generation += 1
    let token = generation
    activity = .syncing
    backgroundScan = false
    errorBanner = nil
    statusMessage = .syncingDevice
    Task { await load(mouse, token: token, notifySuccess: true) }
  }

  private func load(_ mouse: AttachedMouse, token: Int, notifySuccess: Bool) async {
    do {
      let reading = try await worker.read(mouse)
      guard token == generation else { return }
      accept(reading, mouse: mouse)
      errorBanner = nil
      statusMessage = .readComplete
      if notifySuccess { showTransientNotice(.settingsRead) }
    } catch {
      guard token == generation else { return }
      shortcuts.invalidateObservation(for: mouse.cacheID)
      state = nil
      booster = false
      errorBanner = nil
      statusMessage = .readFailed(error.localizedDescription)
    }
    finish()
  }

  private func finish() {
    activity = .idle
    backgroundScan = false
    if let reply = terminationReply {
      terminationReply = nil
      reply()
    } else if pendingScan {
      pendingScan = false
      requestBackgroundScan()
    } else {
      scheduleReread()
    }
  }

  private func showTransientNotice(_ notice: TransientNotice) {
    noticeTask?.cancel()
    transientNoticeState = notice
    noticeTask = Task {
      try? await Task.sleep(for: .seconds(3))
      guard !Task.isCancelled else { return }
      if transientNoticeState == notice { transientNoticeState = nil }
    }
  }

  private func clearTransientNotice() {
    noticeTask?.cancel()
    noticeTask = nil
    transientNoticeState = nil
  }

  #if DEBUG
    private func loadDevelopmentPreview() {
      guard !isBusy, let example = MouseCatalog.direct(productID: 0x1B16) else { return }
      generation += 1
      backgroundScan = false
      isDevelopmentPreview = true
      selectedID = nil
      model = example
      booster = false
      errorBanner = nil
      clearTransientNotice()
      var sample = MouseState()
      sample.profile = 0
      sample.dpiStage = 2
      sample.dpiCount = 4
      sample.dpi = [1: 400, 2: 800, 3: 1600, 4: 3200]
      sample.dpiY = sample.dpi
      sample.dpiColors = [
        1: .init(r: 220, g: 68, b: 75), 2: .init(r: 106, g: 142, b: 60),
        3: .init(r: 53, g: 134, b: 206), 4: .init(r: 163, g: 95, b: 208),
      ]
      sample.pollingRate = 1000
      sample.liftOff = 0
      sample.snapping = false
      sample.angle = 0
      sample.battery = 80
      sample.charging = false
      sample.powerOff = 3
      sample.lowBattery = 20
      sample.lighting = [0: .init(mode: 0, brightness: 50, color: .init(r: 211, g: 64, b: 75))]
      for slot in example.buttonSlots { sample.bindings[slot.id] = slot.sourceCode }
      state = sample
      statusMessage = .previewBanner
    }
  #endif

  // MARK: - Device Writes & Profile Files

  func apply(_ change: MouseChange) {
    switch change {
    case .binding(_, let action, _), .guardedBinding(_, let action, _),
      .shortcutTrigger(_, let action, _):
      if shortcuts.reserves(action) {
        alertError = ShortcutIssue.conflict.text(using: l10n)
        return
      }
    default: break
    }
    write([change], successNotice: nil)
  }

  private func startWrite() {
    generation += 1
    activity = .writing
    backgroundScan = false
    errorBanner = nil
    statusMessage = .writingProfile
  }

  private func write(_ changes: [MouseChange], successNotice: TransientNotice?) {
    guard canEdit, !isBusy, let mouse = selection, let expected = state else { return }
    guard !changes.isEmpty else {
      showTransientNotice(.profileMatches)
      return
    }
    startWrite()
    Task {
      do {
        let reading = try await worker.apply(changes, to: mouse, expected: expected)
        if let profile = expected.profile ?? (mouse.model.profileCount == 1 ? 0 : nil) {
          for change in changes {
            switch change {
            case .binding(let slot, _, let shift), .guardedBinding(let slot, _, let shift),
              .shortcutTrigger(let slot, _, let shift):
              shortcuts.remove(on: mouse.cacheID, profile: profile, slot: slot, shift: shift)
            case .rapidFire(let slot, _, _, _, _):
              shortcuts.remove(on: mouse.cacheID, profile: profile, slot: slot, shift: false)
            case .resetBindings:
              shortcuts.remove(on: mouse.cacheID, profile: profile, shift: false)
            default: break
            }
          }
        }
        completeWrite(reading, mouse: mouse)
        if let successNotice { showTransientNotice(successNotice) }
      } catch {
        await recoverWrite(error, mouse: mouse)
      }
      finish()
    }
  }

  private func completeWrite(_ reading: MouseReading, mouse: AttachedMouse) {
    storeBindingCache(reading.state, mouse: mouse)
    accept(reading, mouse: mouse)
    errorBanner = nil
    statusMessage = .writeComplete
  }

  private func recoverWrite(_ error: any Error, mouse: AttachedMouse) async {
    let message = error.localizedDescription
    // The device can save part of an operation before a timeout or disconnect.
    if let fresh = try? await worker.read(mouse) {
      accept(fresh, mouse: mouse)
      errorBanner = message
    } else {
      state = nil
      booster = false
      errorBanner = nil
      shortcuts.invalidateObservation(for: mouse.cacheID)
    }
    statusMessage = .custom(message)
  }

  func shortcutTarget(for slot: MouseButtonSlot, shift: Bool) -> ShortcutTarget? {
    guard let profile = profileTarget, let state, let model,
      model.buttonSlots.contains(where: { $0.id == slot.id }),
      !state.bindings.isEmpty, slot.readGroup == nil || state.bindings[slot.id] != nil,
      !shift || (model.hasSpeedShift && state.bindings[slot.id] != 0xFD)
    else { return nil }
    return ShortcutTarget(
      profile: profile, slot: slot, shift: shift,
      expectedCode: (shift ? state.shiftBindings : state.bindings)[slot.id],
      expectedStandardCode: shift ? state.bindings[slot.id] : nil)
  }

  func isCurrentShortcutTarget(_ target: ShortcutTarget) -> Bool {
    shortcutTarget(for: target.slot, shift: target.shift) == target
  }

  func shortcutRecord(for slot: Int, shift: Bool) -> ShortcutRecord? {
    guard let mouse = selection, let profile = profileTarget?.profile else { return nil }
    return shortcuts.record(
      at: .init(device: mouse.cacheID, profile: profile, slot: slot, shift: shift))
  }

  func saveShortcut(_ action: ShortcutAction, target: ShortcutTarget) async throws {
    guard !isDevelopmentPreview, !isBusy, isCurrentShortcutTarget(target),
      let mouse = selection, let expected = state
    else { throw ShortcutIssue.stale }
    shortcuts.refreshPermission()
    guard shortcuts.hasPermission else { throw ShortcutIssue.permission }
    let address = ShortcutAddress(
      device: mouse.cacheID, profile: target.profile.profile, slot: target.slot.id,
      shift: target.shift)
    let previous = shortcuts.record(at: address)
    if let confirmed = previous?.confirmed, previous?.pending == nil, confirmed.action == action,
      confirmed.code == target.expectedCode, shortcuts.issue(at: address) == nil
    {
      return
    }
    startWrite()
    defer { finish() }
    await observeOtherMice(than: mouse)
    let binding: ShortcutBinding
    do {
      binding = try shortcuts.stage(action, at: address)
    } catch {
      statusMessage = .readComplete
      throw error
    }
    let change = MouseChange.shortcutTrigger(
      slot: target.slot.id, code: binding.code, shift: target.shift)
    var writeVerified = false
    do {
      let reading = try await worker.apply([change], to: mouse, expected: expected)
      writeVerified = true
      try shortcuts.confirm(binding, at: address)
      completeWrite(reading, mouse: mouse)
    } catch {
      // A single mutation wraps failures after the first write. Local confirmation happens later.
      let uncertain =
        writeVerified || (error as? MouseProtocolError)?.mayHaveChangedSettings == true
      shortcuts.fail(at: address, previous: previous, uncertain: uncertain)
      await recoverWrite(error, mouse: mouse)
      throw error
    }
  }

  func replaceShortcut(_ record: ShortcutRecord, with action: UInt16, target: ShortcutTarget)
    async throws
  {
    guard !isDevelopmentPreview, !isBusy, isCurrentShortcutTarget(target),
      let mouse = selection, let expected = state, shortcuts.isConnected(mouse.cacheID)
    else { throw ShortcutIssue.stale }
    let address = ShortcutAddress(
      device: mouse.cacheID, profile: target.profile.profile, slot: target.slot.id,
      shift: target.shift)
    guard shortcuts.record(at: address) == record else { throw ShortcutIssue.stale }
    guard !shortcuts.reserves(action) else { throw ShortcutIssue.conflict }
    guard mouse.model.supportsBinding(action), !target.shift || action != 0xFD else {
      throw MouseProtocolError.invalid
    }

    startWrite()
    defer { finish() }
    do {
      if !target.shift, target.slot.readGroup != nil, target.expectedCode == action {
        let reading = try await worker.read(mouse)
        let profile = reading.state.profile ?? (mouse.model.profileCount == 1 ? 0 : nil)
        guard profile == target.profile.profile, reading.state.bindings[target.slot.id] == action
        else { throw ShortcutIssue.stale }
        accept(reading, mouse: mouse)
        statusMessage = .readComplete
      } else {
        // Cached slots need an acknowledged write because their bindings cannot be read back.
        let change = MouseChange.guardedBinding(
          slot: target.slot.id, action: action, shift: target.shift)
        let reading = try await worker.apply([change], to: mouse, expected: expected)
        completeWrite(reading, mouse: mouse)
      }
      try shortcuts.remove(record)
    } catch {
      await recoverWrite(error, mouse: mouse)
      throw error
    }
  }

  private func observeOtherMice(than selected: AttachedMouse) async {
    let token = generation
    for mouse in attached where mouse.id != selected.id {
      let reading = try? await worker.read(mouse)
      guard token == generation else { return }
      if let reading {
        shortcuts.observe(
          fillingCachedBindings(in: reading.state, mouse: mouse), model: mouse.model,
          device: mouse.cacheID)
      } else {
        shortcuts.invalidateObservation(for: mouse.cacheID)
      }
    }
  }

  private func matches(_ target: MouseProfileTarget) -> Bool {
    guard profileTarget == target else {
      alertError = l10n.tr(
        .init(
          "error.targetChanged",
          defaultValue: "Device or onboard profile changed. Operation canceled."))
      return false
    }
    return true
  }

  func resetBindings(target: MouseProfileTarget) {
    guard matches(target), canResetBindings else { return }
    apply(.resetBindings)
  }

  func importProfile(from url: URL, target: MouseProfileTarget) async {
    guard matches(target), canManageProfileFiles else { return }
    do {
      let data = try await readProfile(url)
      guard matches(target), !Task.isCancelled else { return }
      guard canManageProfileFiles, let model, let state else {
        alertError = l10n.tr(
          .init(
            "error.importUnavailable",
            defaultValue: "Cannot import profile right now. Try again later."))
        return
      }
      let changes = try GMPProfile.changes(
        from: data, for: model, current: state, booster: booster)
      write(changes, successNotice: .imported(url.lastPathComponent))
    } catch {
      alertError = error.localizedDescription
    }
  }

  func prepareToQuit(afterWrite reply: @escaping () -> Void) -> NSApplication.TerminateReply {
    guard isWriting else { return .terminateNow }
    if terminationReply == nil { terminationReply = reply }
    return .terminateLater
  }

  func prepareExport() throws -> (data: Data, defaultFilename: String) {
    guard canEdit, !isBusy, let state, let model else {
      throw CocoaError(.fileWriteNoPermission)
    }
    let data = try GMPProfile.encode(state, model: model)
    let filename = "\(model.name) - \((state.profile ?? 0) + 1).gmp1"
    return (data, filename)
  }

  func reportExportSuccess(_ filename: String) {
    showTransientNotice(.exported(filename))
  }

  func reportExportFailure(_ error: Error) {
    alertError = error.localizedDescription
  }

  func showAlertError(_ message: String) {
    alertError = message
  }

  // MARK: - Local Binding Cache

  private static let bindingCachePrefix = "bindings/"

  private static func bindingCacheKeys(in defaults: UserDefaults) -> [String] {
    defaults.dictionaryRepresentation().keys.filter { $0.hasPrefix(bindingCachePrefix) }
  }

  func clearLocalBindingCache() {
    guard !isWriting else { return }
    for key in Self.bindingCacheKeys(in: preferences) {
      preferences.removeObject(forKey: key)
    }
    cachedBindingProfileCount = 0
    if var current = state, let mouse = selection {
      current.shiftBindings = [:]
      for slot in mouse.model.buttonSlots where slot.readGroup == nil {
        current.bindings.removeValue(forKey: slot.id)
      }
      accept(.init(state: current, booster: booster), mouse: mouse)
    }
  }

  private func cacheKey(_ mouse: AttachedMouse, profile: Int) -> String {
    "\(Self.bindingCachePrefix)\(mouse.cacheID)/\(profile)"
  }

  private func storeBindingCache(_ value: MouseState, mouse: AttachedMouse) {
    guard let profile = value.profile else { return }
    let key = cacheKey(mouse, profile: profile)
    var saved = preferences.dictionary(forKey: key) ?? [:]
    for slot in mouse.model.buttonSlots {
      if slot.readGroup == nil, let action = value.bindings[slot.id] {
        saved["normal-\(slot.id)"] = Int(action)
      }
      if let action = value.shiftBindings[slot.id] { saved["shift-\(slot.id)"] = Int(action) }
    }
    if !saved.isEmpty {
      preferences.set(saved, forKey: key)
      cachedBindingProfileCount = Self.bindingCacheKeys(in: preferences).count
    }
  }

  private func accept(_ reading: MouseReading, mouse: AttachedMouse) {
    booster = reading.booster
    let fresh = fillingCachedBindings(in: reading.state, mouse: mouse)
    state = fresh
    shortcuts.observe(fresh, model: mouse.model, device: mouse.cacheID)
  }

  private func fillingCachedBindings(in reading: MouseState, mouse: AttachedMouse) -> MouseState {
    var fresh = reading
    if let profile = fresh.profile ?? (mouse.model.profileCount == 1 ? 0 : nil) {
      let saved = preferences.dictionary(forKey: cacheKey(mouse, profile: profile))
      for slot in mouse.model.buttonSlots {
        if slot.readGroup == nil {
          let address = ShortcutAddress(
            device: mouse.cacheID, profile: profile, slot: slot.id, shift: false)
          if let value = saved?["normal-\(slot.id)"] as? Int {
            fresh.bindings[slot.id] = UInt16(exactly: value)
          } else if let record = shortcuts.record(at: address) {
            fresh.bindings[slot.id] = record.confirmed?.code
          }
        }
        if mouse.model.hasSpeedShift {
          let address = ShortcutAddress(
            device: mouse.cacheID, profile: profile, slot: slot.id, shift: true)
          if let value = saved?["shift-\(slot.id)"] as? Int {
            fresh.shiftBindings[slot.id] = UInt16(exactly: value)
          } else if let record = shortcuts.record(at: address) {
            fresh.shiftBindings[slot.id] = record.confirmed?.code
          }
        }
      }
    }
    return fresh
  }
}
