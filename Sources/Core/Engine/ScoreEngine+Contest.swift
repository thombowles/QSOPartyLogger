import Foundation

/// The scoring engine on the general model (spec §1.4): fold a log against a
/// `ContestDefinition`. `score(log:party:)` and the other `PartyDefinition`
/// overloads in `ScoreEngine.swift` lower first and come here.
///
/// Every row lands in exactly one bucket, in this order of precedence:
/// invalid mode → out of scope (pairing, or a required received element
/// missing) → out of time → dupe → valid. Only
/// valid rows earn points and multipliers.
extension ScoreEngine {

    // MARK: Classification

    struct Classified {
        /// The entrant's side, resolved against the contest.
        let side: String
        /// Allowed-mode, in-scope rows, chronological — what operating time is measured over.
        let contestRows: [QSO]
        /// `contestRows` less the out-of-time rows — what dupes, points and multipliers are computed over.
        let scoredRows: [QSO]
        let firstIDs: Set<UUID>
        let invalidRowIDs: Set<UUID>
        let outOfScopeRowIDs: Set<UUID>
        let operatingTime: OperatingTime.Result
        /// Row id → the side the row's callsign and exchange were worked on,
        /// for the contest rows — computed once while classifying so the
        /// points context never matches a callsign against cty twice.
        let workedSides: [UUID: String]

        /// The rows that count: first occurrences among the scored rows.
        var validRows: [QSO] { scoredRows.filter { firstIDs.contains($0.id) } }
    }

    static func classify(log: ContestLog, contest: ContestDefinition) -> Classified {
        let rows = log.qsos.sortedChronologically()
        let side = contest.resolvedSideID(log.sideID)
        // Invalid-mode rows are not contest QSOs at all (WA: "we cannot
        // accept" digital) — they never enter dupe/point/mult accounting.
        let allowedModes = Set(contest.modeClasses)
        let rawModes = contest.allowedRawModes.map { Set($0.map { $0.uppercased() }) }
        // …and neither is a raw mode the sponsor bars inside a class it runs
        // (ILQP: "FT4 and FT8 contacts will receive no contact credit").
        let barredModes = contest.barredRawModes
        let inAllowedMode = rows.filter {
            allowedModes.contains($0.modeClass)
                && (rawModes?.contains($0.rawMode.uppercased()) ?? true)
                && !barredModes.contains($0.rawMode.uppercased())
        }
        let invalid = Set(rows.map(\.id)).subtracting(inAllowedMode.map(\.id))
        // Neither are contacts the rules give this entrant no credit for (MDC
        // 10b: non-MDC stations may only work MD/DC) — rows whose worked side
        // is not one this side is paired with. Nor is a row whose received
        // exchange lacks an element the worked side must send (Tom's decision
        // (b), 2026-12-06): an as-received FT8 row carries only a report.
        let workable = Set(contest.workableSides(for: side))
        var workedSides: [UUID: String] = [:]
        // …nor, where parks are what the contest counts, is a contact with
        // no listed park at either end (`ParkRules`), or on a band the
        // contest leaves out: such a log is a POTA log as well, and POTA runs
        // on the bands the contest does not.
        let parks = listedParks(contest)
        // …nor one on a band this entry gets no credit for (`BandCredit`).
        let entryBand = log.station.categoryBand
        let contestRows = inAllowedMode.filter { row in
            if let parks, !touches(row, parks: parks) || !contest.bands.contains(row.band) { return false }
            guard contest.bandCredit.credits(row.band, rawMode: row.rawMode, bands: contest.bands, entryBand: entryBand) else { return false }
            guard let worked = workedSideID(of: row, contest: contest), workable.contains(worked),
                  contest.missingRequiredReceived(in: row.rcvd, workedSide: worked, rawMode: row.rawMode).isEmpty
            else { return false }
            workedSides[row.id] = worked
            return true
        }
        let outOfScope = Set(inAllowedMode.map(\.id)).subtracting(contestRows.map(\.id))
        // Rows past the operating-time limit are logged and exported but earn
        // nothing (SS 1.2, WPX FAQ). Measured over every row in the log, dupes
        // and rows that earn no credit included — each is time on the air, and
        // off time is "a period during which no contacts are logged" (ARRL).
        var operatingTime = OperatingTime.Result.zero
        var scored = contestRows
        if let rule = contest.operatingTime, rule.applies(to: log.categoryValues) {
            operatingTime = OperatingTime.compute(rows: rows, rule: rule)
            scored = contestRows.filter { !operatingTime.outOfTimeRowIDs.contains($0.id) }
        }
        return Classified(
            side: side, contestRows: contestRows, scoredRows: scored,
            firstIDs: DupeChecker.firstOccurrenceIDs(scored, rule: contest.dupe),
            invalidRowIDs: invalid, outOfScopeRowIDs: outOfScope, operatingTime: operatingTime,
            workedSides: workedSides
        )
    }

