import Foundation

/// Cabrillo V3 export on `ContestDefinition`. The header comes from the
/// station profile and `CabrilloSpec`; the QSO line is derived from the
/// exchange spec — `QSO: freq mo date time mycall <sent elements> call
/// <received elements> [t]`, each element padded to its `cabrilloWidth`.
/// County-line contacts arrive pre-expanded as separate rows, so each emits
/// its own QSO line with its own sent county — the format QSO party sponsors
/// (and N1MM) expect. Sponsors state that spaces delimit and columns need not
/// align, so the widths matter only for our own byte-identity
/// (`ExportByteIdentityTests`).
enum CabrilloExporter {

    static let creator = "KE5CW Contest Logger 1.0"

    static func export(log: ContestLog, contest: ContestDefinition, score: ScoreEngine.ScoreBreakdown) -> String {
        var lines: [String] = []
        let s = log.station
        let side = contest.resolvedSideID(log.sideID)
        let rows = writtenRows(log, contest: contest)

        lines.append("START-OF-LOG: 3.0")
        lines.append("CREATED-BY: \(creator)")
        lines.append("CONTEST: \(contest.cabrillo.contest)")
        lines.append("CALLSIGN: \(s.callsign.uppercased())")
        lines.append("LOCATION: \(location(log: log, contest: contest))")
        lines.append("CATEGORY-OPERATOR: \(s.categoryOperator.rawValue)")
        lines.append("CATEGORY-ASSISTED: \(s.categoryAssisted.rawValue)")
        lines.append("CATEGORY-BAND: \(s.categoryBand ?? "ALL")")
        lines.append("CATEGORY-MODE: \(contest.cabrillo.categoryMode ?? categoryMode(rows))")
        lines.append("CATEGORY-POWER: \(s.categoryPower.rawValue)")
        lines.append("CATEGORY-STATION: \(s.categoryStation.rawValue)")
        lines.append("CATEGORY-TRANSMITTER: \(s.categoryTransmitter.rawValue)")
        if let overlay = s.categoryOverlay, !overlay.isEmpty { lines.append("CATEGORY-OVERLAY: \(overlay)") }
        if let time = s.categoryTime, !time.isEmpty { lines.append("CATEGORY-TIME: \(time)") }
        // One file for several sponsors has no one score to claim.
        if contest.sources.combines.isEmpty { lines.append("CLAIMED-SCORE: \(score.total)") }
        lines.append("OPERATORS: \(OperatorSignOn.cabrillo(log))")
        if !s.club.isEmpty { lines.append("CLUB: \(s.club)") }
        lines.append("NAME: \(s.name)")
        // The entrant's own exchange, where the sponsor's format has a line
        // for it (Winter Field Day: `X-EXCHANGE: 3O`).
        if let id = contest.cabrillo.exchangeHeader, let element = contest.exchange.first(where: { $0.id == id }) {
            let value = ContestEntryForm.sentValue(of: element, log: log)
            if !value.isEmpty { lines.append("X-EXCHANGE: \(value)") }
        }
        if !s.address.isEmpty { lines.append("ADDRESS: \(s.address)") }
        if !s.city.isEmpty { lines.append("ADDRESS-CITY: \(s.city)") }
        if !s.stateProvince.isEmpty { lines.append("ADDRESS-STATE-PROVINCE: \(s.stateProvince)") }
        if !s.postalCode.isEmpty { lines.append("ADDRESS-POSTALCODE: \(s.postalCode)") }
        if !s.country.isEmpty { lines.append("ADDRESS-COUNTRY: \(s.country)") }
        if !s.gridLocator.isEmpty { lines.append("GRID-LOCATOR: \(s.gridLocator.uppercased())") }
        if !s.email.isEmpty { lines.append("EMAIL: \(s.email)") }
        lines.append("SOAPBOX: ")
        // The credited off periods, where the contest has an operating-time
        // rule that applies to this entry (SS, WPX single-op, CQ WW Classic).
        if let rule = contest.operatingTime, rule.applies(to: log.categoryValues) {
            for period in ScoreEngine.classify(log: log, contest: contest).operatingTime.offPeriods {
                lines.append("OFFTIME: \(dateFormatter.string(from: period.start)) \(dateFormatter.string(from: period.end))")
            }
        }

        let myCall = s.callsign.uppercased()
        for q in rows {
            lines.append(qsoLine(withGrids(q, station: s, contest: contest), myCall: myCall, contest: contest, side: side))
        }
        lines.append(contest.cabrillo.endOfLogSpace ? "END-OF-LOG: " : "END-OF-LOG:")
        return lines.joined(separator: "\n") + "\n"
    }

