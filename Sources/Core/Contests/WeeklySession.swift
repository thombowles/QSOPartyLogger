import Foundation

/// One standing weekly session of a contest whose sponsor prints a formula
/// rather than dates — K1USN's SST, "Every Monday from 0000 UTC to 0100 UTC
/// and every Friday from 2000 to 2100 UTC"; CWops' CWT, "Every Wednesday at
/// 1300 – 1400z and 1900 – 2000z, and every Thursday at 0300 – 0400z and
/// 0700 – 0800z". The formula *is* the sponsor's rule, so it ships as
/// written and is turned into dated windows at the moment someone asks
/// (constitution Article 19, amended 2026-12-07) — a list of a year's two
/// hundred dates would be derived data that goes stale on 1 January.
///
/// Every field is required: a new type breaks no existing file, and a
/// default would be one sponsor's hour silently applied to the next.
struct WeeklySession: Codable, Equatable, Sendable {
    /// The UTC weekday the session **starts** on, in the sponsor's words.
    enum Weekday: String, Codable, CaseIterable, Sendable {
        case sunday, monday, tuesday, wednesday, thursday, friday, saturday

        /// `Calendar`'s numbering: Sunday is 1.
        var calendarNumber: Int { Self.allCases.firstIndex(of: self)! + 1 }

        var shortName: String { String(rawValue.prefix(3)).capitalized }
    }

    let weekday: Weekday
    /// The UTC start as the sponsor prints it: four digits, "1300".
    let startUTC: String
    /// How long the session runs.
    let minutes: Int

    /// Hour and minute of `startUTC`; nil for anything but four digits
    /// naming a real time of day.
    var startComponents: (hour: Int, minute: Int)? {
        guard startUTC.count == 4, startUTC.allSatisfy(\.isWholeNumber),
              let hour = Int(startUTC.prefix(2)), let minute = Int(startUTC.suffix(2)),
              hour < 24, minute < 60 else { return nil }
        return (hour, minute)
    }

    var isValid: Bool { startComponents != nil && minutes > 0 && minutes <= 7 * 24 * 60 }

    private static let utc: Calendar = {
        var calendar = Calendar(identifier: .gregorian)
        calendar.timeZone = TimeZone(identifier: "UTC")!
        return calendar
    }()

    /// How far either side of a date `windows(_:around:)` looks. A week back
    /// so the session that has just closed is still nameable, a week ahead so
    /// the next one of every session is always there.
    static let reach: TimeInterval = 7 * 24 * 3600

    /// This session's occurrences that overlap `[from, to)`, earliest first.
    func windows(from: Date, to: Date) -> [PartyDefinition.ScheduleWindow] {
        guard let start = startComponents, minutes > 0, from < to else { return [] }
        let calendar = Self.utc
        let length = TimeInterval(minutes * 60)
        var wanted = DateComponents()
        wanted.weekday = weekday.calendarNumber
        wanted.hour = start.hour
        wanted.minute = start.minute
        wanted.second = 0
        // Begin one session-length and one week early, so an occurrence
        // already under way at `from` is found by the forward search.
        let origin = from.addingTimeInterval(-length - Self.reach)
        var out: [PartyDefinition.ScheduleWindow] = []
        var cursor = origin
        while let next = calendar.nextDate(after: cursor, matching: wanted, matchingPolicy: .strict), next < to {
            let end = next.addingTimeInterval(length)
            if end > from { out.append(.init(start: next, end: end)) }
            cursor = next
        }
        return out
    }

    /// Every session's occurrences from a week before `date` to a week after,
    /// earliest first — the dated windows a weekly contest has "now".
    static func windows(_ sessions: [WeeklySession], around date: Date) -> [PartyDefinition.ScheduleWindow] {
        sessions
            .flatMap { $0.windows(from: date.addingTimeInterval(-reach), to: date.addingTimeInterval(reach)) }
            .sorted { $0.start < $1.start }
    }

    /// The session a moment belongs to: the window holding it, else the one
    /// whose start is nearest — a contact logged a minute early, or a log
    /// opened for practice between sessions, still names one session.
    static func session(_ sessions: [WeeklySession], nearest date: Date) -> PartyDefinition.ScheduleWindow? {
        let all = windows(sessions, around: date)
        if let holding = all.first(where: { $0.start <= date && date < $0.end }) { return holding }
        return all.min { abs($0.start.timeIntervalSince(date)) < abs($1.start.timeIntervalSince(date)) }
    }

    /// What the history calls one session's log: its start, `20261209T1300Z`.
    /// Each one-hour session is its own entry — the sponsors take a score per
    /// session ("Report results by time segment: CWT-1300, CWT-1900, CWT-0300
    /// or CWT-0700") — so a year of them must never fold into one record.
    static func outing(_ sessions: [WeeklySession], firstContact date: Date) -> String? {
        guard let window = session(sessions, nearest: date) else { return nil }
        let parts = utc.dateComponents([.year, .month, .day, .hour, .minute], from: window.start)
        return String(format: "%04d%02d%02dT%02d%02dZ",
                      parts.year ?? 0, parts.month ?? 0, parts.day ?? 0, parts.hour ?? 0, parts.minute ?? 0)
    }

    /// "Weekly · Mon 0000Z · Fri 2000Z" — the formula as the sponsor states
    /// it, in session order through the week.
    static func summary(_ sessions: [WeeklySession]) -> String {
        let ordered = sessions.sorted {
            ($0.weekday.calendarNumber, $0.startUTC) < ($1.weekday.calendarNumber, $1.startUTC)
        }
        return (["Weekly"] + ordered.map { "\($0.weekday.shortName) \($0.startUTC)Z" }).joined(separator: " · ")
    }
}