    /// The first side whose `workedPredicate` accepts the row's received
    /// exchange and callsign; nil when none does (a callsign no side claims).
    static func workedSideID(of row: QSO, contest: ContestDefinition) -> String? {
        // A grid square and no place: the sponsor's own list of squares says
        // which side sent it.
        if let grids = contest.gridExchange, let rcvd = grids.reading(row.rcvd, rawMode: row.rawMode),
           let square = rcvd[ExchangeElementID.grid], (rcvd[ExchangeElementID.location] ?? "").isEmpty {
            return grids.isHome(square) ? contest.sides.first?.id : contest.sides.last?.id
        }
        let needsGeo = contest.sides.contains {
            $0.workedPredicate.kind == .dxccIn || $0.workedPredicate.kind == .continentIn
        }
        let geo = needsGeo ? CTYTable.shared?.match(callsign: row.call) : nil
        let ctx = SidePredicate.Context(
            exchange: row.rcvd.mapValues { [$0] },
            entityCode: geo?.entity.entityCode, continent: geo?.continent, call: row.call,
            sets: { contest.tokenSet(id: $0) }
        )
        return contest.sides.first { $0.workedPredicate.matches(ctx) }?.id
    }

    // MARK: Score

    static func score(log: ContestLog, contest: ContestDefinition) -> ScoreBreakdown {
        let contest = contest.applying(log.bonusStations)
        var result = fold(log: log, contest: contest)
        guard contest.scoresEachLocation.contains(log.station.categoryStation),
              contest.resolvedSideID(log.sideID) == contest.sides.first?.id else { return result }
        // Each place is a log of its own, multipliers and all; what the whole
        // log earned stays in `result` for the lists and the counts.
        for (place, rows) in Dictionary(grouping: log.qsos, by: { $0.myLoc.uppercased() }) {
            var part = log
            part.qsos = rows
            let score = fold(log: part, contest: contest)
            result.productByLocation[place] = score.product
            result.keysByLocation[place] = score.multiplierKeys
            result.newMultRowIDs.formUnion(score.newMultRowIDs)
        }
        return result
    }

    private static func fold(log: ContestLog, contest: ContestDefinition) -> ScoreBreakdown {
        var result = ScoreBreakdown()
        let c = classify(log: log, contest: contest)
        result.invalidRowIDs = c.invalidRowIDs
        result.invalidModeCount = c.invalidRowIDs.count
        result.outOfScopeRowIDs = c.outOfScopeRowIDs
        result.outOfScopeCount = c.outOfScopeRowIDs.count
        result.outOfTimeRowIDs = c.operatingTime.outOfTimeRowIDs
        result.operatedMinutes = c.operatingTime.operatedMinutes
        result.offMinutes = c.operatingTime.offMinutes

        let side = c.side
        let sideRules = contest.rules(for: side)
        result.multiplierCap = sideRules.maxScoredMultipliers
        result.multiplierFloor = sideRules.multiplierFloor
        let classes = contest.multipliers.filter { $0.counting[side] != nil }
        for cls in classes { result.classShares[cls.id] = cls.shares?[side] }

        // Multipliers the contest hands over without them being worked (PAQP's
        // EPA and WPA). Scoped once, since the sponsor adds them to the tally
        // rather than to a QSO. Only for a class this side counts.
        var distinctValues: [String: Set<String>] = [:]
        for granted in sideRules.granted where classes.contains(where: { $0.id == granted.classID }) {
            result.multiplierKeys.insert(MultKey(classID: granted.classID, value: granted.value, scope: ""))
            distinctValues[granted.classID, default: []].insert(granted.value)
        }

        let memberElement = contest.exchange.first { $0.kind == .memberOrPower }
        let geoNeeded = contest.points.contains { $0.when.contains { $0.relation != nil || $0.bothInContinent != nil } }
        let myGeo = geoNeeded ? CTYTable.shared?.match(callsign: log.station.callsign) : nil
        // The token elements this side receives, their sets resolved once for
        // the whole fold — never per row (`ExchangeValidator.ResolvedSets`).
        let resolved = resolvedTokenSets(for: side, contest: contest)
        let parkRoster = listedParks(contest)

        for row in c.scoredRows {
            guard c.firstIDs.contains(row.id) else {
                result.dupeCount += 1
                result.dupeRowIDs.insert(row.id)
                continue
            }
            result.validQSOs += 1
            let kind = workedStationKind(row: row, memberElement: memberElement)
            switch kind {
            case "member": result.memberQSOs += 1
            case "qrp": result.qrpQSOs += 1
            case "other": result.otherQSOs += 1
            default: break
            }
            let points = PointRule.points(contest.points, pointsContext(
                row: row, side: side, contest: contest, workedSide: c.workedSides[row.id] ?? "",
                workedStationKind: kind, entrantPower: log.station.categoryPower.rawValue, myGeo: myGeo, geoNeeded: geoNeeded))
            result.qsoPoints += points
            result.pointsByRowID[row.id] = points

            for (cls, value) in multiplierValues(rcvd: row.rcvd, call: row.call, rawMode: row.rawMode, side: side, classes: classes,
                                                 contest: contest, resolved: resolved) {
                guard let scope = cls.counting[side] else { continue }
                // A per-side cap on distinct values (WA in-state: 10 DX): a
                // value already held may still add a new scope key; a new
                // value past the cap does not.
                if let cap = cls.cap(for: side), let seen = distinctValues[cls.id], seen.count >= cap, !seen.contains(value) {
                    continue
                }
                let key = MultKey(classID: cls.id, value: value, scope: scope.component(band: row.band, mode: contest.modeGroups.modeID(row.modeClass, rawMode: row.rawMode)))
                if result.multiplierKeys.insert(key).inserted {
                    result.newMultRowIDs.insert(row.id)
                    distinctValues[cls.id, default: []].insert(value)
                }
            }
            if let rules = contest.parks, let parkRoster {
                for park in ParkRules.listed(row.theirPotaRefs, in: parkRoster)
                where result.multiplierKeys.insert(parkKey(rules.workedClass, park)).inserted {
                    result.newMultRowIDs.insert(row.id)
                }
            }
        }

        // Contacts claimed by count rather than logged (Field Day's GOTA
        // station) are QSO points like any other: they are multiplied.
        result.qsoPoints += declaredPoints(contest: contest, log: log, asQSOPoints: true)
        result.multiplierAddend = contest.scoreFactors?.powerAddend?[log.station.categoryPower.rawValue] ?? 0
        result.categoryFactor = categoryFactor(contest: contest, log: log)
        result.bonusPoints = bonusPoints(valid: c.validRows, log: log, contest: contest, breakdown: result)
            + declaredPoints(contest: contest, log: log, asQSOPoints: false)
        result.earnedBonusIDs = stationsEarned(valid: c.validRows, contest: contest)
        addParksActivated(to: &result, valid: c.validRows, contest: contest)
        // Deliberately last: after the worked loop, so a forfeiting rule can
        // see which tokens were worked; after the bonuses, so `sweepTiers`
        // keeps counting tokens **worked** rather than one the operator sat in.
        addActivatedMultipliers(to: &result, valid: c.validRows, log: log, contest: contest, side: side)
        return result
    }

