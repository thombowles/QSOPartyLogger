import Foundation

/// The score sidebar of a contest that is its own exchange spec (ARRL DX,
/// Sweepstakes, Field Day): each multiplier class the entrant's side counts,
/// with its count — by band or by mode where the class counts that way — the
/// full checklist where the class has one, and the score factors, objectives
/// and declared bonuses the log claims.
///
/// Pure, and derived from a `ScoreBreakdown` the caller already holds: it
/// never folds the log. `LiveScore` builds one per log change beside the
/// score itself, and the sidebar only draws it. A party never comes here —
/// its sidebar reads `MultiplierRoster.classes(party:rule:)` as it always
/// has — and neither do POTA or a special event (`ContestEntryForm.ownExchange`).
///
/// The QSO, point, multiplier and bonus totals are not repeated here: the
/// sidebar's score card prints them from the breakdown for every log.
struct ContestScoreboard: Equatable, Sendable {

    /// How many multipliers of a class are held on one band, or in one mode.
    struct ScopeCount: Hashable, Identifiable, Sendable {
        let label: String
        let count: Int

        var id: String { label }
    }

    /// One multiplier class as the sidebar lists it.
    struct ClassSection: Equatable, Identifiable, Sendable {
        /// `MultiplierClass.id`.
        let id: String
        /// The class's own plural term, sentence-cased ("Sections", "DXCC entities").
        let title: String
        let scope: CountScope
        /// Multipliers held — one per value and band/mode slot, which is what
        /// reaches the score.
        let count: Int
        /// `count` by band, by mode, or by band and mode, over every slot the
        /// contest has — zeros included, so a band not yet worked is visible.
        /// Empty where a multiplier counts once.
        let breakdown: [ScopeCount]
        /// The slots a value can be held in; one unscoped slot where the
        /// class counts once.
        let slots: [MultiplierRoster.Slot]
        /// The full checklist, worked or not, where the class lists a roster;
        /// empty for a class with no finite list (DXCC entities, prefixes).
        let entries: [MultiplierRoster.Entry]
        /// Value → the slot scopes it is held in.
        let held: [String: Set<String>]
        /// Values held that the checklist does not carry — every held value
        /// where there is no checklist — sorted.
        let unlisted: [String]
        /// The most distinct values that count for this side, where the
        /// contest caps the class.
        let cap: Int?

        /// Distinct values held.
        var worked: Int { held.count }

        /// Checklist tokens with at least one slot held.
        var workedListed: Int { entries.filter { !heldSlots($0).isEmpty }.count }

        /// The slots of `entry` this log holds. A granted multiplier is
        /// credited unscoped however the class counts the rest, so it fills
        /// every slot.
        func heldSlots(_ entry: MultiplierRoster.Entry) -> Set<String> {
            guard let scopes = held[entry.token] else { return [] }
            return entry.granted ? Set(slots.map(\.scope)) : scopes.intersection(slots.map(\.scope))
        }

        /// Slots grouped into display columns, source order preserved —
        /// `MultiplierRoster.ClassRoster.columns`, for the same chip strip.
        var columns: [MultiplierRoster.Column] {
            var order: [String] = []
            var byGroup: [String: [MultiplierRoster.Slot]] = [:]
            for slot in slots {
                if byGroup[slot.group] == nil { order.append(slot.group) }
                byGroup[slot.group, default: []].append(slot)
            }
            return order.map { MultiplierRoster.Column(label: $0, slots: byGroup[$0] ?? []) }
        }
    }

    /// One score factor, objective or declared bonus.
    struct Line: Equatable, Identifiable, Sendable {
        let id: String
        let label: String
        /// `×2`, `+1`, `+100`.
        let value: String
        /// Whether this log claims it. A factor that always applies (the
        /// entry class, the power level) is claimed.
        let claimed: Bool
    }

    let contestID: String
    /// The mode classes the contest runs — the band matrix's columns.
    let modeClasses: [ModeClass]
    /// Multipliers that reach the score (`ScoreBreakdown.multiplierCount`).
    let multiplierCount: Int
    let classes: [ClassSection]
    /// What scales the score: the power and station factors, the entry
    /// class, and each objective with whether it is claimed.
    let factors: [Line]
    /// What is added after the multiplier: each declared bonus with whether
    /// it is claimed, after the ones earned on the air.
    let bonuses: [Line]
    /// The product of the claimed factors, as the engine applies it; nil
    /// where it leaves the score alone.
    let categoryFactor: String?
    /// The bonus points the engine added.
    let bonusPoints: Int