    /// The row with the grid squares that were its exchange in the location
    /// columns, where the mode sends one (`GridExchange`). My own is the
    /// station profile's; without one my location stands.
    private static func withGrids(_ q: QSO, station: StationProfile, contest: ContestDefinition) -> QSO {
        guard let rcvd = contest.gridExchange?.reading(q.rcvd, rawMode: q.rawMode) else { return q }
        var q = q
        if let mine = GridExchange.square(station.gridLocator) { q.sent[ExchangeElementID.location] = mine }
        if let theirs = rcvd[ExchangeElementID.grid] { q.rcvd[ExchangeElementID.location] = theirs }
        return q
    }

    /// The rows the file lists, in time order: every row, or, where
    /// `CabrilloSpec.omitsExcludedRawModes` is set, every row but those in a
    /// raw mode the contest bars by name, matched as the engine matches them
    /// (`ContestDefinition.barredRawModes`). Such a row scores nothing either
    /// way, so the claimed score is the same. Never a row whose received
    /// exchange lacks an element its worked side must send
    /// (`ContestDefinition.missingRequiredReceived`) — it earns no credit, and
    /// a line with blanks is not a contact the sponsor can check; the ADIF
    /// keeps it (Tom's decision (b), 2026-12-06).
    static func writtenRows(_ log: ContestLog, contest: ContestDefinition) -> [QSO] {
        var rows = log.qsos.sortedChronologically()
        if contest.cabrillo.omitsExcludedRawModes {
            let barred = contest.barredRawModes
            rows = rows.filter { !barred.contains($0.rawMode.uppercased()) }
        }
        return rows.filter { row in
            guard let worked = ScoreEngine.workedSideID(of: row, contest: contest) else { return true }
            return contest.missingRequiredReceived(in: row.rcvd, workedSide: worked, rawMode: row.rawMode).isEmpty
        }
    }

    /// The `PartyDefinition` overload: lower, then export on the model.
    static func export(log: ContestLog, party: PartyDefinition, score: ScoreEngine.ScoreBreakdown) -> String {
        export(log: log, contest: PartyLowering.lowered(party), score: score)
    }

    /// The contest a log's Cabrillo file is written for, or nil where there
    /// is none to write: the party, lowered — every party has a Cabrillo
    /// submission — else the standalone contest where its spec says the
    /// sponsor takes one (`CabrilloSpec.submittable`; POTA's and a special
    /// event's say not). The window asks this once for the menu item and
    /// once for the export, so the two cannot disagree.
    static func submittedContest(party: PartyDefinition?, standalone: ContestDefinition?) -> ContestDefinition? {
        if let party { return PartyLowering.lowered(party) }
        guard let standalone, standalone.cabrillo.submittable else { return nil }
        return standalone
    }

    /// The window's export: the log's Cabrillo file, or nil where its
    /// contest has none (`submittedContest`).
    static func export(log: ContestLog, party: PartyDefinition?, standalone: ContestDefinition?,
                       score: ScoreEngine.ScoreBreakdown) -> String? {
        submittedContest(party: party, standalone: standalone).map { export(log: log, contest: $0, score: score) }
    }

