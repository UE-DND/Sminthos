import Foundation
import MouseCore
import Testing
import UniformTypeIdentifiers

@testable import Sminthos

struct SettingsTests {
  private let red = MouseRGB(r: 255, g: 0, b: 0)
  private let blue = MouseRGB(r: 0, g: 0, b: 255)

  @Test @MainActor func pickingTheOriginalColorCancelsThePendingWrite() async throws {
    let model = try #require(MouseCatalog.direct(productID: 0x1B16))
    var state = MouseState()
    state.lighting[0] = MouseLighting(mode: 0, brightness: 40, color: red)
    let setting = MouseColorSetting.lighting(zone: 0, mode: 0)
    let latest = red
    var changes: [MouseChange] = []
    for picked in [blue, red] {
      await SettingColorRow.submitAfterDebounce(
        delay: .zero,
        whileCurrent: { picked == latest },
        submit: {
          if let change = setting.change(to: picked, model: model, state: state) {
            changes.append(change)
          }
          return .finished
        })
    }
    #expect(changes.isEmpty)
  }

  @Test(arguments: [false, true]) @MainActor
  func colorSelectionDuringAWriteUsesTheLatestReadbackUnlessCancelled(leaveView: Bool) async throws
  {
    let model = try #require(MouseCatalog.direct(productID: 0x1B16))
    let setting = MouseColorSetting.lighting(zone: 0, mode: 0)
    var state = MouseState()
    var light = MouseLighting(mode: 0, brightness: 40, color: red)
    state.lighting[0] = light
    var busy = true
    var changes: [MouseChange] = []
    let waiting = AsyncStream<Void>.makeStream()
    let activity = AsyncStream<Void>.makeStream()
    let task = Task { @MainActor in
      await SettingColorRow.submitAfterDebounce(
        delay: .zero,
        whileCurrent: { true },
        submit: {
          if busy {
            waiting.continuation.finish()
            return .waitingForDevice(activity.stream)
          }
          if let change = setting.change(to: red, model: model, state: state) {
            changes.append(change)
          }
          return .finished
        })
    }
    for await _ in waiting.stream {}
    if leaveView { task.cancel() }
    light.color = blue
    state.lighting[0] = light
    busy = false
    activity.continuation.finish()
    await task.value
    light.color = red
    #expect(changes == (leaveView ? [] : [.lighting(zone: 0, setting: light)]))
  }

  @Test func delayedDPIColorUsesTheLatestSensitivityAndStage() throws {
    let model = try #require(MouseCatalog.direct(productID: 0x1B16))
    var state = MouseState()
    state.dpiStage = 1
    state.dpi = [1: 800]
    state.dpiY = state.dpi
    state.dpiColors = [1: red]
    let selection = MouseColorSetting.dpi(stage: 1)
    state.dpi[1] = 1600
    state.dpiY[1] = 1600
    #expect(
      selection.change(to: blue, model: model, state: state)
        == .dpi(stage: 1, value: 1600, color: blue))
    state.dpiStage = 2
    #expect(selection.change(to: blue, model: model, state: state) == nil)
  }

  @Test func delayedDPIColorRequiresUsableZoneModeAxesAndOldColor() throws {
    let model = try #require(
      MouseCatalog.direct(productID: 0x1AD0, productName: "ROG HARPE II ACE"))
    var state = MouseState()
    state.dpiCount = 2
    state.dpiStage = 1
    state.dpi = [1: 800]
    state.dpiY = state.dpi
    state.dpiColors = [1: red]
    let selection = MouseColorSetting.dpi(stage: 1)

    #expect(selection.change(to: blue, model: model, state: state) == nil)
    state.zoneMode = true
    #expect(selection.change(to: blue, model: model, state: state) == nil)
    state.zoneMode = false
    #expect(
      selection.change(to: blue, model: model, state: state)
        == .dpi(stage: 1, value: 800, color: blue))

    state.dpiY[1] = 1600
    #expect(selection.change(to: blue, model: model, state: state) == nil)
    state.dpiY = state.dpi
    state.dpiColors[1] = nil
    #expect(selection.change(to: blue, model: model, state: state) == nil)
  }

  @Test func delayedLightingColorPreservesBrightnessAndChecksMode() throws {
    let model = try #require(MouseCatalog.direct(productID: 0x1B16))
    var state = MouseState()
    var light = MouseLighting(mode: 0, brightness: 40, color: red)
    state.lighting[0] = light
    let selection = MouseColorSetting.lighting(zone: 3, mode: 0)
    state.lighting[0]?.brightness = 70
    light.brightness = 70
    light.color = blue
    #expect(
      selection.change(to: blue, model: model, state: state) == .lighting(zone: 3, setting: light))
    state.lighting[0]?.mode = 1
    #expect(selection.change(to: blue, model: model, state: state) == nil)
  }

  @Test func profileDocumentRequiresARegularFile() throws {
    let bytes = Data([0x47, 0x4D, 0x50, 0x31])
    let document = try GMPProfileDocument(reading: FileWrapper(regularFileWithContents: bytes))
    #expect(document.data == bytes)
    let directory = FileWrapper(directoryWithFileWrappers: [:])
    #expect(throws: CocoaError(.fileReadCorruptFile)) { try GMPProfileDocument(reading: directory) }
  }

  @Test func profileDocumentUsesDeclaredImportedFileType() throws {
    let declarations = try #require(
      Bundle.main.object(forInfoDictionaryKey: "UTImportedTypeDeclarations") as? [[String: Any]])
    let declaration = try #require(
      declarations.first { ($0["UTTypeIdentifier"] as? String) == UTType.gmp1.identifier })
    let tags = try #require(declaration["UTTypeTagSpecification"] as? [String: [String]])
    #expect(tags["public.filename-extension"] == ["gmp1"])
    #expect(GMPProfileDocument.readableContentTypes == [.gmp1])
  }

  @Test func appLocalizationSwitchesBetweenEnglishAndChinese() {
    let en = AppL10n(language: .english)
    let zh = AppL10n(language: .zhHans)

    #expect(en.tr(.init("settings.tab.general", defaultValue: "General")) == "General")
    #expect(zh.tr(.init("settings.tab.general", defaultValue: "General")) == "通用")
    #expect(
      BatteryAppearance.statusDescription(level: 15, charging: false, using: en)
        == "Low Battery")
    #expect(
      BatteryAppearance.statusDescription(level: 15, charging: false, using: zh)
        == "电量偏低")
  }

  @Test func performanceFooterDistinguishesUnknownAndEnabledZoneModeInBothLanguages() {
    let en = AppL10n(language: .english)
    let zh = AppL10n(language: .zhHans)
    #expect(
      StandardPerformanceRestriction.zoneModeUnread.explanation(using: en).contains("Refresh"))
    #expect(StandardPerformanceRestriction.zoneModeUnread.explanation(using: zh).contains("刷新"))
    #expect(
      StandardPerformanceRestriction.zoneModeEnabled.explanation(using: en).contains("active"))
    #expect(StandardPerformanceRestriction.zoneModeEnabled.explanation(using: zh).contains("已启用"))
  }
}