    // MARK: Building

    /// The scoreboard for a log whose contest is its own exchange spec, or
    /// counts parks (`ContestDefinition.parks`); nil for every other log.
    static func ownExchange(log: ContestLog, contest: ContestDefinition?, score: ScoreEngine.ScoreBreakdown,
                            bundle: Bundle = .main) -> ContestScoreboard? {
        guard let contest, contest.parks != nil
                || ContestEntryForm.ownExchange(contest: contest, sideID: log.sideID) != nil else { return nil }
        return make(log: log, contest: contest, score: score, bundle: bundle)
    }

    static func make(log: ContestLog, contest: ContestDefinition, score: ScoreEngine.ScoreBreakdown,
                     bundle: Bundle = .main) -> ContestScoreboard {
        let side = contest.resolvedSideID(log.sideID)
        let granted = contest.rules(for: side).granted
        let classes = contest.multipliers.filter { $0.counting[side] != nil }.map { cls in
            section(cls, contest: contest, side: side, score: score,
                    granted: Set(granted.filter { $0.classID == cls.id }.map(\.value)), bundle: bundle)
        }
        let (factors, declared) = lines(log: log, factors: contest.scoreFactors,
                                        entryClass: ScoreEngine.entryClass(contest: contest, log: log))
        let bonuses = earnedLines(contest: contest.applying(log.bonusStations), score: score) + declared
        return ContestScoreboard(
            contestID: contest.id, modeClasses: contest.modeClasses,
            multiplierCount: score.multiplierCount, classes: classes,
            factors: factors, bonuses: bonuses,
            categoryFactor: score.categoryFactor.isOne ? nil : "×" + score.categoryFactor.displayString,
            bonusPoints: score.bonusPoints)
    }

    private static func section(_ cls: MultiplierClass, contest: ContestDefinition, side: String,
                                score: ScoreEngine.ScoreBreakdown, granted: Set<String>, bundle: Bundle) -> ClassSection {
        let scope = cls.counting[side] ?? .once
        let slots = MultiplierRoster.slots(scope: scope, bands: contest.bands, modes: contest.modeClasses, groups: contest.modeGroups)
        var held: [String: Set<String>] = [:]
        var count = 0
        var perScope: [String: Int] = [:]
        for key in score.multiplierKeys where key.classID == cls.id {
            held[key.value, default: []].insert(key.scope)
            count += 1
            perScope[key.scope, default: 0] += 1
        }
        let breakdown = slots.count > 1
            ? slots.map { slot in
                ScopeCount(label: slot.group == slot.label ? slot.label : "\(slot.group) \(slot.label)",
                           count: perScope[slot.scope] ?? 0)
            }
            : []
        let entries = rosterEntries(cls, contest: contest, side: side, granted: granted, bundle: bundle)
        let listed = Set(entries.map(\.token))
        return ClassSection(
            id: cls.id, title: cls.termPlural.sentenceCased, scope: scope, count: count,
            breakdown: breakdown, slots: slots, entries: entries, held: held,
            unlisted: held.keys.filter { !listed.contains($0) }.sorted(by: tokenOrder),
            cap: cls.cap(for: side))
    }

    /// The class's checklist: its roster's tokens, the groups reachable
    /// through a `receivedToken` resolver that maps to its token's group
    /// (`MultiplierClass.roster`), and whatever the side is granted outright.
    /// Empty where the class lists no roster.
    private static func rosterEntries(_ cls: MultiplierClass, contest: ContestDefinition, side: String,
                                      granted: Set<String>, bundle: Bundle) -> [MultiplierRoster.Entry] {
        guard let rosterID = cls.roster, let roster = contest.tokenSet(id: rosterID, bundle: bundle) else { return [] }
        var names: [String: String] = [:]
        var tokens = Set<String>()
        for token in roster.tokens {
            tokens.insert(token.abbr)
            if let name = token.name { names[token.abbr] = name }
        }
        for resolver in cls.resolvers where resolver.kind == .receivedToken && resolver.mapTo == "group"
            && (resolver.sides?.contains(side) ?? true) {
            guard let id = resolver.set, let set = contest.tokenSet(id: id, bundle: bundle) else { continue }
            tokens.formUnion(set.tokens.compactMap(\.group).map { $0.uppercased() })
        }
        tokens.formUnion(granted)
        return tokens.sorted(by: tokenOrder).map {
            MultiplierRoster.Entry(token: $0, name: names[$0], granted: granted.contains($0))
        }
    }

