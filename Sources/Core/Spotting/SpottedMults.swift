import Foundation

/// One needed multiplier one spotted station would give.
struct SpottedMult: Equatable, Sendable {

    /// How the app knows the station is good for it, best first.
    enum Basis: Int, Comparable, Sendable {
        /// The spot names the county or the park.
        case spot
        /// The callsign decides it: a country, a prefix.
        case callsign
        case thisLog
        case archive
        case callHistory

        static func < (a: Basis, b: Basis) -> Bool { a.rawValue < b.rawValue }

        /// False where the place is what the station sent some other time.
        var isCertain: Bool { self == .spot || self == .callsign }

        init(_ source: StationMemory.Source) {
            switch source {
            case .thisLog: self = .thisLog
            case .archive: self = .archive
            case .callHistory: self = .callHistory
            }
        }
    }

    /// The multiplier the contact would add, at the spot's band and mode.
    let key: ScoreEngine.MultKey
    let spot: Spot
    let band: Band
    let mode: ModeClass
    let basis: Basis

    var mult: SpottedMultBoard.Mult { .init(classID: key.classID, value: key.value) }
}

/// The needed multipliers on the air, by multiplier — what the score sidebar
/// draws. Carries no times and no comments, so a station spotted again where
/// it already was leaves the board equal and nothing redraws.
struct SpottedMultBoard: Equatable, Sendable {

    struct Mult: Hashable, Sendable {
        let classID: String
        let value: String
    }

    struct Station: Hashable, Identifiable, Sendable {
        /// The spot's own id (call and band).
        let id: String
        let call: String
        let freqKHz: Double
        let band: Band
        let mode: ModeClass
        let basis: SpottedMult.Basis
        /// The `MultKey` scope the contact would fill.
        let scope: String

        /// "JA1ABC  14025.0 CW — from an earlier log".
        var line: String {
            let head = "\(call)  \(String(format: "%.1f", freqKHz)) \(mode.shortLabel)"
            switch basis {
            case .spot, .callsign: return head
            case .thisLog: return head + " — from this log"
            case .archive: return head + " — from an earlier log"
            case .callHistory: return head + " — from the call history file"
            }
        }
    }

    /// Stations by multiplier, in frequency order.
    private(set) var stations: [Mult: [Station]] = [:]

    static let empty = SpottedMultBoard()

    init(_ found: [SpottedMult] = []) {
        for one in found {
            stations[one.mult, default: []].append(Station(
                id: one.spot.id, call: one.spot.call.uppercased(), freqKHz: one.spot.freqKHz,
                band: one.band, mode: one.mode, basis: one.basis, scope: one.key.scope))
        }
        for mult in stations.keys {
            stations[mult]?.sort { ($0.freqKHz, $0.call) < ($1.freqKHz, $1.call) }
        }
    }

    /// The stations for one multiplier that `held` does not already cover. The
    /// board can trail the log by a second; a multiplier just worked must not
    /// stay marked for it.
    func open(_ classID: String, _ value: String, held: Set<ScoreEngine.MultKey>) -> [Station] {
        (stations[Mult(classID: classID, value: value)] ?? []).filter {
            !held.contains(ScoreEngine.MultKey(classID: classID, value: value, scope: $0.scope))
        }
    }

    /// The values of a class with a station open: those on `band` first, then
    /// alphabetically.
    func openValues(_ classID: String, band: Band?, held: Set<ScoreEngine.MultKey>) -> [String] {
        stations.keys.filter { $0.classID == classID }
            .compactMap { mult -> (value: String, here: Bool)? in
                let open = open(classID, mult.value, held: held)
                return open.isEmpty ? nil : (mult.value, open.contains { $0.band == band })
            }
            .sorted { $0.here != $1.here ? $0.here : $0.value < $1.value }
            .map(\.value)
    }
}

