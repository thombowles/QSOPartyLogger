import Foundation

// What a contact WSJT-X reports as logged becomes in the open log, what a
// station seen calling CQ is worth to that log, and the one line that says when
// these contacts earn nothing in it. Pure: no UI, no socket.
//
// The rule is the owner's "as received" (design 2026-12-06, "Logging"): a row
// carries what WSJT-X received — the report, and the grid when there was one —
// and nothing remembered or guessed. No county, state, name or serial is
// written for the other station. The one exception is its park, which FT8 has no
// room for: the park pota.app recently spotted the station at (owner's rule,
// 2026-12-23), handed in by the caller. This station's own facts (its parks,
// its sent location, its run/S&P posture) are stamped as for a typed contact.
//
// Everything here arrives from another program, so nothing may trap: what
// cannot be placed in the log is refused with a sentence the operator can act on.

enum DigitalContact {

    /// `Error` because `Result` requires it of its failure type.
    enum Refusal: Error, Equatable, Sendable {
        /// "14.999 MHz is outside every band this app logs"
        case noBand(hz: UInt64)
        case emptyCall
        /// A contact with no mode cannot be filed under a mode class, and the
        /// app will not guess one.
        case emptyMode

        var reason: String {
            switch self {
            case .noBand(let hz):
                "\(String(format: "%.3f", Double(hz) / 1_000_000)) MHz is outside every band this app logs"
            case .emptyCall:
                "A contact came with no callsign, so it was not logged; log it by hand if it was made."
            case .emptyMode:
                "A contact came with no mode, so it was not logged; log it by hand if it was made."
            }
        }
    }

    // MARK: Rows

    /// The rows a WSJT-X logged contact becomes in this log. One row, or one per
    /// county on a county line. `theirPark` is where the board has the station.
    static func rows(for qso: WSJTXLoggedQSO, log: ContestLog, contest: ContestDefinition,
                     theirPark: String? = nil)
        -> Result<[QSO], Refusal> {
        let call = normalizedCall(qso.dxCall)
        guard !call.isEmpty else { return .failure(.emptyCall) }
        let mode = normalizedMode(qso.mode)
        guard !mode.isEmpty else { return .failure(.emptyMode) }
        guard let band = band(forHz: qso.txFrequencyHz) else {
            return .failure(.noBand(hz: qso.txFrequencyHz))
        }
        return .success(build(
            call: call, grid: normalizedGrid(qso.dxGrid), band: band, rawMode: mode,
            freqKHz: Band.wholeKHz(Double(qso.txFrequencyHz) / 1000),
            reportSent: trimmed(qso.reportSent), reportReceived: trimmed(qso.reportReceived),
            notes: exchangeNote(sent: qso.exchangeSent, received: qso.exchangeReceived),
            time: qso.timeOff, theirPark: theirPark, log: log, grids: contest.gridExchange))
    }

    /// The one builder for a logged row and for a decode's probe row, so the
    /// colour can only ever describe the row that would be written.
    ///
    /// My side is built as `EntryFlow.logContact` / `logStandaloneContact`
    /// build it: a log with a sent location goes through `CountyLineExpander`
    /// (one row per county, one `groupID`), any other log makes one row. No
    /// serial is assigned — none went out on the air — and neither is the
    /// log's sent name or member element, for the same reason.
    private static func build(call: String, grid: String?, band: Band, rawMode: String, freqKHz: Int?,
                              reportSent: String, reportReceived: String, notes: String?,
                              time: Date, theirPark: String?, log: ContestLog, grids: GridExchange?) -> [QSO] {
        let modeClass = ModeClass.classify(rawMode: rawMode)
        let myParks = log.myPotaRefs.isEmpty ? nil : log.myPotaRefs
        let myLocs = (log.sentExchange[ExchangeElementID.location] ?? []).filter { !$0.isEmpty }
        let rows: [QSO]
        if myLocs.isEmpty {
            rows = [QSO(timestampUTC: time, call: call, band: band, modeClass: modeClass, rawMode: rawMode,
                        freqKHz: freqKHz, sent: [ExchangeElementID.rst: reportSent],
                        rcvd: [ExchangeElementID.rst: reportReceived],
                        myPotaRefs: myParks, posture: log.operatingMode)]
        } else {
            rows = CountyLineExpander.expand(
                entry: .init(call: call, rstSent: reportSent, rstRcvd: reportReceived,
                             myPotaRefs: myParks, band: band, modeClass: modeClass, rawMode: rawMode,
                             freqKHz: freqKHz, timestampUTC: time, posture: log.operatingMode),
                myLocs: myLocs,
                // Their location was not received: one empty value, which the
                // row's maps store as absent.
                theirLocs: [""])
        }
        return rows.map { row in
            var row = row
            if let grid { row.rcvd[ExchangeElementID.grid] = grid }
            // Where the grid is the exchange, it is the location as well.
            if let grids, grids.covers(rawMode), let square = grid.flatMap(GridExchange.square) { row.theirLoc = square }
            row.theirPotaRefs = theirPark.map { [$0] }
            row.notes = notes
            return row
        }
    }

