import AppKit
import MouseCore
import MouseHID
import Testing

@testable import Sminthos

private actor TestDevices: MouseDeviceService {
  let events = AsyncStream<Void>.makeStream(bufferingPolicy: .bufferingNewest(1))
  var mice: [AttachedMouse]
  var writes = 0
  var discoveries = 0
  var reads = 0
  private var recovery: AsyncStream<Void>?
  private var writeShouldFail = false
  private var readShouldFail = false

  init(_ mice: [AttachedMouse]) { self.mice = mice }

  nonisolated func connectionChanges() -> AsyncStream<Void> { events.stream }

  func discover() -> MouseSearch {
    discoveries += 1
    return MouseSearch(mice: mice, endpointIDs: Set(mice.map(\.registryID)))
  }

  func read(_ mouse: AttachedMouse) async throws -> MouseReading {
    reads += 1
    if readShouldFail { throw CocoaError(.fileReadUnknown) }
    if writeShouldFail, writes > 0, let recovery {
      for await _ in recovery { break }
    }
    var state = MouseState()
    state.profile = 0
    state.bindings = [0: 1]
    return MouseReading(state: state, booster: false)
  }

  func failNextWrite(recoverAfter gate: AsyncStream<Void>) {
    writeShouldFail = true
    recovery = gate
  }

  func setReadFailure(_ shouldFail: Bool) { readShouldFail = shouldFail }

  func apply(_ changes: [MouseChange], to mouse: AttachedMouse, expected: MouseState) throws
    -> MouseReading
  {
    writes += 1
    if writeShouldFail { throw CocoaError(.fileWriteUnknown) }
    return MouseReading(state: expected, booster: false)
  }

  func connect(_ mice: [AttachedMouse]) {
    self.mice = mice
    events.continuation.yield(())
  }
}

@MainActor
private func waitUntil(_ condition: () async -> Bool) async throws {
  let deadline = ContinuousClock.now + .seconds(4)
  while !(await condition()) {
    guard ContinuousClock.now < deadline else {
      throw CocoaError(
        .coderValueNotFound,
        userInfo: [NSLocalizedDescriptionKey: "Timed out waiting for controller state"])
    }
    try await Task.sleep(for: .milliseconds(5))
  }
}

@Suite(.serialized) @MainActor
struct MouseControllerTests {
  private func mouse(_ id: UInt64) throws -> AttachedMouse {
    let model = try #require(MouseCatalog.direct(productID: 0x1b16))
    return AttachedMouse(model: model, registryID: id, cacheID: "test-\(id)")
  }

  private func isolatedDefaults() throws -> (defaults: UserDefaults, suiteName: String) {
    let suiteName = "SminthosTests.\(UUID().uuidString)"
    let defaults = try #require(UserDefaults(suiteName: suiteName))
    return (defaults, suiteName)
  }

  @Test func importAndResetStayWithConfirmedDevice() async throws {
    let previousLanguage = SminthosLocalization.language
    let previousAppearance = NSApplication.shared.appearance
    let (defaults, suiteName) = try isolatedDefaults()
    defer {
      SminthosLocalization.language = previousLanguage
      NSApplication.shared.appearance = previousAppearance
      defaults.removePersistentDomain(forName: suiteName)
    }

    let first = try mouse(101)
    let second = try mouse(102)
    let devices = TestDevices([first, second])
    let started = AsyncStream<Void>.makeStream()
    let resume = AsyncStream<Void>.makeStream()
    let controller = MouseController(
      worker: devices, preferences: defaults,
      readProfile: { _ in
        started.continuation.yield(())
        for await _ in resume.stream { break }
        return Data()
      })
    controller.language = .english
    controller.scan()
    try await waitUntil { controller.canManageProfileFiles }
    let target = try #require(controller.profileTarget)
    let importing = Task {
      await controller.importProfile(from: URL(filePath: "/unused"), target: target)
    }
    for await _ in started.stream { break }
    controller.select(second.id)
    try await waitUntil { controller.canManageProfileFiles }
    #expect(controller.profileTarget?.profile == target.profile)
    #expect(controller.profileTarget?.deviceID != target.deviceID)
    resume.continuation.finish()
    await importing.value
    #expect(controller.alertError?.contains("changed") == true)
    controller.alertError = nil
    controller.resetBindings(target: target)
    #expect(controller.alertError?.contains("changed") == true)
    #expect(await devices.writes == 0)
  }