/// Which spots are needed multipliers in this log.
///
/// What a contact is worth is the engine's answer (`multiplierValues`,
/// `newMultiplierKey`); this only works out what the spotted station would
/// send — from the spot, the callsign, or what the app knows of the station,
/// the way the exchange pre-fill does. A station whose location nobody knows
/// yields nothing: it is never guessed.
///
/// What is known of a call is remembered between passes, for as long as that
/// call's own rows in the log are the same.
struct SpottedMultFinder {
    private let party: PartyDefinition?
    private let contest: ContestDefinition
    private let archive: StationMemory.Index
    private let callHistory: CallHistoryFile.Parsed?
    private let bundle: Bundle
    private let parkRoster: Set<String>?

    private var log: ContestLog
    private var side = ""
    private var workable: Set<String> = []
    private var rules = SideRules()
    private var classes: [MultiplierClass] = []
    private var resolved: [String: ExchangeValidator.ResolvedSets] = [:]
    private var form: ContestEntryForm
    private var rowsByCall: [String: [QSO]] = [:]
    private var worked: Set<DupeChecker.RuleKey> = []

    /// A multiplier a station is good for, before asking whether it is needed.
    private struct Reading {
        let cls: MultiplierClass?
        let classID: String
        let value: String
        let basis: SpottedMult.Basis
        /// The place the row would carry, for the dupe rule.
        let location: String
    }
    private var memo: [String: (rows: [QSO], readings: [Reading])] = [:]

    /// `contest` is the log's own where no party claims it.
    init?(log: ContestLog, party: PartyDefinition?, contest: ContestDefinition?,
          archive: StationMemory.Index = .empty, callHistory: CallHistoryFile.Parsed? = nil,
          bundle: Bundle = .main) {
        guard let rules = party.map(PartyLowering.lowered) ?? contest else { return nil }
        self.party = party
        self.contest = rules
        self.archive = archive
        self.callHistory = callHistory
        self.bundle = bundle
        self.log = log
        parkRoster = ScoreEngine.listedParks(rules)
        form = ContestEntryForm(contest: rules, sideID: log.sideID)
        readLog(sideChanged: true)
    }

    /// The log after a change.
    mutating func update(log new: ContestLog) {
        let sideChanged = new.sideID != log.sideID || new.myLocation.isInState != log.myLocation.isInState
        log = new
        readLog(sideChanged: sideChanged)
    }

    private mutating func readLog(sideChanged: Bool) {
        if sideChanged {
            memo = [:]
            let side = contest.resolvedSideID(log.sideID)
            self.side = side
            form = ContestEntryForm(contest: contest, sideID: side)
            workable = Set(contest.workableSides(for: side))
            rules = contest.rules(for: side)
            // Where every callsign is its own multiplier (CWT, MST) there is
            // no list to mark: every new station counts.
            classes = contest.multipliers.filter { cls in
                cls.counting[side] != nil && !cls.resolvers.contains { $0.kind == .workedStation }
            }
            resolved = ScoreEngine.resolvedTokenSets(for: side, contest: contest)
        }
        rowsByCall = Dictionary(grouping: log.qsos) { $0.call.uppercased() }
        worked = Set(log.qsos.map { DupeChecker.key($0, rule: contest.dupe) })
    }