    // MARK: The verdict for a caller

    struct Verdict: Equatable, Sendable {
        var status: SpotStatus
        /// What a needed caller is needed for, where there is more to say
        /// than "new mult": "new state TX", "new park US-3012".
        var need: String?

        static let unworked = Verdict(status: .unworked)
    }

    /// The W1AW states a log is chasing: ARRL's rules, and the states it has.
    struct StateChase {
        let award: W1AWAward
        let worked: [String]

        /// Nil unless the log is an event log already chasing the award — the
        /// same test the sidebar's W1AW STATES section is drawn by.
        init?(log: ContestLog, contest: ContestDefinition, award: W1AWAward? = .shared) {
            guard contest.family == .specialEvent, let award,
                  let states = W1AWStates.tally(log: log, award: award) else { return nil }
            self.award = award
            worked = states.worked
        }
    }

    static func status(call: String, grid: String?, theirPark: String? = nil, band: Band, rawMode: String,
                       log: ContestLog, contest: ContestDefinition,
                       multiplierKeys: Set<ScoreEngine.MultKey>,
                       worked: (QSO) -> Bool) -> SpotStatus {
        verdict(call: call, grid: grid, theirPark: theirPark, band: band, rawMode: rawMode, log: log,
                contest: contest, multiplierKeys: multiplierKeys, worked: worked).status
    }

    /// What the open log says about answering this caller. `worked` is the
    /// caller's dupe test.
    ///
    /// Asked of the probe row an answered CQ would become (`build`, the same
    /// builder as `rows(for:)`): this call, this band and mode, the decode's
    /// grid, and nothing else received. A county the app remembers for the
    /// call is never consulted, so a decode is red only where the multiplier
    /// comes from what FT8 carries, or from the park the row would be given.
    /// A W1AW state the log is chasing (`states`) is needed the same way: the
    /// callsign alone names it.
    static func verdict(call: String, grid: String?, theirPark: String? = nil, band: Band, rawMode: String,
                        log: ContestLog, contest: ContestDefinition,
                        multiplierKeys: Set<ScoreEngine.MultKey>, states: StateChase? = nil,
                        now: Date = Date(), worked: (QSO) -> Bool) -> Verdict {
        let call = normalizedCall(call)
        let mode = normalizedMode(rawMode)
        guard !call.isEmpty, !mode.isEmpty else { return .unworked }
        let rows = build(call: call, grid: grid.flatMap(normalizedGrid), band: band, rawMode: mode,
                         freqKHz: nil, reportSent: "", reportReceived: "", notes: nil,
                         time: now, theirPark: theirPark, log: log, grids: contest.gridExchange)
        guard let probe = rows.first else { return .unworked }
        if worked(probe) { return Verdict(status: .worked) }
        // A valid row, by the engine's own classification: an allowed mode, a
        // worked side this entrant may work, nothing required missing.
        guard counts(probe, log: log, contest: contest) else { return .unworked }
        if let states, let state = states.award.newState(from: probe, worked: states.worked) {
            return Verdict(status: .neededMultiplier, need: "new state \(state)")
        }
        if let theirPark, ScoreEngine.wouldAddPark([theirPark], contest: contest, current: multiplierKeys) {
            return Verdict(status: .neededMultiplier, need: "new park \(theirPark)")
        }
        let needed = ScoreEngine.wouldAddMultiplier(
            received: [probe.rcvd], call: probe.call, band: band, modeClass: probe.modeClass, rawMode: probe.rawMode,
            log: log, contest: contest, current: multiplierKeys)
        return Verdict(status: needed ? .neededMultiplier : .unworked)
    }

    // MARK: The notice