    // MARK: Points

    /// `member` / `qrp` / `other` from the received member-or-power element,
    /// or nil where the contest has no such element. A blank element is a QRO
    /// station, not a gap (`MemberExchange.workedClass`).
    static func workedStationKind(row: QSO, memberElement: ExchangeElement?) -> String? {
        guard let element = memberElement, let spec = element.member else { return nil }
        guard let raw = row.rcvd[element.id], let value = MemberExchange.parse(raw) else { return "other" }
        switch value {
        case .member: return "member"
        case .power(let watts): return watts <= spec.qrpMaxWatts.limit(for: row.modeClass) ? "qrp" : "other"
        }
    }

    /// `workedSide` is the row's side as `classify` resolved it — passed in
    /// rather than recomputed, since `workedSideID` matches the callsign
    /// against cty for a `dxccIn`/`continentIn` contest.
    static func pointsContext(row: QSO, side: String, contest: ContestDefinition, workedSide: String,
                              workedStationKind: String?, entrantPower: String, myGeo: CTYTable.Match?,
                              geoNeeded: Bool) -> PointCondition.Context {
        var relation: PointCondition.Relation?
        var shared: String?
        if geoNeeded, let mine = myGeo, let theirs = CTYTable.shared?.match(callsign: row.call) {
            // The same cty record is the same country (CQ WW's 0-point rule);
            // the continent columns decide the rest.
            if mine.entity.primaryPrefix == theirs.entity.primaryPrefix { relation = .sameEntity }
            else if mine.continent == theirs.continent { relation = .sameContinent }
            else { relation = .differentContinent }
            if mine.continent == theirs.continent { shared = mine.continent }
        }
        return PointCondition.Context(
            modeClass: row.modeClass, band: row.band, relation: relation, sharedContinent: shared,
            side: side, workedSide: workedSide,
            received: row.rcvd.mapValues { $0.uppercased() }, workedStationKind: workedStationKind,
            call: row.call, entrantPower: entrantPower, sets: { contest.tokenSet(id: $0) }
        )
    }

    // MARK: Multipliers

    private static let dxTokenSet = "dxToken"
    private static let dxccPrefixSet = "dxccPrefix"

    /// The token elements an entrant on `side` receives, each with its sets
    /// resolved once (`ExchangeValidator.resolvedSets`) — built per fold (or
    /// per NEW MULT question) and reused for every row.
    ///
    /// **Deliberately not memoised across folds.** A cache keyed by contest id
    /// and side is wrong: an id does not identify a *value* — a user file
    /// overrides a bundled contest under the same id
    /// (`ContestCatalog.all`), so the sets can differ while the key does not,
    /// and a stale entry would silently classify a token under the wrong set.
    /// The cost this would save is one map per fold, next to a fold over the
    /// whole log — and the fold itself now runs once per log change
    /// (`LiveScore`), not per keystroke, so there is nothing left to shave.
    static func resolvedTokenSets(for side: String, contest: ContestDefinition) -> [String: ExchangeValidator.ResolvedSets] {
        var out: [String: ExchangeValidator.ResolvedSets] = [:]
        for element in contest.receivedElements(for: side) where element.kind == .token {
            out[element.id] = ExchangeValidator.resolvedSets(for: element, contest: contest, side: side)
        }
        return out
    }