    /// Every needed multiplier among `spots`. `options` are the band map's own
    /// filters; *Hide worked* is ignored, because a station worked before may
    /// be in a new county or park now and the engine decides that better.
    /// `current` is this log's own multiplier keys.
    mutating func find(in spots: [Spot], options: SpotFilter.Options = .init(),
                       current: Set<ScoreEngine.MultKey>, now: Date = Date()) -> [SpottedMult] {
        guard !classes.isEmpty || parkRoster != nil else { return [] }
        if let cap = rules.maxScoredMultipliers, current.count >= cap { return [] }

        var options = options
        options.hideWorked = false
        options.allowedModes = contest.modeClasses
        let bands = Set(contest.bands)
        let me = log.station.callsign.uppercased()
        let granted = Set(rules.granted.map { SpottedMultBoard.Mult(classID: $0.classID, value: $0.value) })
        var distinct: [String: Set<String>] = [:]
        for key in current where !key.activated { distinct[key.classID, default: []].insert(key.value) }

        var found: [SpottedMult] = []
        for spot in spots {
            guard !spot.isSuperseded, spot.source != .local, spot.source != .heard,
                  let band = spot.band, bands.contains(band),
                  spot.call.uppercased() != me,
                  counts(comment: spot.comment),
                  SpotFilter.matches(spot, options: options)
            else { continue }
            let mode = SpotFilter.modeClass(freqKHz: spot.freqKHz, comment: spot.comment,
                                            allowedModes: contest.modeClasses)
            for reading in readings(for: spot) {
                guard !granted.contains(.init(classID: reading.classID, value: reading.value)) else { continue }
                let key: ScoreEngine.MultKey?
                if let cls = reading.cls {
                    if let cap = cls.cap(for: side), let held = distinct[cls.id],
                       held.count >= cap, !held.contains(reading.value) { continue }
                    key = ScoreEngine.newMultiplierKey(cls, value: reading.value, band: band, mode: contest.modeGroups.modeID(mode, rawMode: SpotFilter.commentMode(spot.comment)?.token ?? ""),
                                                       side: side, rules: rules, current: current)
                } else {
                    let park = ScoreEngine.parkKey(reading.classID, reading.value)
                    key = current.contains(park) ? nil : park
                }
                guard let key, !isDupe(spot, band: band, mode: mode, location: reading.location, now: now)
                else { continue }
                found.append(SpottedMult(key: key, spot: spot, band: band, mode: mode, basis: reading.basis))
            }
        }
        return found
    }

    /// Whether the contest counts the mode the spotter wrote. True where he
    /// wrote none.
    private func counts(comment: String) -> Bool {
        guard let named = SpotFilter.commentMode(comment) else { return true }
        guard contest.modeClasses.contains(named.mode) else { return false }
        guard ["RTTY", "FT8", "FT4", "PSK31"].contains(named.token) else { return true }
        if contest.barredRawModes.contains(named.token) { return false }
        guard let allowed = contest.allowedRawModes else { return true }
        return allowed.contains { $0.uppercased() == named.token }
    }

    private func isDupe(_ spot: Spot, band: Band, mode: ModeClass, location: String, now: Date) -> Bool {
        guard rowsByCall[spot.call.uppercased()] != nil else { return false }
        let mine = log.myLocation.sentExchanges
        return (mine.isEmpty ? [""] : mine).allSatisfy { from in
            let probe = QSO(
                timestampUTC: now, call: spot.call, band: band, modeClass: mode,
                rawMode: SpotFilter.commentMode(spot.comment)?.token ?? "",
                sent: [ExchangeElementID.location: from], rcvd: [ExchangeElementID.location: location],
                myPotaRefs: log.myPotaRefs, theirPotaRefs: spot.park.map { [$0] })
            return worked.contains(DupeChecker.key(probe, rule: contest.dupe))
        }
    }

    // MARK: What a station would send

    private mutating func readings(for spot: Spot) -> [Reading] {
        let call = spot.call.uppercased()
        let rows = rowsByCall[call] ?? []
        let id = "\(call)|\(spot.county ?? "")"
        let known: [Reading]
        if let kept = memo[id], kept.rows == rows {
            known = kept.readings
        } else {
            known = party.map { partyReadings(call: call, county: spot.county, rows: rows, party: $0) }
                ?? contestReadings(call: call, rows: rows)
            memo[id] = (rows, known)
        }
        guard let park = spot.park, let rules = contest.parks, let parkRoster else { return known }
        return known + ParkRules.listed([park], in: parkRoster).map {
            Reading(cls: nil, classID: rules.workedClass, value: $0, basis: .spot, location: "")
        }
    }

    /// A party's multipliers follow from one location: the spot's, else what
    /// the exchange pre-fill would offer.
    private func partyReadings(call: String, county: String?, rows: [QSO], party: PartyDefinition) -> [Reading] {
        // No location in the exchange (MST), so none to judge.
        guard party.exchangeIncludesLocation else { return [] }
        let role: ExchangeParser.Role = log.myLocation.isInState ? .inState : .outOfState
        let text: String
        let basis: SpottedMult.Basis
        if let county, !county.isEmpty {
            (text, basis) = (county, .spot)
        } else if let known = StationMemory.knownLocation(call: call, log: rows, index: archive,
                                                          callHistory: callHistory, party: party, role: role) {
            (text, basis) = (known.text, SpottedMult.Basis(known.source))
        } else {
            return []
        }
        // A county line is several locations, and each may be needed.
        guard case .success(let parsed) = ExchangeParser.parse(text, party: party, role: role) else { return [] }
        return parsed.locations.flatMap { location in
            values(rcvd: [ExchangeElementID.location: location], call: call).map {
                Reading(cls: $0.0, classID: $0.0.id, value: $0.1, basis: basis, location: location)
            }
        }
    }

