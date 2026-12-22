import Foundation
import Sparkle

/// The one file that knows Sparkle. It fetches the feed, checks the
/// download's signature against the key in Info.plist, and hands the install
/// to Sparkle's helper, which can replace a sandboxed app where the app itself
/// cannot.
@MainActor
final class SparkleUpdateEngine: NSObject, UpdateEngine {
    var onPending: ((UpdatePolicy.Pending) -> Void)?

    private lazy var controller = SPUStandardUpdaterController(
        startingUpdater: false, updaterDelegate: self, userDriverDelegate: self
    )

    /// Nil unless this build was given a feed. Only `Tools/release.sh` gives
    /// one, so a development, trial or test build never replaces itself.
    static func ifConfigured(bundle: Bundle = .main) -> SparkleUpdateEngine? {
        guard let feed = bundle.object(forInfoDictionaryKey: "SUFeedURL") as? String, !feed.isEmpty else { return nil }
        return SparkleUpdateEngine()
    }

    var lastCheck: Date? { controller.updater.lastUpdateCheckDate }
    var isBusy: Bool { controller.updater.sessionInProgress }

    func start() throws { try controller.updater.start() }
    func checkInBackground() { controller.updater.checkForUpdatesInBackground() }
    func checkNow() { controller.updater.checkForUpdates() }
}

extension SparkleUpdateEngine: SPUUpdaterDelegate {
    /// Downloaded, verified and staged. False leaves the timing to Sparkle:
    /// it installs when the app quits, and nothing here ever makes it quit.
    func updater(
        _ updater: SPUUpdater, willInstallUpdateOnQuit item: SUAppcastItem,
        immediateInstallationBlock immediateInstallHandler: @escaping () -> Void
    ) -> Bool {
        onPending?(.installsOnQuit(version: item.displayVersionString))
        return false
    }
}

// Sparkle calls this on the main thread, but its header does not say so.
extension SparkleUpdateEngine: @preconcurrency SPUStandardUserDriverDelegate {
    var supportsGentleScheduledUpdateReminders: Bool { true }

    /// Never Sparkle's own window for a check nobody asked for.
    func standardUserDriverShouldHandleShowingScheduledUpdate(
        _ update: SUAppcastItem, andInImmediateFocus immediateFocus: Bool
    ) -> Bool { false }

    func standardUserDriverWillHandleShowingUpdate(
        _ handleShowingUpdate: Bool, forUpdate update: SUAppcastItem, state: SPUUserUpdateState
    ) {
        guard !handleShowingUpdate, !state.userInitiated else { return }
        onPending?(.available(version: update.displayVersionString))
    }
}