    /// Every (class, value) a row contributes for an entrant on `side`: for
    /// each class the side counts, the first resolver — in order, among those
    /// that apply to the side and callsign — that yields a value.
    static func multiplierValues(rcvd: [String: String], call: String, rawMode: String = "", side: String, classes: [MultiplierClass],
                                 contest: ContestDefinition,
                                 resolved: [String: ExchangeValidator.ResolvedSets]) -> [(MultiplierClass, String)] {
        let rcvd = contest.gridExchange?.reading(rcvd, rawMode: rawMode) ?? rcvd
        // The override is decided over every class — gated by each resolver's
        // own `sides` — not only the classes this side counts: today's
        // `dxCountsEntities` gate is independent of the class list, so a side
        // that tells entities apart without counting DX still loses `PA` from
        // PA0AAA to the Netherlands rather than crediting Pennsylvania.
        let owners = tokenOwners(rcvd: rcvd, call: call, side: side, classes: contest.multipliers, resolved: resolved)
        var out: [(MultiplierClass, String)] = []
        for cls in classes where cls.counts(rawMode: rawMode) {
            for r in cls.resolvers where r.applies(side: side, call: call) {
                if let value = resolve(r, rcvd: rcvd, call: call, owners: owners, contest: contest) {
                    out.append((cls, value))
                    break
                }
            }
        }
        return out
    }

    /// Element id → the set that owns the row's received token, for every
    /// token element the side receives: `ExchangeValidator.owningSet` — the
    /// classification validation itself uses — plus the callsign override,
    /// applied here, before any class's resolvers run, so a colliding token is
    /// never credited twice.
    static func tokenOwners(rcvd: [String: String], call: String, side: String,
                            classes: [MultiplierClass],
                            resolved: [String: ExchangeValidator.ResolvedSets]) -> [String: String] {
        var owners: [String: String] = [:]
        for (elementID, sets) in resolved {
            guard let raw = rcvd[elementID],
                  var owner = ExchangeValidator.owningSet(of: raw, in: sets, from: call)
            else { continue }
            // A token that is BOTH an enumerated set's token and a real DXCC
            // prefix — PA is Pennsylvania and the Netherlands, ON is Ontario
            // and Belgium — is decided by the worked callsign where a class
            // counting entities says so (`callsignOverrides`), and only when
            // the call names the very same entity the token would: PA0AAA
            // sending "PA" is the Netherlands, W3XYZ sending it is
            // Pennsylvania, and a VE5 sending "SK" stays Saskatchewan even
            // though SK is Sweden's. A US or Canadian callsign never triggers
            // it (the ARRL US row is "K, W, N, AA-AK", so Alberta's "AB" falls
            // inside it). N1MM's split: the exchange says which location was
            // sent, the callsign which entity sent it.
            let overrides = classes.flatMap { cls in
                cls.resolvers
                    .filter { $0.kind == .dxccEntity && $0.element == elementID && $0.applies(side: side, call: call) }
                    .flatMap { $0.callsignOverrides ?? [] }
            }
            if overrides.contains(owner),
               let prefixEntity = DXCCTable.shared.entity(forPrefix: raw),
               !DXCCTable.shared.isDomestic(callsign: call),
               DXCCTable.shared.entity(forCallsign: call)?.code == prefixEntity.code {
                owner = dxccPrefixSet
            }
            owners[elementID] = owner
        }
        return owners
    }

    /// The value one resolver yields for a row, or nil.
    static func resolve(_ r: Resolver, rcvd: [String: String], call: String,
                        owners: [String: String], contest: ContestDefinition) -> String? {
        switch r.kind {
        case .receivedToken:
            // Fires only when the token belongs to this resolver's set; the
            // value is the set's canonical token (aliases fold here, not in
            // the log), or the token's group where `mapTo: "group"` (a
            // county's state).
            // A resolver kept to a suffix has said who sent the token, so the
            // token need not be its set's alone: a /MM's region is a number.
            guard let element = r.element, let setID = r.set, let raw = rcvd[element],
                  owners[element] == setID || r.onlySuffix != nil,
                  let set = contest.tokenSet(id: setID), let canonical = set.canonical(raw) else { return nil }
            return r.mapTo == "group" ? set.token(for: canonical)?.group : canonical
        case .dxccEntity:
            switch r.from {
            case .callsign:
                return entityValue(callsign: call, resolver: r)
            case .receivedToken:
                // The received token read as a prefix; a token the roster does
                // not know is credited as itself.
                guard let element = r.element, let raw = rcvd[element] else { return nil }
                guard r.countEntities, let m = DXCCTable.shared.match(prefix: raw) else { return raw.uppercased() }
                return m.label
            case .receivedTokenOrCallsign:
                // The parties: the literal `DX` names the country by the
                // callsign; a prefix names it itself, and the sponsor's own
                // received datum outranks a prefix match on the call. Where the
                // class does not tell entities apart, `DX` is one multiplier
                // and a prefix token is credited as typed.
                guard let element = r.element, let raw = rcvd[element] else { return nil }
                switch owners[element] {
                case dxTokenSet:
                    guard r.countEntities, let m = DXCCTable.shared.match(callsign: call) else { return MultClass.dxToken }
                    return m.label
                case dxccPrefixSet:
                    guard r.countEntities, let m = DXCCTable.shared.match(prefix: raw) else { return raw.uppercased() }
                    return m.label
                default:
                    return nil
                }
            case .received, nil:
                return nil
            }
        case .cqZone, .ituZone:
            guard let element = r.element, let raw = rcvd[element] else { return nil }
            return (r.kind == .cqZone ? TokenSet.cqZones : TokenSet.ituZones).canonical(raw)
        case .wpxPrefix:
            return WPXPrefix.of(call)
        case .grid:
            guard let element = r.element, let raw = rcvd[element] else { return nil }
            let grid = raw.uppercased()
            return r.precision.map { String(grid.prefix($0)) } ?? grid
        case .workedStation:
            // FOBB: the worked call is the multiplier when the received member
            // element parses as a member number; a power or a blank is not a
            // member. The empty-call guard keeps a locations-only caller (the
            // band map) from minting a valueless key.
            guard !call.isEmpty else { return nil }
            // No element named: every worked call is the multiplier (MST,
            // CWT — "the number of unique callsigns worked").
            guard let element = r.element else { return call.uppercased() }
            guard let raw = rcvd[element], case .member = MemberExchange.parse(raw) else { return nil }
            return call.uppercased()
        }
    }

