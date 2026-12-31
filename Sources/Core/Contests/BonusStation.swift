import Foundation

/// A station a contest pays extra for working: its call, what it is worth and
/// how often. A contest file publishes its sponsor's; a log may carry its own
/// list instead (`ContestLog.bonusStations`), typed in Contest Setup when the
/// sponsor names a station late or changes one.
struct BonusStation: Codable, Equatable, Hashable, Sendable {
    var call: String
    var points: Int
    /// How often the bonus is added. Nil is not a bonus on the total at all:
    /// each contact is worth `points` in place of its usual points (OQP).
    var scope: BonusRule.WorkStationScope?

    /// The stations a contest's rules name, in their order.
    static func published(bonuses: [BonusRule], points: [PointRule]) -> [BonusStation] {
        let added = bonuses.compactMap { rule -> BonusStation? in
            guard case .workStation(let call, let points, let scope) = rule else { return nil }
            return BonusStation(call: call, points: points, scope: scope)
        }
        return added + points.flatMap { rule in
            (rule.callsOnly ?? []).map { BonusStation(call: $0, points: rule.points, scope: nil) }
        }
    }

    /// `rules` with their bonus stations replaced by `list`; nil is no change.
    /// The list takes the place of the first one named, and a sweep of all
    /// the stations named becomes a sweep of the list.
    static func bonuses(_ rules: [BonusRule], with list: [BonusStation]?) -> [BonusRule] {
        guard let list else { return rules }
        let named = Set(published(bonuses: rules, points: []).map { $0.call.uppercased() })
        let added = list.compactMap { station in
            station.scope.map { BonusRule.workStation(call: station.call.uppercased(), points: station.points, scope: $0) }
        }
        var result: [BonusRule] = [], placed = false
        for rule in rules {
            switch rule {
            case .workStation:
                if !placed { result += added }
                placed = true
            case .stationSweep(let calls, let points) where Set(calls.map { $0.uppercased() }) == named:
                if !list.isEmpty { result.append(.stationSweep(calls: list.map { $0.call.uppercased() }, points: points)) }
            default:
                result.append(rule)
            }
        }
        return placed ? result : added + result
    }

    /// `rules` with the ones that go by the call alone replaced by `list`.
    static func points(_ rules: [PointRule], with list: [BonusStation]?) -> [PointRule] {
        guard let list else { return rules }
        // Together where they pay the same, in the order listed, as a sponsor
        // writes them; first, because the first rule that matches pays.
        var worth: [Int] = [], calls: [Int: [String]] = [:]
        for station in list where station.scope == nil {
            if calls[station.points] == nil { worth.append(station.points) }
            calls[station.points, default: []].append(station.call)
        }
        let added = worth.map { PointRule(when: [PointCondition(callsign: calls[$0])], points: $0) }
        let at = rules.firstIndex { $0.callsOnly != nil } ?? 0
        return rules[..<at] + added + rules[at...].filter { $0.callsOnly == nil }
    }
}

private extension PointRule {
    /// The calls this rule goes by, where it goes by nothing else.
    var callsOnly: [String]? {
        guard when.count == 1, let calls = when[0].callsign, when[0] == PointCondition(callsign: calls) else { return nil }
        return calls
    }
}

extension ContestDefinition {
    /// These rules as a log scores them: its own bonus stations where it has
    /// a list, the contest's where it has none.
    func applying(_ stations: [BonusStation]?) -> ContestDefinition {
        guard stations != nil else { return self }
        var contest = self
        contest.bonuses = BonusStation.bonuses(bonuses, with: stations)
        contest.points = BonusStation.points(points, with: stations)
        return contest
    }
}

/// What a bonus station is worth in a contest that has one but whose sponsor
/// has not named this year's yet, so Contest Setup can take it when they do.
struct BonusStationRule: Codable, Equatable, Sendable {
    let points: Int
    let scope: BonusRule.WorkStationScope?
}
