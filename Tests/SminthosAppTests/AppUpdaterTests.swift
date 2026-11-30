import Foundation
import Sparkle
import Testing

@testable import Sminthos

@MainActor
struct AppUpdaterTests {
  let model = AppUpdater()

  private var engine: SPUUpdater {
    SPUUpdater(
      hostBundle: .main, applicationBundle: .main, userDriver: model, delegate: model)
  }

  @Test func backgroundDiscoveryReplacesUpToDateResult() {
    let engine = self.engine
    let noUpdate = NSError(
      domain: SUSparkleErrorDomain, code: Int(SUError.noUpdateError.rawValue),
      userInfo: [SPUNoUpdateFoundReasonKey: SPUNoUpdateFoundReason.onLatestVersion.rawValue])
    model.updater(engine, didFinishUpdateCycleFor: .updates, error: noUpdate)
    #expect(model.availability == .upToDate)

    let choice = model.updateChoice(
      for: .downloadable("2.0"), userInitiated: false, stage: .notDownloaded)
    model.updater(engine, didFinishUpdateCycleFor: .updatesInBackground, error: nil)
    #expect(choice == .dismiss)
    #expect(model.availability == .downloadable("2.0"))
    #expect(model.status == .idle)
  }

  @Test func informationOnlyUpdateReplacesDownloadAndKeepsItsLink() throws {
    let url = try #require(URL(string: "https://example.com/releases/2.0"))
    let notice = AppUpdater.Availability.announcement(version: "2.0", url: url)
    _ = model.updateChoice(for: .downloadable("2.0"), userInitiated: false, stage: .notDownloaded)
    model.showUserInitiatedUpdateCheck(cancellation: {})
    let choice = model.updateChoice(for: notice, userInitiated: true, stage: .notDownloaded)
    model.updater(engine, didFinishUpdateCycleFor: .updates, error: nil)
    #expect(choice == .dismiss)
    #expect(model.availability == notice)
    #expect(model.status == .idle)
  }
}
