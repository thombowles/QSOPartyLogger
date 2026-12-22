import Foundation
import Observation
import os

/// What `AppUpdater` needs from whatever fetches and installs an update.
/// `SparkleUpdateEngine` in the app; a fake in the tests, which never touch
/// the network (Article 5).
@MainActor
protocol UpdateEngine: AnyObject {
    var lastCheck: Date? { get }
    var isBusy: Bool { get }
    var onPending: ((UpdatePolicy.Pending) -> Void)? { get set }
    func start() throws
    /// Silent, whatever it finds.
    func checkInBackground()
    /// The operator asked: this one may open a window.
    func checkNow()
}

/// Keeps the app up to date without ever interrupting it: a check a day while
/// nobody is operating, a download in the background, and the install when
/// the operator quits. The only thing that opens a window is the operator
/// choosing Check for Updates….
///
/// The schedule is kept here rather than by the engine because Sparkle stamps
/// a refused check as a check made: turned away during a contest, it would
/// not look again for another day.
@MainActor
@Observable
final class AppUpdater {
    static let shared = AppUpdater(engine: SparkleUpdateEngine.ifConfigured(), isOperating: { AppUpdater.operatingNow($0) })

    private(set) var pending: UpdatePolicy.Pending?
    private(set) var isOperating = false

    /// The one line the log window shows, and nothing while operating.
    var notice: String? { isOperating ? nil : pending?.notice }
    /// False in every build the release script did not make.
    var isAvailable: Bool { engine != nil }

    @ObservationIgnored private let engine: (any UpdateEngine)?
    @ObservationIgnored private let operating: @MainActor (Date) -> Bool
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var started = false
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private let log = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "updates")

    init(engine: (any UpdateEngine)?, isOperating: @escaping @MainActor (Date) -> Bool, now: @escaping () -> Date = Date.init) {
        self.engine = engine
        self.operating = isOperating
        self.now = now
    }

    /// From each log window as it appears; the first one counts. The first
    /// look is a minute later, once every restored log is open and the radio
    /// has had time to connect.
    func start() {
        guard startEngine(), clock == nil else { return }
        clock = Task { [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard let self else { return }
                self.tick()
            }
        }
    }

    func tick() {
        guard started, let engine else { return }
        let date = now()
        let operatingNow = operating(date)
        if operatingNow != isOperating { isOperating = operatingNow }
        guard !engine.isBusy,
              UpdatePolicy.shouldCheck(lastCheck: engine.lastCheck, now: date, isOperating: isOperating, pending: pending)
        else { return }
        log.notice("checking for an update")
        engine.checkInBackground()
    }

    func checkNow() {
        guard startEngine() else { return }
        engine?.checkNow()
    }

    private func startEngine() -> Bool {
        guard let engine else { return false }
        guard !started else { return true }
        engine.onPending = { [weak self] in self?.pending = $0 }
        do {
            try engine.start()
            started = true
        } catch {
            log.error("the updater did not start: \(error.localizedDescription, privacy: .public)")
        }
        return started
    }

    private static func operatingNow(_ date: Date) -> Bool {
        UpdatePolicy.isOperating(
            radioConnected: RadioController.shared.isConnected,
            logs: LogLinker.shared.openDocuments.map { document in
                UpdatePolicy.OpenLog(
                    windows: ContestCatalog.contest(id: document.log.partyID)?.scheduleWindows(around: date) ?? [],
                    lastContact: document.log.qsos.map(\.timestampUTC).max()
                )
            },
            now: date
        )
    }
}