  @Test func waitsForWriteRecoveryAndRepliesToQuitOnce() async throws {
    let previousLanguage = SminthosLocalization.language
    let previousAppearance = NSApplication.shared.appearance
    let (defaults, suiteName) = try isolatedDefaults()
    defer {
      SminthosLocalization.language = previousLanguage
      NSApplication.shared.appearance = previousAppearance
      defaults.removePersistentDomain(forName: suiteName)
    }

    let devices = TestDevices([try mouse(103)])
    let controller = MouseController(worker: devices, preferences: defaults)
    controller.scan()
    try await waitUntil { controller.canResetBindings }
    let recovery = AsyncStream<Void>.makeStream()
    await devices.failNextWrite(recoverAfter: recovery.stream)
    let target = try #require(controller.profileTarget)
    controller.resetBindings(target: target)
    try await waitUntil { await devices.writes == 1 }
    var replies = 0
    #expect(controller.prepareToQuit { replies += 1 } == .terminateLater)
    #expect(controller.prepareToQuit { replies += 1 } == .terminateLater)
    #expect(replies == 0)
    recovery.continuation.finish()
    try await waitUntil { !controller.isWriting }
    #expect(replies == 1)
    #expect(controller.errorBanner != nil)
    #expect(controller.prepareToQuit { replies += 1 } == .terminateNow)
    #expect(replies == 1)
  }

  @Test func foregroundAndUSBChangesRefreshDiscovery() async throws {
    let previousLanguage = SminthosLocalization.language
    let previousAppearance = NSApplication.shared.appearance
    let (defaults, suiteName) = try isolatedDefaults()
    defer {
      SminthosLocalization.language = previousLanguage
      NSApplication.shared.appearance = previousAppearance
      defaults.removePersistentDomain(forName: suiteName)
    }

    let devices = TestDevices([])
    let controller = MouseController(worker: devices, preferences: defaults)
    controller.language = .english
    devices.events.continuation.yield(())
    let monitor = Task { await controller.monitor(arguments: []) }
    defer { monitor.cancel() }
    try await waitUntil { controller.status.contains("No supported ASUS mouse") }
    #expect(!controller.canEdit)
    let connected = try mouse(104)
    await devices.connect([connected])
    try await waitUntil { controller.canEdit && controller.selectedID == connected.id }
    controller.setActive(false)
    await devices.connect([])
    controller.setActive(true)
    try await waitUntil { controller.state == nil && controller.devices.isEmpty }
    monitor.cancel()
    await monitor.value
  }

  @Test func previewArgumentIsLimitedToDevelopment() async throws {
    let previousLanguage = SminthosLocalization.language
    let previousAppearance = NSApplication.shared.appearance
    let (defaults, suiteName) = try isolatedDefaults()
    defer {
      SminthosLocalization.language = previousLanguage
      NSApplication.shared.appearance = previousAppearance
      defaults.removePersistentDomain(forName: suiteName)
    }

    let devices = TestDevices([])
    let controller = MouseController(worker: devices, preferences: defaults)
    controller.language = .english
    devices.events.continuation.yield(())
    let monitor = Task { await controller.monitor(arguments: ["Sminthos", "--preview"]) }
    defer { monitor.cancel() }
    #if DEBUG
      await monitor.value
      #expect(controller.isDevelopmentPreview && controller.state != nil)
      #expect(!controller.canEdit)
      controller.scan()
      controller.apply(.profile(0))
      #expect(await devices.discoveries == 0)
      #expect(await devices.writes == 0)
    #else
      try await waitUntil { controller.status.contains("No supported ASUS mouse") }
      #expect(!controller.isDevelopmentPreview && controller.state == nil)
      #expect(await devices.discoveries > 0)
    #endif
  }

  @Test func deviceMenuContainsOnlyHardwareActionsInAnEmptyOrPreviewWindow() async throws {
    let app = NSApplication.shared
    let l10n = AppL10n(language: SminthosLocalization.language)
    let deviceMenuTitle = l10n.tr(.init("menu.device", defaultValue: "Device"))
    let scanTitle = l10n.tr(.init("action.scanDevices", defaultValue: "Scan Devices"))
    let readTitle = l10n.tr(.init("action.readSettings", defaultValue: "Read Mouse Settings"))
    let previewSubtitle = l10n.tr(
      .init("connection.preview", defaultValue: "Read-Only Development Preview"))

    try await waitUntil { app.mainMenu?.item(withTitle: deviceMenuTitle)?.submenu != nil }
    let menu = try #require(app.mainMenu?.item(withTitle: deviceMenuTitle)?.submenu)
    menu.update()
    let scan = try #require(menu.item(withTitle: scanTitle))
    let read = try #require(menu.item(withTitle: readTitle))
    #expect(scan.keyEquivalent.lowercased() == "r")
    #expect(scan.keyEquivalentModifierMask.contains([.command, .shift]))
    #expect(read.keyEquivalent.lowercased() == "r")
    #expect(read.keyEquivalentModifierMask.contains(.command))
    #expect(!read.keyEquivalentModifierMask.contains(.shift))
    #expect(menu.item(withTitle: "预览 ROG Keris II Ace") == nil)
    #expect(menu.item(withTitle: "返回设备") == nil)
    #if DEBUG
      if CommandLine.arguments.contains("--preview") {
        try await waitUntil { app.windows.contains { $0.subtitle.contains(previewSubtitle) } }
      }
    #endif
  }

