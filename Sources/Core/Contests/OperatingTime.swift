import Foundation

/// Operating-time arithmetic for `OperatingTimeRule` (spec §1.2): minute
/// granularity, off time only when the empty minutes between two rows reach
/// the rule's minimum (and, where the rule credits only so many breaks, the
/// break is among the longest), rows past the maximum marked out of time.
enum OperatingTime {
    /// One credited off period: the empty clock minutes strictly between two
    /// rows, first and last minute inclusive — the SS package's 0115–0144.
    struct OffPeriod: Equatable, Sendable {
        let start: Date
        let end: Date
    }

    struct Result: Equatable, Sendable {
        var operatedMinutes = 0
        var offMinutes = 0
        /// The timestamp of the last row that still counted, once the limit is
        /// reached; nil while the entrant is within the limit.
        var cutoff: Date?
        var outOfTimeRowIDs: Set<UUID> = []
        /// Every credited off period, in clock order — Cabrillo `OFFTIME:` lines.
        var offPeriods: [OffPeriod] = []

        static let zero = Result()
    }

    /// Whole minutes since the epoch, seconds ignored (the sponsors' rule).
    static func minute(_ date: Date) -> Int { Int(floor(date.timeIntervalSince1970 / 60)) }

    /// The first second of a whole minute since the epoch.
    static func date(minute: Int) -> Date { Date(timeIntervalSince1970: TimeInterval(minute * 60)) }

    static func compute(rows: [QSO], rule: OperatingTimeRule) -> Result {
        let ordered = rows.sortedChronologically()
        guard let first = ordered.first else { return .zero }
        var result = Result()
        let credited = creditedBreaks(ordered, rule: rule)
        var operated = 0
        var previous = minute(first.timestampUTC)
        var lastCounted = first
        for (index, row) in ordered.enumerated().dropFirst() {
            let now = minute(row.timestampUTC)
            let empty = max(0, now - previous - 1)
            if empty >= rule.minOffMinutes && credited.contains(index) {
                result.offMinutes += empty
                // A rule built in code may say `minOffMinutes: 0` (validation refuses it in a file); no empty minute is no period.
                if empty > 0 {
                    result.offPeriods.append(OffPeriod(start: date(minute: previous + 1), end: date(minute: now - 1)))
                }
            } else {
                operated += now - previous
            }
            previous = now
            if operated > rule.maxMinutes {
                result.outOfTimeRowIDs.insert(row.id)
                if result.cutoff == nil { result.cutoff = lastCounted.timestampUTC }
            } else {
                lastCounted = row
            }
        }
        result.operatedMinutes = min(operated, rule.maxMinutes)
        return result
    }

    /// The indexes of the rows that end a credited break: every gap of
    /// `minOffMinutes` or more, or — where `maxOffPeriods` limits them — the
    /// longest that many, the earlier of two equal gaps first ("only the
    /// first two will be counted"). The whole log is measured, as the
    /// sponsor's checker measures it, before the walk that finds the cutoff.
    private static func creditedBreaks(_ ordered: [QSO], rule: OperatingTimeRule) -> Set<Int> {
        var breaks: [(index: Int, empty: Int)] = []
        for index in ordered.indices.dropFirst() {
            let empty = max(0, minute(ordered[index].timestampUTC) - minute(ordered[index - 1].timestampUTC) - 1)
            if empty >= rule.minOffMinutes { breaks.append((index, empty)) }
        }
        guard let limit = rule.maxOffPeriods else { return Set(breaks.map(\.index)) }
        let longest = breaks.sorted { $0.empty != $1.empty ? $0.empty > $1.empty : $0.index < $1.index }
        return Set(longest.prefix(limit).map(\.index))
    }
}