    /// The entity of the worked callsign as a multiplier value: its primary
    /// prefix (`DL` for every German call) where the class tells entities
    /// apart, else the literal `DX`; nil for a call no list resolves or an
    /// excluded entity. `arrl` reads the ARRL roster (`DXCCTable`);
    /// `arrlPlusWAE` reads cty (`CTYTable`), whose WAE-only records count as
    /// their own multipliers (CQ WW); `arrlViaCTY` reads cty too and credits
    /// a WAE-only record as its DXCC entity (ARRL DX).
    static func entityValue(callsign call: String, resolver r: Resolver) -> String? {
        switch r.list ?? .arrl {
        case .arrl:
            guard let m = DXCCTable.shared.match(callsign: call) else { return nil }
            if let code = Int(m.entity.code), r.exclude.contains(code) { return nil }
            return r.countEntities ? m.label : MultClass.dxToken
        case .arrlPlusWAE:
            guard let m = CTYTable.shared?.match(callsign: call) else { return nil }
            if let code = m.entity.entityCode, r.exclude.contains(code), !m.entity.waeOnly { return nil }
            return r.countEntities ? m.entity.primaryPrefix : MultClass.dxToken
        case .arrlViaCTY:
            guard let table = CTYTable.shared, let m = table.match(callsign: call) else { return nil }
            let entity = table.dxccEntity(of: m.entity)
            if let code = entity.entityCode, r.exclude.contains(code) { return nil }
            return r.countEntities ? entity.primaryPrefix : MultClass.dxToken
        }
    }

    // MARK: Factors and bonuses

    /// power × station × entry class × (1 + Σ selected objectives), exact.
    static func categoryFactor(contest: ContestDefinition, log: ContestLog) -> ScoreFactor {
        guard let f = contest.scoreFactors else { return .one }
        var factor = (f.power?[log.station.categoryPower.rawValue] ?? .one)
            * (f.station?[log.station.categoryStation.rawValue] ?? .one)
        // The match, or the **first** listed class where the id is empty or
        // stale — parties list classes lowest-factor first, and a log that
        // never chose must not claim a multiplier the operator did not.
        if let cls = f.entryClasses.first(where: { $0.id == log.entryClassID }) ?? f.entryClasses.first {
            factor = factor * cls.factor
        }
        let om = f.objectives.filter { log.selectedObjectives.contains($0.id) }.reduce(0) { $0 + $1.om }
        if om > 0 { factor = factor * ScoreFactor(1 + om) }
        return factor
    }

    /// Field Day's checklist: `points × min(count, max)` per claimed bonus,
    /// added after the multiplier and never scaled — or, `asQSOPoints`, the
    /// QSO points the same claims are worth.
    static func declaredPoints(contest: ContestDefinition, log: ContestLog, asQSOPoints: Bool) -> Int {
        guard let declared = contest.scoreFactors?.declaredBonuses, !declared.isEmpty else { return 0 }
        let entryClass = entryClass(contest: contest, log: log)
        return declared.reduce(0) { total, bonus in
            let count = min(log.declaredBonuses[bonus.id] ?? 0, bonus.most(entryClass: entryClass))
            return total + max(count, 0) * (asQSOPoints ? bonus.qsoPoints : bonus.points)
        }
    }

    /// The class the entrant sends ("3A"), or "" where the contest has none
    /// or Setup has not been given one.
    static func entryClass(contest: ContestDefinition, log: ContestLog) -> String {
        contest.exchange.first { $0.kind == .classToken }.map { ContestEntryForm.sentValue(of: $0, log: log) } ?? ""
    }

