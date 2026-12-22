import Foundation

/// What the score card says about a contest's operating-time limit: hours
/// used, hours left, breaks taken, and whether the break under way counts yet.
///
/// The arithmetic is `OperatingTime`'s own, so the card and the score cannot
/// disagree. While the contest is being worked it is asked about the log plus
/// a contact made *now*, which is the question the operator has: if I work
/// this station, does it count? So the time used runs on through a pause, and
/// drops back once the pause is long enough to be off time.
struct OperatingHours: Equatable, Sendable {

    /// The limit of the contest a log is in, and when that contest runs.
    struct Limit: Equatable, Sendable {
        let rule: OperatingTimeRule
        let windows: [PartyDefinition.ScheduleWindow]

        /// Nil for a contest with no limit.
        init?(party: PartyDefinition?, standalone: ContestDefinition?) {
            guard let rule = party == nil ? standalone?.operatingTime : party?.operatingTime else { return nil }
            self.rule = rule
            self.windows = (party == nil ? standalone?.schedule : party?.schedule) ?? []
        }

        init(rule: OperatingTimeRule, windows: [PartyDefinition.ScheduleWindow] = []) {
            self.rule = rule
            self.windows = windows
        }
    }

    enum Status: Equatable, Sendable {
        /// Nothing to add: working, not started, or a log that is over.
        case none
        /// A pause that is not off time yet; a contact at or after this
        /// minute would make it so.
        case breakCounts(from: Date)
        /// Off time, this many whole minutes so far.
        case onBreak(minutes: Int)
        /// Every credited break has been taken, so this pause is time used.
        case noBreaksLeft
        /// A contact now would earn nothing.
        case limitReached
    }

    let usedMinutes: Int
    let leftMinutes: Int
    let breaksTaken: Int
    let breaksAllowed: Int?
    let status: Status

    /// A pause shorter than this is a slow band, not a break.
    static let pauseWorthNaming = 5
    /// From here the time left is drawn as a warning.
    static let lowMinutes = 60
    /// A log outside every contest window (practice) stops running after this
    /// long without a contact.
    static let practiceIdle: TimeInterval = 12 * 3600

    var isLow: Bool { leftMinutes <= Self.lowMinutes }

    /// Nil where the limit is not this entrant's (a multi-operator entry in a
    /// contest that limits single operators).
    static func reading(log: ContestLog, score: ScoreEngine.ScoreBreakdown, limit: Limit, now: Date) -> OperatingHours? {
        guard limit.rule.applies(to: log.categoryValues) else { return nil }
        // The rows the engine measured: every contest row, dupes included.
        let excluded = score.invalidRowIDs.union(score.outOfScopeRowIDs)
        return reading(rows: log.qsos.filter { !excluded.contains($0.id) }, limit: limit, now: now)
    }

    static func reading(rows: [QSO], limit: Limit, now: Date) -> OperatingHours {
        let rule = limit.rule
        func make(_ result: OperatingTime.Result, _ status: Status) -> OperatingHours {
            OperatingHours(
                usedMinutes: result.operatedMinutes, leftMinutes: max(0, rule.maxMinutes - result.operatedMinutes),
                breaksTaken: result.offPeriods.count, breaksAllowed: rule.maxOffPeriods, status: status)
        }
        let logged = OperatingTime.compute(rows: rows, rule: rule)
        guard let last = rows.map(\.timestampUTC).max(), isRunning(last: last, limit: limit, now: now) else {
            return make(logged, logged.outOfTimeRowIDs.isEmpty ? .none : .limitReached)
        }
        let probe = QSO(timestampUTC: now, call: "", band: .m20, modeClass: .cw, rawMode: "CW", sent: [:], rcvd: [:])
        let result = OperatingTime.compute(rows: rows + [probe], rule: rule)
        if result.outOfTimeRowIDs.contains(probe.id) { return make(result, .limitReached) }

        let lastMinute = OperatingTime.minute(last)
        let empty = OperatingTime.minute(now) - lastMinute - 1
        if let period = result.offPeriods.last, OperatingTime.minute(period.start) == lastMinute + 1 {
            return make(result, .onBreak(minutes: empty))
        }
        // Field Day's 24-hour class "breaks" are longer than its limit: none to wait for.
        guard empty >= pauseWorthNaming, rule.minOffMinutes < rule.maxMinutes else { return make(result, .none) }
        if let allowed = rule.maxOffPeriods, logged.offPeriods.count >= allowed { return make(result, .noBreaksLeft) }
        return make(result, .breakCounts(from: OperatingTime.date(minute: lastMinute + rule.minOffMinutes + 1)))
    }

    /// Whether the clock is still going: up to the end of the window the last
    /// contact was in or, for a log outside them all, until it is left idle.
    private static func isRunning(last: Date, limit: Limit, now: Date) -> Bool {
        guard now >= last else { return false }
        if let window = limit.windows.first(where: { $0.start <= last && last < $0.end }) { return now < window.end }
        return now.timeIntervalSince(last) < practiceIdle
    }

    // MARK: Wording

    static func clock(_ minutes: Int) -> String { String(format: "%d:%02d", minutes / 60, minutes % 60) }

    var breaksText: String? { breaksAllowed.map { "\(breaksTaken) of \($0)" } }

    /// The line under the figures; nil when there is nothing to add.
    var statusText: String? {
        switch status {
        case .none: return nil
        case .breakCounts(let from):
            let formatter = DateFormatter()
            formatter.locale = Locale(identifier: "en_US_POSIX")
            formatter.timeZone = TimeZone(identifier: "UTC")
            formatter.dateFormat = "HHmm"
            return "Off time if you stay off until \(formatter.string(from: from))Z"
        case .onBreak(let minutes): return "On a break: \(Self.clock(minutes)) off so far"
        case .noBreaksLeft: return "No breaks left: this pause counts as time used"
        case .limitReached: return "Limit reached: more contacts won't score"
        }
    }
}
