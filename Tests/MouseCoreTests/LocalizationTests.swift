import Foundation
import XCTest

@testable import MouseCore
@testable import MouseHID

final class LocalizationTests: XCTestCase {
  func testCoreAndHIDLocalizationSwitchesBetweenEnglishAndChinese() throws {
    let previous = SminthosLocalization.language
    defer { SminthosLocalization.language = previous }

    let model = try XCTUnwrap(MouseCatalog.direct(productID: 0x1B16))
    let reports = try HIDInputReports(capacity: 64)

    SminthosLocalization.language = .english
    XCTAssertEqual(
      MouseProtocolError.asleep.errorDescription,
      "Receiver is connected, but the mouse may be asleep or powered off.")
    XCTAssertEqual(model.buttonSlots.first?.name, "Left Button")
    XCTAssertEqual(model.bindingGroups.map(\.id), ["mouse", "media", "keyboard"])
    XCTAssertEqual(model.bindingGroups.map(\.name), ["Mouse", "Media", "Keyboard"])
    XCTAssertEqual(model.bindingName(for: 0x01F0), "Left Click")
    XCTAssertThrowsError(
      try reports.waitForReply(to: [1, 0xA0, 0], matching: 3) { _ in .timedOut }
    ) { error in
      XCTAssertTrue(error.localizedDescription.contains("did not respond to command A0 00"))
    }

    SminthosLocalization.language = .zhHans
    XCTAssertEqual(
      MouseProtocolError.asleep.errorDescription,
      "接收器已连接，鼠标可能正在休眠或已经关机。")
    XCTAssertEqual(model.buttonSlots.first?.name, "左键")
    XCTAssertEqual(model.bindingGroups.map(\.id), ["mouse", "media", "keyboard"])
    XCTAssertEqual(model.bindingGroups.map(\.name), ["鼠标", "多媒体", "键盘"])
    XCTAssertEqual(model.bindingName(for: 0x01F0), "左键单击")
    XCTAssertThrowsError(
      try reports.waitForReply(to: [1, 0xA0, 0], matching: 3) { _ in .timedOut }
    ) { error in
      XCTAssertTrue(error.localizedDescription.contains("设备未响应命令 A0 00"))
    }
  }

  func testAppLanguagePreservesRegionalLocaleSettings() {
    var components = Locale.Components(identifier: "en_GB")
    components.hourCycle = .zeroToTwentyThree
    components.firstDayOfWeek = .monday
    components.calendar = .gregorian
    components.numberingSystem = .init("latn")
    let regionalLocale = Locale(components: components)

    for language in [AppLanguage.zhHans, .english] {
      let locale = language.locale(overriding: regionalLocale)
      XCTAssertEqual(locale.region, regionalLocale.region)
      XCTAssertEqual(locale.hourCycle, regionalLocale.hourCycle)
      XCTAssertEqual(locale.firstDayOfWeek, regionalLocale.firstDayOfWeek)
      XCTAssertEqual(locale.calendar.identifier, regionalLocale.calendar.identifier)
      XCTAssertEqual(locale.numberingSystem, regionalLocale.numberingSystem)
    }
    XCTAssertEqual(
      AppLanguage.zhHans.locale(overriding: regionalLocale).language.languageCode, .chinese)
    XCTAssertEqual(
      AppLanguage.english.locale(overriding: regionalLocale).language.languageCode, .english)
  }

  func testCoreAndHIDStringTablesMatchKeysAndPlaceholders() throws {
    let packageRoot = URL(filePath: #filePath)
      .deletingLastPathComponent()
      .deletingLastPathComponent()
      .deletingLastPathComponent()

    for module in ["MouseCore", "MouseHID"] {
      let resources = packageRoot.appending(path: "Sources/\(module)/Resources")
      let enURL = resources.appending(path: "en.lproj/Localizable.strings")
      let zhURL = resources.appending(path: "zh-Hans.lproj/Localizable.strings")

      let enDict = try XCTUnwrap(NSDictionary(contentsOf: enURL) as? [String: String])
      let zhDict = try XCTUnwrap(NSDictionary(contentsOf: zhURL) as? [String: String])

      XCTAssertEqual(Set(enDict.keys), Set(zhDict.keys), "Key mismatch in \(module)")

      for (key, enValue) in enDict {
        let zhValue = try XCTUnwrap(zhDict[key])
        XCTAssertEqual(
          placeholders(in: enValue),
          placeholders(in: zhValue),
          "Placeholder mismatch for \(module)/\(key)")
      }
    }
  }

  private func placeholders(in value: String) -> [String] {
    let pattern = /%(?:\d+\$)?(?:ll|l)?[@dDuUxXfFsS%]/
    return value.matches(of: pattern).map { String($0.0) }
  }
}