    /// The party bonus rules on the model. The county-keyed cases read the
    /// `location` element and the `county` class's roster (spec §1.2).
    static func bonusPoints(valid: [QSO], log: ContestLog, contest: ContestDefinition, breakdown: ScoreBreakdown) -> Int {
        let counties = contest.countyRoster()?.abbrs ?? []
        func isCounty(_ token: String) -> Bool { counties.contains(token.uppercased()) }
        // The profile's home county, as its code or its name.
        let home = log.station.county.trimmingCharacters(in: .whitespaces).uppercased()
        func isHome(_ county: String) -> Bool {
            county == home || contest.countyRoster()?.token(for: county)?.name?.uppercased() == home
        }
        func mode(_ row: QSO) -> String { contest.modeGroups.modeID(row.modeClass, rawMode: row.rawMode) }
        var total = 0
        for bonus in contest.bonuses {
            switch bonus {
            case .workStation(let call, let points, let scope):
                let matches = valid.filter { $0.call.uppercased() == call.uppercased() }
                guard !matches.isEmpty else { break }
                switch scope {
                case .once: total += points
                case .perMode: total += Set(matches.map(mode)).count * points
                case .perBandMode: total += Set(matches.map { "\($0.band.rawValue)/\(mode($0))" }).count * points
                case .perHFBandMode:
                    total += Set(matches.filter { $0.band.defaultFreqKHz < 50_000 }.map { "\($0.band.rawValue)/\(mode($0))" }).count * points
                case .perQSO: total += matches.count * points
                }
            case .mobileCountyCount(let per, let points):
                // One contact per county per station; every `per` distinct
                // counties a (mobile) station is worked in earns the bonus.
                var countiesByCall: [String: Set<String>] = [:]
                for row in valid where isCounty(row.theirLoc) {
                    countiesByCall[row.call.uppercased(), default: []].insert(row.theirLoc.uppercased())
                }
                for (_, worked) in countiesByCall { total += (worked.count / per) * points }
            case .activatedCountyCount(let minQSOs, let points, let categories, let unit, let awayOnly, let listed):
                // My own activation bonus: mobile/rover/portable earning per
                // county operated from with ≥ minQSOs valid QSOs made from it.
                // Only a county-valued sent location qualifies, so an entrant
                // sending a state earns nothing here.
                let category = log.station.categoryStation
                guard categories?.contains(category) ?? isRovingCategory(category) else { break }
                for (county, rows) in Dictionary(grouping: valid, by: { $0.myLoc.uppercased() })
                where isCounty(county) && !(awayOnly && isHome(county)) && listed?.contains(county) ?? true {
                    let count = unit == .stations ? Set(rows.map { $0.call.uppercased() }).count : rows.count
                    if count >= minQSOs { total += points }
                }
            case .submission(let points):
                if !valid.isEmpty { total += points }
            case .hoursOfDay(let bands, let from, let to, let points, let most):
                let inHours = valid.filter { row in
                    let time = UTCTime.hhmm(row.timestampUTC)
                    return bands.contains(row.band) && from <= time && time <= to
                }
                total += min(inHours.count * points, most)
            case .operatingGrid(let grids, let factor):
                let mine = log.station.gridLocator.trimmingCharacters(in: .whitespaces).uppercased()
                if grids.contains(where: { $0.uppercased() == mine }) {
                    total += factor * valid.reduce(0) { $0 + (breakdown.pointsByRowID[$1.id] ?? 0) }
                }
            case .sweepTiers(let tiers):
                let worked = breakdown.workedValues(classID: MultClass.county.rawValue).count
                if let best = tiers.filter({ worked >= $0.count }).max(by: { $0.count < $1.count }) { total += best.points }
            case .designatedCountySweep(let designated, let need, let points):
                // "If at least one QSO is made with a station in five of the
                // 'Rarest of NC' counties, 500 additional bonus points" — once,
                // at the threshold or past it.
                if designatedCounties(designated, workedIn: valid).count >= need { total += points }
            case .stationSweep(let calls, let points):
                if stations(calls, workedIn: valid).count == Set(calls).count { total += points }
            case .callAreaSum(let target, let points):
                // Skeeter Hunt Blackjack: each DISTINCT worked callsign
                // contributes its call-area digit once, 0 counts as 10, and
                // the bonus pays once when any subset lands on the target.
                let values = Set(valid.map { $0.call.uppercased() }).compactMap(callAreaValue)
                if subsetSumsExactly(values, target: target) { total += points }
            }
        }
        return total
    }

    /// The bonus stations worked, by call.
    private static func stationsEarned(valid: [QSO], contest: ContestDefinition) -> Set<String> {
        var calls = Set<String>()
        for case .workStation(let call, _, _) in contest.bonuses { calls.insert(call.uppercased()) }
        return calls.isEmpty ? [] : calls.intersection(valid.map { $0.call.uppercased() })
    }

    // MARK: Parks

    /// The parks the contest counts, or nil where parks are not what it counts.
    static func listedParks(_ contest: ContestDefinition) -> Set<String>? {
        contest.parks.map { contest.tokenSet(id: $0.set)?.abbrs ?? [] }
    }

    /// Whether a listed park is at either end of the contact.
    static func touches(_ row: QSO, parks: Set<String>) -> Bool {
        !ParkRules.listed(row.myPotaRefs, in: parks).isEmpty || !ParkRules.listed(row.theirPotaRefs, in: parks).isEmpty
    }

