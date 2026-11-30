import Foundation
import OSLog
import Observation
import Sparkle

@MainActor
@Observable
final class AppUpdater: NSObject {
  enum Status: Equatable {
    case unavailable, idle, checking
    case downloading(received: UInt64, expected: UInt64?)
    case verifying, installing
    case failed(Failure)
  }

  enum Failure: Equatable {
    case configuration, check, incompatible, verification, location, installation
  }

  enum Availability: Equatable {
    case upToDate
    case downloadable(String)
    case announcement(version: String, url: URL?)
  }

  private(set) var status = Status.unavailable
  private(set) var availability: Availability?
  private(set) var automaticallyChecks = false
  private(set) var sessionInProgress = false
  private(set) var canCancelDownload = false
  private(set) var canRetryQuit = false

  var isConfigured: Bool { status != .unavailable && status != .failed(.configuration) }
  var canCheck: Bool { isConfigured && !sessionInProgress }

  // Sparkle retains its user driver. The application delegate owns the updater itself.
  @ObservationIgnored private weak var updater: SPUUpdater?
  @ObservationIgnored private var sessionObservation: NSKeyValueObservation?
  @ObservationIgnored private var requestedVersion: String?
  @ObservationIgnored private var cancelDownload: (() -> Void)?
  @ObservationIgnored private var retryTermination: (() -> Void)?

  private static let logger = Logger(
    subsystem: "org.ghelpermouselab.app", category: "Updates")

  func start() -> SPUUpdater? {
    let updater = SPUUpdater(
      hostBundle: .main, applicationBundle: .main, userDriver: self, delegate: self)
    do {
      try updater.start()
    } catch {
      Self.logger.error("Could not start the updater: \(error.localizedDescription)")
      status = .failed(.configuration)
      return nil
    }

    self.updater = updater
    automaticallyChecks = updater.automaticallyChecksForUpdates
    status = .idle
    sessionObservation = updater.observe(\.sessionInProgress, options: [.initial, .new]) {
      [weak self] _, change in
      // Sparkle changes its session state on the main thread.
      let inProgress = change.newValue ?? false
      MainActor.assumeIsolated { self?.sessionInProgress = inProgress }
    }

    if automaticallyChecks {
      updater.checkForUpdatesInBackground()
    }
    return updater
  }

  func setAutomaticallyChecks(_ enabled: Bool) {
    guard let updater else { return }
    updater.automaticallyChecksForUpdates = enabled
    automaticallyChecks = updater.automaticallyChecksForUpdates
  }

  func check(installing version: String? = nil) {
    guard let updater, canCheck, !updater.sessionInProgress, updater.canCheckForUpdates else {
      return
    }
    if let version, availability != .downloadable(version) { return }
    requestedVersion = version
    status = .checking
    updater.checkForUpdates()
  }

  func cancel() {
    guard canCancelDownload else { return }
    canCancelDownload = false
    cancelDownload?()
    cancelDownload = nil
  }

  func retryQuit() {
    guard canRetryQuit else { return }
    canRetryQuit = false
    retryTermination?()
  }

  func updateChoice(
    for result: Availability, userInitiated: Bool, stage: SPUUserUpdateStage
  ) -> SPUUserUpdateChoice {
    availability = result
    // End discovery sessions promptly so Sparkle can schedule the next check.
    guard userInitiated, let requestedVersion, result == .downloadable(requestedVersion) else {
      return .dismiss
    }
    status = stage == .installing ? .installing : .downloading(received: 0, expected: nil)
    return .install
  }