    /// Numbers in numeric order (zones), everything else alphabetically.
    private static func tokenOrder(_ a: String, _ b: String) -> Bool {
        if let x = Int(a), let y = Int(b) { return x < y }
        return a < b
    }

    /// The bonuses earned on the air — a bonus station, a park bonus — each
    /// with whether this log has it.
    private static func earnedLines(contest: ContestDefinition, score: ScoreEngine.ScoreBreakdown) -> [Line] {
        let stations = contest.bonuses.compactMap { bonus -> Line? in
            guard case .workStation(let call, let points, _) = bonus else { return nil }
            return Line(id: "station." + call, label: "Work \(call)", value: "+\(points)",
                        claimed: score.earnedBonusIDs.contains(call.uppercased()))
        }
        let parks = (contest.parks?.bonuses ?? []).map {
            Line(id: "park." + $0.id, label: $0.label, value: "+\($0.points)", claimed: score.earnedBonusIDs.contains($0.id))
        }
        return stations + parks
    }

    /// The factor and bonus lines a log's `scoreFactors` produce, read the
    /// way `ScoreEngine.categoryFactor` and `declaredPoints` read them.
    private static func lines(log: ContestLog, factors f: ScoreFactors?, entryClass: String) -> (factors: [Line], bonuses: [Line]) {
        guard let f else { return ([], []) }
        var factors: [Line] = []
        if let power = f.power {
            let category = log.station.categoryPower.rawValue
            factors.append(Line(id: "power", label: "Power — \(category)",
                                value: "×" + (power[category] ?? .one).displayString, claimed: true))
        }
        if let addend = f.powerAddend {
            let category = log.station.categoryPower.rawValue
            factors.append(Line(id: "powerAddend", label: "Power — \(category), added to the multipliers",
                                value: "+\(addend[category] ?? 0)", claimed: true))
        }
        if let station = f.station {
            let category = log.station.categoryStation.rawValue
            factors.append(Line(id: "station", label: "Station — \(category)",
                                value: "×" + (station[category] ?? .one).displayString, claimed: true))
        }
        // The match, or the first listed class where the id is empty or
        // stale — the engine's own rule.
        if let cls = f.entryClasses.first(where: { $0.id == log.entryClassID }) ?? f.entryClasses.first {
            factors.append(Line(id: "class." + cls.id, label: cls.label, value: "×" + cls.factor.displayString, claimed: true))
        }
        for objective in f.objectives {
            factors.append(Line(id: "objective." + objective.id, label: objective.label, value: "+\(objective.om)",
                                claimed: log.selectedObjectives.contains(objective.id)))
        }
        let bonuses = f.declaredBonuses.compactMap { bonus -> Line? in
            let most = bonus.most(entryClass: entryClass)
            guard most > 0 else { return nil }
            // Claims worth QSO points only are in the QSO points already.
            guard bonus.points > 0 else { return nil }
            let count = log.declaredBonuses[bonus.id] ?? 0
            guard count > 0 else {
                // What is on offer, in the sponsor's own unit where it is
                // paid per count.
                let label = bonus.perCount.map { "\(bonus.label) (per \($0.label), up to \(most))" } ?? bonus.label
                return Line(id: "bonus." + bonus.id, label: label, value: "+\(bonus.points)", claimed: false)
            }
            guard bonus.perCount != nil else {
                return Line(id: "bonus." + bonus.id, label: bonus.label, value: "+\(bonus.points)", claimed: true)
            }
            let counted = min(count, most)
            return Line(id: "bonus." + bonus.id, label: "\(bonus.label) (\(counted) × \(bonus.points))",
                        value: "+\(bonus.points * counted)", claimed: true)
        }
        return (factors, bonuses)
    }
}