    /// A park counts once, whatever the band or mode.
    static func parkKey(_ classID: String, _ park: String) -> MultKey {
        MultKey(classID: classID, value: park, scope: "")
    }

    /// The listed parks this log has activated: each with at least
    /// `activationMinQSOs` counting contacts from it within one UTC day.
    static func parksActivated(valid: [QSO], rules: ParkRules, roster: Set<String>) -> Set<String> {
        struct ParkDay: Hashable { let park: String; let day: Int }
        var counts: [ParkDay: Int] = [:]
        for row in valid {
            let day = DupeChecker.utcDayIndex(row.timestampUTC)
            for park in ParkRules.listed(row.myPotaRefs, in: roster) { counts[ParkDay(park: park, day: day), default: 0] += 1 }
        }
        return Set(counts.filter { $0.value >= rules.activationMinQSOs }.map(\.key.park))
    }

    /// The activated-park multipliers and the park bonuses.
    private static func addParksActivated(to result: inout ScoreBreakdown, valid: [QSO], contest: ContestDefinition) {
        guard let rules = contest.parks, let roster = listedParks(contest) else { return }
        let activated = parksActivated(valid: valid, rules: rules, roster: roster)
        if let classID = rules.activatedClass {
            for park in activated { result.multiplierKeys.insert(parkKey(classID, park)) }
        }
        guard !rules.bonuses.isEmpty else { return }
        var parksByCall: [String: Set<String>] = [:]
        for row in valid { parksByCall[row.call.uppercased(), default: []].formUnion(ParkRules.listed(row.theirPotaRefs, in: roster)) }
        for bonus in rules.bonuses {
            let earned = switch bonus.kind {
            case .parksActivated: activated.count >= bonus.count
            case .sameCallParks: parksByCall.values.contains { $0.count >= bonus.count }
            }
            guard earned else { continue }
            result.bonusPoints += bonus.points
            result.earnedBonusIDs.insert(bonus.id)
        }
    }

    /// Would working someone in one of `parks` add a multiplier? The badge's
    /// and the band map's question, against the log's own keys.
    static func wouldAddPark(_ parks: [String], contest: ContestDefinition, current: Set<MultKey>) -> Bool {
        guard let rules = contest.parks, let roster = listedParks(contest) else { return false }
        return ParkRules.listed(parks, in: roster).contains { !current.contains(parkKey(rules.workedClass, $0)) }
    }

    // MARK: Activated multipliers

    /// The multiplier a side gives an entrant for each roster token they
    /// **operate from** (`SideRules.activated`) — five parties, no two alike.
    static func addActivatedMultipliers(to result: inout ScoreBreakdown, valid: [QSO], log: ContestLog,
                                        contest: ContestDefinition, side: String) {
        guard let act = contest.rules(for: side).activated,
              act.categories.contains(log.station.categoryStation),
              let cls = contest.multipliers.first(where: { $0.id == act.classID }),
              cls.counting[side] != nil,
              let rosterID = cls.roster, let roster = contest.tokenSet(id: rosterID)
        else { return }
        // The sent element the class reads — a party's `location`.
        let element = cls.resolvers.first { $0.kind == .receivedToken }?.element ?? ExchangeElementID.location
        for (token, rows) in Dictionary(grouping: valid, by: { ($0.sent[element] ?? "").uppercased() })
        where roster.abbrs.contains(token) {
            // The threshold reads all of that token's valid rows, not one
            // scope's worth: every sponsor words it that way ("50 or more
            // valid contacts from a county").
            let count = switch act.countUnit {
            case .qsos: rows.count
            case .stations: Set(rows.map { $0.call.uppercased() }).count
            }
            guard count >= act.minCount else { continue }
            // "…if they do not earn a multiplier for that county otherwise"
            // (TnQP) / "if not otherwise worked" (VAQP) — checked at **any**
            // scope, which set semantics alone cannot handle.
            if act.notOtherwiseWorked, worked(classID: cls.id, value: token, in: result) { continue }
            // One key per scope component present among that token's own rows,
            // which collapses to a single key under `once` and gives SCQP the
            // "ONCE PER MODE PER BAND" it asks for.
            for scope in Set(rows.map { act.countScope.component(band: $0.band, mode: contest.modeGroups.modeID($0.modeClass, rawMode: $0.rawMode)) }) {
                let key = MultKey(classID: cls.id, value: token, scope: scope, activated: true)
                if result.multiplierKeys.insert(key).inserted { result.selfActivatedCounties.insert(token) }
            }
        }
    }

    /// Was this value earned by working somebody, at any scope?
    static func worked(classID: String, value: String, in result: ScoreBreakdown) -> Bool {
        result.multiplierKeys.contains { !$0.activated && $0.classID == classID && $0.value == value }
    }

    // MARK: Derived queries