    /// `LOCATION:` per `CabrilloSpec.location`. `.state`: `homeLocation` for
    /// an entrant on the first-listed side (a party's primary state, however
    /// many counties they sit on) — or, where `homeSideWritesSentToken` is
    /// set, that entrant's own token: the one their first contact sent, else
    /// their location setting's (NYQP's county) — else the entrant's sent
    /// location token, resolved to its group where the token has one (a
    /// county to its state), else `exchangeDefaults["state"]`, else `DX`.
    /// `.entrantToken`: the sent token verbatim — else, for a contest whose
    /// exchange has no location element or whose entrant sends a member
    /// number in it, the station profile's state or province — else `DX`.
    /// `.section`: the
    /// sent section, else `exchangeDefaults["section"]`, else `DX`.
    /// Byte-identical to `MyLocation.entrantToken` for every party but NYQP.
    ///
    /// The element ids `location` and `section` are the parties' and the
    /// spec's own. A contest that names its element something else is read
    /// by what the element is — the token this side sends from the
    /// `sections` set for `.section`; from `usStates` or `provinces` for
    /// `.state`, and only where the contest has no `location` element at all
    /// (`setupToken(ownedBy:)`) — before the station profile's defaults.
    static func location(log: ContestLog, contest: ContestDefinition) -> String {
        let side = contest.resolvedSideID(log.sideID)
        // A member number in the location slot (CWT) is what the entrant
        // sends, not where they are — it never names a `LOCATION:`.
        let sentToken = log.sentExchange[ExchangeElementID.location]?.first?.uppercased()
        let sentLocation = sentToken.flatMap { token -> String? in
            sendsMemberNumber(contest) && PartyDefinition.isMemberNumber(token) ? nil : token
        }
        switch contest.cabrillo.location {
        case .entrantToken:
            if let sentLocation { return sentLocation }
            // A contest that exchanges no location at all (MST) has no sent
            // token to write — the station profile's own state or province
            // is the only thing the entrant has said about where they are.
            if !contest.exchange.contains(where: { $0.id == ExchangeElementID.location }) || sendsMemberNumber(contest),
               !log.station.stateProvince.isEmpty {
                return log.station.stateProvince.uppercased()
            }
            return "DX"
        case .state:
            let onHomeSide = side == contest.sides.first?.id
            if onHomeSide, contest.cabrillo.homeSideWritesSentToken, let token = firstContactLocation(log) ?? sentLocation {
                return token
            }
            if onHomeSide, let home = contest.cabrillo.homeLocation { return home }
            if let token = sentLocation { return group(of: token, contest: contest, side: side) ?? token }
            if !contest.exchange.contains(where: { $0.id == ExchangeElementID.location }),
               let token = setupToken(ownedBy: ["usStates", "provinces"], log: log, contest: contest, side: side) {
                return token
            }
            if let state = log.station.exchangeDefaults["state"], !state.isEmpty { return state.uppercased() }
            return "DX"
        case .section:
            if let section = log.sentExchange["section"]?.first, !section.isEmpty { return section.uppercased() }
            if let section = setupToken(ownedBy: ["sections"], log: log, contest: contest, side: side) { return section }
            if let section = log.station.exchangeDefaults["section"], !section.isEmpty { return section.uppercased() }
            return "DX"
        }
    }

    /// The value Contest Setup holds for the first token element this side
    /// sends from one of `sets`, when that value really is a token of one of
    /// them — a W/VE entrant's state in a contest whose element is `qth`, an
    /// entrant's section in one whose element is `sect`. Nil when the side
    /// sends no such element, or Setup holds nothing for it.
    private static func setupToken(ownedBy sets: Set<String>, log: ContestLog, contest: ContestDefinition,
                                  side: String) -> String? {
        for element in contest.sentElements(for: side) where element.kind == .token {
            let sending = (element.sentBy[side]?.sets ?? []).filter(sets.contains)
            guard !sending.isEmpty else { continue }
            let value = ContestEntryForm.sentValue(of: element, log: log)
            guard !value.isEmpty else { continue }
            if sending.contains(where: { contest.tokenSet(id: $0)?.accepts(value) ?? false }) { return value }
        }
        return nil
    }

    /// Whether the contest's location slot may carry a member number.
    private static func sendsMemberNumber(_ contest: ContestDefinition) -> Bool {
        contest.exchange.first { $0.id == ExchangeElementID.location }?
            .sentBy.values.contains { ($0.sets ?? []).contains(ExchangeValidator.memberNumberSet) } ?? false
    }

    /// The location token the log's first contact sent, in time order — the
    /// first county a mobile activated. Nil for a log with no contacts.
    private static func firstContactLocation(_ log: ContestLog) -> String? {
        guard let token = log.qsos.sortedChronologically().first?.sent[ExchangeElementID.location], !token.isEmpty else {
            return nil
        }
        return token.uppercased()
    }

    /// The group of a sent location token — a county's state — if the set that
    /// owns it carries groups; nil for a state, province, DX or unknown token.
    private static func group(of token: String, contest: ContestDefinition, side: String) -> String? {
        guard let element = contest.exchange.first(where: { $0.id == ExchangeElementID.location }) else { return nil }
        for setID in element.setsSent(by: [side]) {
            if let set = contest.tokenSet(id: setID), let t = set.token(for: token) { return t.group }
        }
        return nil
    }

    static func categoryMode(_ qsos: [QSO]) -> String {
        let classes = Set(qsos.map(\.modeClass))
        if classes.count > 1 { return "MIXED" }
        switch classes.first {
        case .cw: return "CW"
        case .phone: return "SSB"
        case .digital: return "RTTY"
        case nil: return "MIXED"
        }
    }