  @Test func retryReadsSelectedMouseWithoutScanningAndKeepsFailureDiagnostics() async throws {
    let previousLanguage = SminthosLocalization.language
    let previousAppearance = NSApplication.shared.appearance
    let (defaults, suiteName) = try isolatedDefaults()
    defer {
      SminthosLocalization.language = previousLanguage
      NSApplication.shared.appearance = previousAppearance
      defaults.removePersistentDomain(forName: suiteName)
    }

    let connected = try mouse(105)
    let devices = TestDevices([connected])
    let controller = MouseController(worker: devices, preferences: defaults)
    #expect(controller.canScanDevices && !controller.canReadDevice)
    controller.refresh()
    #expect(!controller.isBusy)
    #expect(await devices.discoveries == 0)

    await devices.setReadFailure(true)
    controller.scan()
    try await waitUntil { controller.hasReadFailure && !controller.isBusy }
    #expect(controller.state == nil)
    #expect(controller.canReadDevice)
    #expect(controller.diagnosticReport.contains(controller.status))
    #expect(controller.diagnosticReport.contains(connected.model.name))

    await devices.setReadFailure(false)
    controller.refresh()
    try await waitUntil { controller.state != nil && !controller.isBusy }
    #expect(await devices.discoveries == 1)
    #expect(await devices.reads == 2)
    #expect(!controller.hasReadFailure)
    #expect(controller.diagnosticItems.isEmpty)
  }

  @Test func preferencesPersistAppearanceLanguageAndClearBindingCache() async throws {
    let previousLanguage = SminthosLocalization.language
    let previousAppearance = NSApplication.shared.appearance
    let (defaults, suiteName) = try isolatedDefaults()
    defer {
      SminthosLocalization.language = previousLanguage
      NSApplication.shared.appearance = previousAppearance
      defaults.removePersistentDomain(forName: suiteName)
    }

    defaults.set(["shift-0": 0x01F0], forKey: "bindings/test-cache/0")
    defaults.set(["normal-8": 0x01D0], forKey: "bindings/test-cache/1")

    let devices = TestDevices([])
    let controller = MouseController(worker: devices, preferences: defaults)
    #expect(controller.cachedBindingProfileCount == 2)

    controller.appearance = .dark
    #expect(defaults.string(forKey: "appearanceMode") == "dark")
    #expect(NSApplication.shared.appearance?.name == .darkAqua)

    controller.language = .english
    #expect(defaults.string(forKey: "appLanguage") == "en")
    #expect(SminthosLocalization.language == .english)
    #expect(controller.status == "Looking for mouse…")

    controller.language = .zhHans
    #expect(defaults.string(forKey: "appLanguage") == "zh-Hans")
    #expect(SminthosLocalization.language == .zhHans)
    #expect(controller.status == "正在查找鼠标…")

    controller.clearLocalBindingCache()
    #expect(controller.cachedBindingProfileCount == 0)
    #expect(defaults.dictionary(forKey: "bindings/test-cache/0") == nil)
    #expect(defaults.dictionary(forKey: "bindings/test-cache/1") == nil)
    #expect(defaults.string(forKey: "appearanceMode") == "dark")
    #expect(defaults.string(forKey: "appLanguage") == "zh-Hans")

    let reloaded = MouseController(worker: devices, preferences: defaults)
    #expect(reloaded.appearance == .dark)
    #expect(reloaded.language == .zhHans)
    #expect(reloaded.cachedBindingProfileCount == 0)
  }

  @Test func readsOnlyBoundedProfileFiles() async throws {
    let directory = FileManager.default.temporaryDirectory.appending(path: UUID().uuidString)
    try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: false)
    defer { try? FileManager.default.removeItem(at: directory) }
    let url = directory.appending(path: "input.gmp1")
    let bytes = Data("GMP1".utf8)
    try bytes.write(to: url)
    #expect(try await ProfileFileReader.read(url) == bytes)
    let link = directory.appending(path: "linked.gmp1")
    try FileManager.default.createSymbolicLink(at: link, withDestinationURL: url)
    #expect(try await ProfileFileReader.read(link) == bytes)
    await #expect(throws: CocoaError.self) { try await ProfileFileReader.read(directory) }
    try Data(repeating: 0, count: 4097).write(to: url)
    await #expect(throws: CocoaError.self) { try await ProfileFileReader.read(url) }
  }
}