  private func finish(with error: Error?) {
    let hadInstallRequest = requestedVersion != nil
    requestedVersion = nil
    cancelDownload = nil
    canCancelDownload = false
    retryTermination = nil
    canRetryQuit = false

    guard let error = error as NSError? else {
      status = .idle
      return
    }
    Self.logger.info("Update session ended: \(error.localizedDescription)")
    let code = error.domain == SUSparkleErrorDomain ? Int32(exactly: error.code) : nil
    switch code.flatMap(SUError.init(rawValue:)) {
    case .noUpdateError:
      availability = nil
      let reason = (error.userInfo[SPUNoUpdateFoundReasonKey] as? NSNumber)
        .flatMap { SPUNoUpdateFoundReason(rawValue: $0.int32Value) }
      switch reason {
      case .onLatestVersion, .onNewerThanLatestVersion:
        availability = .upToDate
        status = .idle
      case .systemIsTooOld, .systemIsTooNew, .hardwareDoesNotSupportARM64:
        status = .failed(.incompatible)
      default:
        status = .failed(.check)
      }
    case .installationCanceledError, .installationAuthorizeLaterError:
      status = .idle
    case .runningFromDiskImageError, .runningTranslocated, .installationWriteNoPermissionError:
      status = .failed(.location)
    case .appcastParseError, .signatureError, .validationError, .notValidUpdateError:
      status = .failed(.verification)
    default:
      status = .failed(hadInstallRequest ? .installation : .check)
    }
  }
}

extension AppUpdater: SPUUpdaterDelegate, SPUUserDriver {
  func updater(
    _ updater: SPUUpdater, didFinishUpdateCycleFor updateCheck: SPUUpdateCheck, error: Error?
  ) {
    finish(with: error)
  }

  func updater(_ updater: SPUUpdater, shouldDownloadReleaseNotesForUpdate update: SUAppcastItem)
    -> Bool
  {
    false
  }

  func show(
    _ request: SPUUpdatePermissionRequest, reply: @escaping (SUUpdatePermissionResponse) -> Void
  ) {
    reply(
      SUUpdatePermissionResponse(
        automaticUpdateChecks: automaticallyChecks, sendSystemProfile: false))
  }

  func showUserInitiatedUpdateCheck(cancellation: @escaping () -> Void) {
    status = .checking
  }

  func showUpdateFound(
    with item: SUAppcastItem, state: SPUUserUpdateState,
    reply: @escaping (SPUUserUpdateChoice) -> Void
  ) {
    let result: Availability =
      item.isInformationOnlyUpdate
      ? .announcement(version: item.displayVersionString, url: item.infoURL)
      : .downloadable(item.versionString)
    reply(updateChoice(for: result, userInitiated: state.userInitiated, stage: state.stage))
  }

  func showUpdateReleaseNotes(with downloadData: SPUDownloadData) {}
  func showUpdateReleaseNotesFailedToDownloadWithError(_ error: Error) {}

  func showUpdateNotFoundWithError(_ error: Error, acknowledgement: @escaping () -> Void) {
    acknowledgement()
  }

  func showUpdaterError(_ error: Error, acknowledgement: @escaping () -> Void) {
    acknowledgement()
  }

  func showDownloadInitiated(cancellation: @escaping () -> Void) {
    cancelDownload = cancellation
    canCancelDownload = true
    status = .downloading(received: 0, expected: nil)
  }

  func showDownloadDidReceiveExpectedContentLength(_ expectedContentLength: UInt64) {
    guard case .downloading(let received, _) = status else { return }
    status = .downloading(
      received: received, expected: expectedContentLength > 0 ? expectedContentLength : nil)
  }

  func showDownloadDidReceiveData(ofLength length: UInt64) {
    guard case .downloading(let received, let expected) = status else { return }
    status = .downloading(received: received + length, expected: expected)
  }

  func showDownloadDidStartExtractingUpdate() {
    cancelDownload = nil
    canCancelDownload = false
    status = .verifying
  }

  func showExtractionReceivedProgress(_ progress: Double) {}

  func showReady(toInstallAndRelaunch reply: @escaping (SPUUserUpdateChoice) -> Void) {
    guard requestedVersion != nil else {
      reply(.skip)
      return
    }
    status = .installing
    reply(.install)
  }

  func showInstallingUpdate(
    withApplicationTerminated applicationTerminated: Bool,
    retryTerminatingApplication: @escaping () -> Void
  ) {
    status = .installing
    retryTermination = applicationTerminated ? nil : retryTerminatingApplication
    canRetryQuit = !applicationTerminated
  }

  func showUpdateInstalledAndRelaunched(_ relaunched: Bool, acknowledgement: @escaping () -> Void) {
    availability = nil
    acknowledgement()
  }

  func dismissUpdateInstallation() {}
}
