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

/// Keeps the app up to date without ever interrupting it: a check when the app
/// opens and once a day after that while nobody is operating, a download in
/// the background, and the install when the operator quits. The only thing that opens a window is the operator
/// choosing Check for Updates….
///
/// The schedule is kept here rather than by the engine because Sparkle stamps
/// a refused check as a check made: turned away during a contest, it would
/// not look again for another day.
@MainActor
@Observable
final class AppUpdater {
    static let shared = AppUpdater(
        engine: SparkleUpdateEngine.ifConfigured(),
        isOperating: { AppUpdater.operating($0, radioConnected: RadioController.shared.isConnected) },
        isContesting: { AppUpdater.operating($0, radioConnected: false) }
    )

    private(set) var pending: UpdatePolicy.Pending?
    private(set) var isOperating = false

    /// The one line the log window shows, and nothing while operating.
    var notice: String? { isOperating ? nil : pending?.notice }
    /// False in every build the release script did not make.
    var isAvailable: Bool { engine != nil }

    @ObservationIgnored private let engine: (any UpdateEngine)?
    @ObservationIgnored private let operating: @MainActor (Date) -> Bool
    @ObservationIgnored private let contesting: @MainActor (Date) -> Bool
    @ObservationIgnored private let now: () -> Date
    @ObservationIgnored private var started = false
    /// Until a check has gone out since the app opened, by itself or asked for.
    @ObservationIgnored private var startupCheckDue = true
    @ObservationIgnored private var clock: Task<Void, Never>?
    @ObservationIgnored private let log = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "updates")

    init(
        engine: (any UpdateEngine)?,
        isOperating: @escaping @MainActor (Date) -> Bool,
        isContesting: @escaping @MainActor (Date) -> Bool,
        now: @escaping () -> Date = Date.init
    ) {
        self.engine = engine
        self.operating = isOperating
        self.contesting = isContesting
        self.now = now
    }

    /// As the app opens; the first call counts. The first look is ten seconds
    /// later, once every restored log is open to say whether its contest is
    /// running.
    func start() {
        guard startEngine(), clock == nil else { return }
        clock = Task { [weak self] in
            try? await Task.sleep(for: .seconds(10))
            self?.startupTick()
            while !Task.isCancelled {
                try? await Task.sleep(for: .seconds(60))
                guard let self else { return }
                self.tick()
            }
        }
    }

    /// The look as the app opens. A connected radio does not hold this one: a
    /// log window connects it by itself, so it says nothing yet about anyone
    /// operating — and held by it, an app whose radio stays connected until it
    /// quits would never look at all. A running contest or a recent contact in
    /// an open log still holds it, and then `tick` sends it when that is over.
    func startupTick() { look(isHeld: contesting) }

    func tick() { look(isHeld: operating) }

    private func look(isHeld: @MainActor (Date) -> Bool) {
        guard started, let engine else { return }
        let date = now()
        let operatingNow = operating(date)
        if operatingNow != isOperating { isOperating = operatingNow }
        guard !engine.isBusy,
              UpdatePolicy.shouldCheck(
                  lastCheck: engine.lastCheck, now: date, isOperating: isHeld(date),
                  pending: pending, startupCheckDue: startupCheckDue
              )
        else { return }
        startupCheckDue = false
        log.notice("checking for an update")
        engine.checkInBackground()
    }

    func checkNow() {
        guard startEngine() else { return }
        startupCheckDue = false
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

    private static func operating(_ date: Date, radioConnected: Bool) -> Bool {
        UpdatePolicy.isOperating(
            radioConnected: radioConnected,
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