    static func cabrilloMode(_ rawMode: String) -> String {
        switch rawMode.uppercased() {
        case "FM": "FM"
        case "RTTY": "RY"
        default:
            switch ModeClass.classify(rawMode: rawMode) {
            case .cw: "CW"
            case .phone: "PH"
            case .digital: "DG"
            }
        }
    }

    private static let dateFormatter: DateFormatter = {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd HHmm"
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_US_POSIX")
        return f
    }()

    /// One QSO line: the fixed columns, my sent elements, the worked call, the
    /// received elements (the call echo among them, padded to the call
    /// column's 13), and the transmitter column where the contest has one
    /// (`0`, unless a team's station said it was the other one).
    static func qsoLine(_ q: QSO, myCall: String, contest: ContestDefinition, side: String) -> String {
        // At 50 MHz and up the column is the band, not the frequency — the
        // Cabrillo specification's rule (`Band.cabrilloDesignator`).
        let freq = q.band.cabrilloDesignator ?? String(q.freqKHz ?? q.band.defaultFreqKHz)
        let mode = cabrilloMode(q.rawMode)
        let when = dateFormatter.string(from: q.timestampUTC)
        let mine = myCall.uppercased(), theirs = q.call.uppercased()
        var line = "QSO: " + freq.leftPadded(to: 5) + " " + mode.padded(to: 2) + " " + when + " " + mine.padded(to: 13)
        line += columns(for: contest.sentElements(for: side), values: q.sent, call: mine, modeClass: q.modeClass, contest: contest)
        line += " " + theirs.padded(to: 13)
        line += columns(for: contest.receivedElements(for: side, includingCallEcho: true), values: q.rcvd, call: theirs,
                        modeClass: q.modeClass, contest: contest)
        if contest.cabrillo.transmitterColumn { line += " \(q.transmitter ?? 0)" }
        return line
    }

    /// The columns for one side of the line: `" " + value.padded(to: width)`
    /// per element in spec order. A `callEcho` writes the side's call, padded
    /// to 13. An element that is not `required` writes nothing at all when its
    /// value is empty (the member-or-power element, absent for a QRO
    /// station). Where the spec has no `rst`/`serial`/`name` element and
    /// `reportColumn` is set, the row's report — or the mode's default report
    /// — leads, in the generic template's ex1 slot.
    private static func columns(for elements: [ExchangeElement], values: [String: String], call: String,
                                modeClass: ModeClass, contest: ContestDefinition) -> String {
        var out = ""
        if contest.cabrillo.reportColumn,
           !elements.contains(where: { $0.kind == .rst || $0.kind == .serial || $0.kind == .name }) {
            out += " " + (values[ExchangeElementID.rst] ?? modeClass.defaultRST).uppercased().padded(to: 3)
        }
        for element in elements {
            if element.kind == .callEcho {
                // Sweepstakes' line carries each call once, in the call
                // column the line already has (`callEchoColumn: false`).
                if contest.cabrillo.callEchoColumn { out += " " + call.padded(to: 13) }
                continue
            }
            let value = (values[element.id] ?? "").uppercased()
            if value.isEmpty && !element.required { continue }
            out += " " + value.padded(to: element.cabrilloWidth)
        }
        return out
    }

    // MARK: The row-driven ex1 element (kept for `ExchangeSummary`)

    /// The ex1 element: name → QSO number → signal report, driven by the
    /// row's own data. The exporter no longer builds its line this way — the
    /// exchange spec does — but `ExchangeSummary` still summarises a row's
    /// exchange with it, and generalising that view is phase 2.
    ///
    /// A name owns the slot wherever it exists — NAQP's and MNQP's own log
    /// templates put it there (`AC0W BILL MOW`) — and no bundled party carries
    /// more than one of the three.
    static func exchangeElement(name: String?, serial: Int?, rst: String) -> String {
        if let name, !name.isEmpty { return name.uppercased() }
        return exchangeNumber(serial: serial, rst: rst)
    }

    /// The numeric exchange element: a QSO number where the party sends one
    /// (CQP), otherwise the signal report.
    ///
    /// No leading zeros — CQP: "It is unnecessary to send leading zeros in the
    /// QSO number."
    static func exchangeNumber(serial: Int?, rst: String) -> String {
        serial.map(String.init) ?? rst
    }
}

extension String {
    func padded(to width: Int) -> String {
        count >= width ? self : self + String(repeating: " ", count: width - count)
    }

    func leftPadded(to width: Int) -> String {
        count >= width ? self : String(repeating: " ", count: width - count) + self
    }
}