    /// nil when an FT8 contact would be credited; else the notice line.
    ///
    /// A mode the contest bars or does not run gets the radio bar's own words
    /// (`ModeCatalog.refusal`). Otherwise the line appears when a row carrying
    /// only a report would be out of scope against every side this entrant
    /// may work — the engine's `missingRequiredReceived`, asked per side,
    /// because no particular caller is in view.
    static func notice(rawMode: String, log: ContestLog, contest: ContestDefinition,
                       contestName: String) -> String? {
        let mode = normalizedMode(rawMode)
        guard !mode.isEmpty else { return nil }
        let probe = QSO(call: "", band: contest.bands.first ?? .m20,
                        modeClass: ModeClass.classify(rawMode: mode), rawMode: mode,
                        sent: [:], rcvd: [:])
        guard modeIsCredited(probe, log: log, contest: contest) else {
            return ModeCatalog.refusal(of: mode, contestName: contestName)
        }
        // FT8 sends no park, so where the contest counts them a contact made
        // from outside one needs the board's, or waits for it by hand.
        if let parks = ScoreEngine.listedParks(contest), ParkRules.listed(log.myPotaRefs, in: parks).isEmpty {
            return "\(contestName): \(mode) contacts need a park to earn credit: filled in when pota.app spotted them in the last 30 minutes, else add it to the row"
        }
        let side = contest.resolvedSideID(log.sideID)
        // The grid is the exchange: nothing is missing, unless this entrant
        // needs a home station and no list of squares says which are.
        if let grids = contest.gridExchange, grids.covers(mode) {
            let homeOnly = contest.workableSides(for: side) == contest.sides.first.map { [$0.id] }
            if !homeOnly || !grids.homeGrids.isEmpty { return nil }
        }
        let credited = contest.workableSides(for: side).contains {
            contest.missingRequiredReceived(in: probe.rcvd, workedSide: $0).isEmpty
        }
        return credited ? nil : "\(contestName): \(mode) contacts log as received and earn no credit"
    }

    // MARK: Frequency

    /// The band a frequency belongs to, to the nearest kilohertz — `Band`'s
    /// own lookup. nil for a frequency no band owns.
    static func band(forHz hz: UInt64) -> Band? {
        Band.from(freqKHz: Double(hz) / 1000)
    }

    // MARK: Helpers

    /// The engine's classification of a one-row log holding the probe — the
    /// same fold that scores the log, so the verdict cannot drift from it.
    private static func classified(_ probe: QSO, log: ContestLog, contest: ContestDefinition)
        -> ScoreEngine.Classified {
        var single = log
        single.qsos = [probe]
        return ScoreEngine.classify(log: single, contest: contest)
    }

    private static func counts(_ probe: QSO, log: ContestLog, contest: ContestDefinition) -> Bool {
        classified(probe, log: log, contest: contest).contestRows.contains { $0.id == probe.id }
    }

    private static func modeIsCredited(_ probe: QSO, log: ContestLog, contest: ContestDefinition) -> Bool {
        !classified(probe, log: log, contest: contest).invalidRowIDs.contains(probe.id)
    }

    private static func trimmed(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    private static func normalizedCall(_ call: String) -> String {
        trimmed(call).uppercased()
    }

    private static func normalizedMode(_ mode: String) -> String {
        trimmed(mode).uppercased()
    }

    /// A Maidenhead square or subsquare ("FN42", "FN42ab"), field and square
    /// upper-cased and subsquare lower-cased; nil for anything else. "RR73" is
    /// a sign-off, never a grid, as WSJT-X's own messages use it.
    static func normalizedGrid(_ text: String) -> String? {
        let t = trimmed(text)
        let u = Array(t.uppercased().unicodeScalars.map(\.value))
        guard u.count == 4 || u.count == 6, t.uppercased() != "RR73" else { return nil }
        let field: ClosedRange<UInt32> = 0x41...0x52, digit: ClosedRange<UInt32> = 0x30...0x39
        let sub: ClosedRange<UInt32> = 0x41...0x58
        guard field.contains(u[0]), field.contains(u[1]), digit.contains(u[2]), digit.contains(u[3]) else {
            return nil
        }
        if u.count == 4 { return t.uppercased() }
        guard sub.contains(u[4]), sub.contains(u[5]) else { return nil }
        let upper = t.uppercased()
        return String(upper.prefix(4)) + upper.suffix(2).lowercased()
    }

    /// WSJT-X's Exchange sent / received strings, verbatim, when it supplies
    /// any (its special operating activities). Never matched against the log's
    /// exchange: that is per-party modelling this design defers.
    private static func exchangeNote(sent: String, received: String) -> String? {
        let parts = [(label: "sent", text: trimmed(sent)), (label: "received", text: trimmed(received))]
            .filter { !$0.text.isEmpty }
            .map { "\($0.label) \($0.text)" }
        return parts.isEmpty ? nil : "WSJT-X exchange — " + parts.joined(separator: ", ")
    }
}