    /// Would logging a contact whose received exchange is one of `received`
    /// (several for a county line) add a multiplier this log does not hold?
    /// The NEW MULT badge. Past the side's scored ceiling nothing pays; a
    /// token whose activation multiplier would merely be traded for the worked
    /// one does not count as new either. Per-class caps are deliberately not
    /// consulted, as today.
    static func wouldAddMultiplier(received: [[String: String]], call: String, band: Band, modeClass: ModeClass,
                                   rawMode: String = "", log: ContestLog, contest: ContestDefinition) -> Bool {
        wouldAddMultiplier(received: received, call: call, band: band, modeClass: modeClass, rawMode: rawMode,
                           log: log, contest: contest,
                           current: score(log: log, contest: contest).heldKeys(from: log.sentExchange[ExchangeElementID.location] ?? []))
    }

    /// The same question against a key set the caller already holds — the
    /// per-keystroke path (`LiveScore`). `current` must be this log's own
    /// `score(...).heldKeys(from:)`, which is exactly what the overload above
    /// derives; the whole rule lives here, so the two cannot drift.
    ///
    /// `rawMode` matters only where the contest tells raw modes apart
    /// (`ModeGroup`); without one the class answers.
    ///
    /// Decided at the mode-class level: a raw mode the sponsor bars by name is
    /// not consulted here. The entry row cannot reach one today — the station's
    /// digital mode is clamped to what the contest offers and a typed barred
    /// mode is refused — so the badge cannot promise a multiplier the fold will
    /// void. It would become reachable the day a sponsor bars FM or AM, which a
    /// radio reports verbatim.
    static func wouldAddMultiplier(received: [[String: String]], call: String, band: Band, modeClass: ModeClass,
                                   rawMode: String = "", log: ContestLog, contest: ContestDefinition,
                                   current: Set<MultKey>) -> Bool {
        guard contest.modeClasses.contains(modeClass) else { return false }
        let mode = contest.modeGroups.modeID(modeClass, rawMode: rawMode)
        let side = contest.resolvedSideID(log.sideID)
        let rules = contest.rules(for: side)
        // Past the contest's scored ceiling, a further multiplier pays nothing,
        // so the badge must not send the operator chasing it (CQP: 58 of 63).
        if let cap = rules.maxScoredMultipliers, current.count >= cap { return false }
        let classes = contest.multipliers.filter { $0.counting[side] != nil }
        let resolved = resolvedTokenSets(for: side, contest: contest)
        for rcvd in received {
            for (cls, value) in multiplierValues(rcvd: QSO.compact(rcvd), call: call, rawMode: rawMode, side: side, classes: classes,
                                                 contest: contest, resolved: resolved) {
                if newMultiplierKey(cls, value: value, band: band, mode: mode,
                                    side: side, rules: rules, current: current) != nil { return true }
            }
        }
        return false
    }

    /// The key working `value` on this band and mode would add, or nil where
    /// the log gains nothing by it — for the badge above and for the spots the
    /// sidebar marks (`SpottedMultFinder`).
    static func newMultiplierKey(_ cls: MultiplierClass, value: String, band: Band, mode: String,
                                 side: String, rules: SideRules, current: Set<MultKey>) -> MultKey? {
        guard let scope = cls.counting[side]?.component(band: band, mode: mode) else { return nil }
        let key = MultKey(classID: cls.id, value: value, scope: scope)
        guard !current.contains(key) else { return nil }
        // A token the operator has already self-activated under a
        // forfeiting rule trades one key for another rather than
        // adding one — the same failure the cap guard exists to prevent.
        if let act = rules.activated, act.classID == cls.id, act.notOtherwiseWorked,
           !gains(classID: cls.id, value: value, addingScope: scope, to: current) {
            return nil
        }
        return key
    }

    /// Valid (non-dupe, allowed-mode, in-scope, in-time) QSO counts per band
    /// and mode class — the sidebar's "QSOs by band" matrix.
    static func bandModeCounts(log: ContestLog, contest: ContestDefinition) -> [Band: [ModeClass: Int]] {
        var out: [Band: [ModeClass: Int]] = [:]
        for row in classify(log: log, contest: contest).validRows {
            out[row.band, default: [:]][row.modeClass, default: 0] += 1
        }
        return out
    }

    /// Which of a designated county list this log has credit for — the
    /// predicate behind `.designatedCountySweep`, exposed so the sidebar's
    /// progress readout is the same set the score pays on.
    static func designatedCountiesWorked(_ designated: [String], log: ContestLog, contest: ContestDefinition) -> Set<String> {
        designatedCounties(designated, workedIn: classify(log: log, contest: contest).scoredRows)
    }

    /// Which of a listed set of stations this log has credit for — the
    /// predicate behind `.stationSweep`, exposed for the sidebar's progress.
    static func stationsWorked(_ calls: [String], log: ContestLog, contest: ContestDefinition) -> Set<String> {
        stations(calls, workedIn: classify(log: log, contest: contest).scoredRows)
    }

    /// Whether the call-area blackjack target is met by this log's valid rows
    /// — the predicate behind `.callAreaSum`, exposed for the sidebar's badge.
    static func callAreaSumAchieved(target: Int, log: ContestLog, contest: ContestDefinition) -> Bool {
        let values = Set(classify(log: log, contest: contest).validRows.map { $0.call.uppercased() }).compactMap(callAreaValue)
        return subsetSumsExactly(values, target: target)
    }
}