    /// Any other contest: what the callsign alone decides, and what the row
    /// would be offered for the rest.
    private func contestReadings(call: String, rows: [QSO]) -> [Reading] {
        guard !classes.isEmpty else { return [] }
        let offers = ContestPrefill.offers(call: call, form: form, log: rows, index: archive,
                                           callHistory: callHistory, bundle: bundle)
        let byCall = ScoreEngine.multiplierValues(rcvd: [:], call: call, side: side, classes: classes,
                                                  contest: contest, resolved: resolved)
        return values(rcvd: offers.mapValues(\.value), call: call).map { cls, value in
            let basis: SpottedMult.Basis
            if byCall.contains(where: { $0.0.id == cls.id && $0.1 == value }) {
                basis = .callsign
            } else {
                let source = cls.resolvers.compactMap(\.element).compactMap { offers[$0]?.source }.first
                basis = source.map(SpottedMult.Basis.init) ?? .callHistory
            }
            return Reading(cls: cls, classID: cls.id, value: value, basis: basis, location: "")
        }
    }

    /// The multipliers a contact would count for — none where the entrant
    /// gets no credit for working that side.
    private func values(rcvd: [String: String], call: String) -> [(MultiplierClass, String)] {
        guard let worked = form.workedSide(call: call, values: rcvd), workable.contains(worked) else { return [] }
        return ScoreEngine.multiplierValues(rcvd: QSO.compact(rcvd), call: call, side: side, classes: classes,
                                            contest: contest, resolved: resolved)
    }
}

// MARK: Which station a click means

extension SpottedMult {
    /// Best first: this band and mode, this band, this mode, anywhere; then a
    /// location that is certain; then the newest.
    static func ranked(_ found: [SpottedMult], band: Band, mode: ModeClass) -> [SpottedMult] {
        func distance(_ one: SpottedMult) -> Int { (one.band == band ? 0 : 2) + (one.mode == mode ? 0 : 1) }
        return found.sorted { a, b in
            let da = distance(a), db = distance(b)
            if da != db { return da < db }
            if a.basis.isCertain != b.basis.isCertain { return a.basis.isCertain }
            if a.spot.receivedAt != b.spot.receivedAt { return a.spot.receivedAt > b.spot.receivedAt }
            return a.spot.id < b.spot.id
        }
    }
}

/// Clicking the same multiplier again, with the radio still where the last
/// click put it, goes to the next station for it. Every station is visited
/// before any comes round again, whatever the band change did to the ranking.
struct SpottedMultCycle: Equatable {
    /// How far the radio may sit from the last pick and still be on it.
    static let toleranceKHz = 0.5

    private var mult: SpottedMultBoard.Mult?
    private var visited: Set<String> = []
    private var lastID: String?
    private var lastKHz: Double?

    mutating func pick(_ wanted: SpottedMultBoard.Mult, from ranked: [SpottedMult], atKHz: Double?) -> SpottedMult? {
        let still = wanted == mult && atKHz.flatMap { at in
            lastKHz.map { abs($0 - at) <= Self.toleranceKHz }
        } ?? false
        if !still { visited = [] }
        if still, ranked.allSatisfy({ visited.contains($0.spot.id) }) { visited = lastID.map { [$0] } ?? [] }
        guard let next = ranked.first(where: { !visited.contains($0.spot.id) }) ?? ranked.first else { return nil }
        mult = wanted
        visited.insert(next.spot.id)
        lastID = next.spot.id
        lastKHz = next.spot.freqKHz
        return next
    }
}
