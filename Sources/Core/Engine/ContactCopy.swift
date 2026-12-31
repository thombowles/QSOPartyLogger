import Foundation

/// What a contact logged in one open log becomes in another.
///
/// On a weekend with several parties running, an operator has one log open
/// in-state and others out-of-state — Texas in-state with Washington's Salmon
/// Run out-of-state. A Washington station worked for the Salmon Run is also a
/// Texas QSO Party contact: an in-state station works all comers, and `WA` is
/// a state. This answers, without touching a document, *given this contact in
/// this source log, what rows — if any — belong in that target log?*
///
/// Nothing here guesses a sponsor's rule. Whether the target can take the
/// contact is read from the target party's own definition — its bands, its
/// modes, its schedule, its exchange, its location tokens through the same
/// `ExchangeParser` the entry row uses, its dupes through `DupeChecker`.
///
/// The copy's rows carry the original's `groupID`: the field already means
/// "one on-air contact", which is exactly what the two are, and it is what
/// lets `LogLinker` find a copy again after both logs were closed and
/// reopened. Design: docs/superpowers/specs/2026-12-02-linked-contest-copies-design.md
enum ContactCopy {

    /// Why a contact that could have been copied was not.
    enum Skip: Equatable, Sendable {
        /// The state token the target refused; "" when a county-line
        /// original's counties lie in more than one state.
        case stateNotAccepted(String)
        /// The target's exchange carries an element the source log never
        /// copied — `ExchangeElementID.serial`, `.name` or `.member`.
        case needsExchange(String)
        case bandNotRun(Band)
        /// The raw mode.
        case modeNotRun(String)
        /// The target party is on this weekend and off the air at that moment.
        case notRunning
        /// The target log's own contacts are days from this one: it is the
        /// log of another weekend — last week's, last year's — left open.
        case otherEvent
        case dupe(band: Band, modeClass: ModeClass)
    }

    enum Decision: Equatable, Sendable {
        /// Not a source, not a host, a different station, or no county to
        /// translate. Nothing is shown for these.
        case notApplicable
        case skip(Skip)
        case copy(rows: [QSO], state: String)
    }

    /// How far outside a scheduled window a contact may fall and still be
    /// read as "this party is on this weekend, just not right now". Further
    /// than this, the bundled schedule is for another date — a stale year, or
    /// practice — and says nothing about the contact.
    static let offPeriodMargin: TimeInterval = 24 * 3600

    /// How far a contact may be from the nearest row already in the target
    /// log and still belong to the same event. A party weekend spans two
    /// days; last weekend's log is five or more away.
    static let sameEventSpan: TimeInterval = 72 * 3600

    // MARK: Roles

    /// A log contacts are copied *from*: an out-of-state entry in a party that
    /// has a home region, so its received locations are that region's counties.
    static func isSource(_ log: ContestLog, party: PartyDefinition) -> Bool {
        party.hasHomeRegion && !log.myLocation.isInState
    }

    /// A log contacts are copied *into*: an in-state entry, which works all
    /// comers, with at least one county to send.
    static func isHost(_ log: ContestLog, party: PartyDefinition) -> Bool {
        party.hasHomeRegion && log.myLocation.isInState && !sentCounties(log).isEmpty
    }

    /// Whether two logs are a source and its host at all: the roles, and
    /// the same station in both. Says nothing about any one contact.
    static func isPair(
        source: ContestLog, sourceParty: PartyDefinition,
        target: ContestLog, targetParty: PartyDefinition
    ) -> Bool {
        guard isSource(source, party: sourceParty), isHost(target, party: targetParty) else { return false }
        let mine = source.station.callsign.trimmingCharacters(in: .whitespaces)
        let theirs = target.station.callsign.trimmingCharacters(in: .whitespaces)
        return !mine.isEmpty && mine.caseInsensitiveCompare(theirs) == .orderedSame
    }

    private static func sentCounties(_ log: ContestLog) -> [String] {
        log.myLocation.sentExchanges.filter { !$0.isEmpty }
    }

    // MARK: The decision

    /// `rows` are every row of one contact (one `groupID`) in `source`.
    /// `checkingDupes: false` is the re-check after an edit: a copy that
    /// already exists is not asked whether it would be a dupe of itself or
    /// of a later contact.
    static func decide(
        contact rows: [QSO],
        source: ContestLog, sourceParty: PartyDefinition,
        target: ContestLog, targetParty: PartyDefinition,
        checkingDupes: Bool = true
    ) -> Decision {
        guard let first = rows.first,
              isPair(source: source, sourceParty: sourceParty, target: target, targetParty: targetParty)
        else { return .notApplicable }

        let countyAbbrs = Set(sourceParty.counties.map(\.abbr))
        let counties = rows.map { $0.theirLoc.uppercased() }
        guard counties.allSatisfy(countyAbbrs.contains) else { return .notApplicable }

        let states = Set(counties.map { sourceParty.state(forCounty: $0).uppercased() })
        guard states.count == 1, let state = states.first else { return .skip(.stateNotAccepted("")) }
        guard case .success(let parsed) = ExchangeParser.parse(state, party: targetParty, role: .inState),
              !parsed.isInStateCounties, let token = parsed.locations.first
        else { return .skip(.stateNotAccepted(state)) }

        if targetParty.exchangeIncludesSerial { return .skip(.needsExchange(ExchangeElementID.serial)) }
        if targetParty.exchangeIncludesName { return .skip(.needsExchange(ExchangeElementID.name)) }
        if targetParty.memberExchange != nil { return .skip(.needsExchange(ExchangeElementID.member)) }

        guard targetParty.validBands.contains(first.band) else { return .skip(.bandNotRun(first.band)) }

        guard targetParty.allowedModeClasses.contains(first.modeClass),
              !targetParty.excludedRawModes.contains(where: {
                  $0.caseInsensitiveCompare(first.rawMode) == .orderedSame
              })
        else { return .skip(.modeNotRun(first.rawMode)) }

        if inOffPeriod(first.timestampUTC, schedule: targetParty.scheduleWindows(around: first.timestampUTC)) {
            return .skip(.notRunning)
        }

        // A log whose own contacts are days from this one is another
        // weekend's, left open as a tab — finished, perhaps not yet sent in.
        // Nothing is written into it. An empty log has no date to be from.
        let others = target.qsos.filter { $0.groupID != first.groupID }
        if let nearest = others.map({ abs($0.timestampUTC.timeIntervalSince(first.timestampUTC)) }).min(),
           nearest > sameEventSpan {
            return .skip(.otherEvent)
        }

        let myLocs = sentCounties(target)
        if checkingDupes {
            let dupes = DupeChecker.existingDupePairs(
                call: first.call, band: first.band, modeClass: first.modeClass, rawMode: first.rawMode,
                myLocs: myLocs, theirLocs: [token], log: others, rule: PartyLowering.lowered(targetParty).dupe
            )
            if !dupes.isEmpty { return .skip(.dupe(band: first.band, modeClass: first.modeClass)) }
        }

        let myParks = target.myPotaRefs
        let copies = myLocs.map { myLoc in
            var copy = QSO(
                groupID: first.groupID,
                timestampUTC: first.timestampUTC,
                call: first.call,
                band: first.band,
                modeClass: first.modeClass,
                rawMode: first.rawMode,
                freqKHz: first.freqKHz,
                sent: [ExchangeElementID.rst: first.rstSent, ExchangeElementID.location: myLoc],
                rcvd: [ExchangeElementID.rst: first.rstRcvd, ExchangeElementID.location: token],
                myPotaRefs: myParks.isEmpty ? nil : myParks,
                theirPotaRefs: first.theirPotaRefs,
                posture: first.posture,
                notes: first.notes
            )
            copy.operatorCall = first.operatorCall
            return copy
        }
        return .copy(rows: copies, state: token)
    }

    /// Whether `date` falls where the party is on this weekend but off the
    /// air: outside every window, yet within `offPeriodMargin` of one. No
    /// schedule, a moment inside a window, and a moment far from every window
    /// all answer false.
    static func inOffPeriod(_ date: Date, schedule: [PartyDefinition.ScheduleWindow]?) -> Bool {
        guard let schedule, !schedule.isEmpty else { return false }
        if schedule.contains(where: { $0.start <= date && date < $0.end }) { return false }
        return schedule.contains { window in
            let untilStart = window.start.timeIntervalSince(date)
            let sinceEnd = date.timeIntervalSince(window.end)
            return (untilStart > 0 && untilStart <= offPeriodMargin)
                || (sinceEnd >= 0 && sinceEnd <= offPeriodMargin)
        }
    }

    // MARK: Shared facts

    /// What an original and its copy have in common — the on-air facts an
    /// edit to either one carries to the other. Locations are not among them:
    /// one side holds a county, the other its state.
    struct SharedFacts: Equatable, Sendable {
        var call: String
        var band: Band
        var modeClass: ModeClass
        var rawMode: String
        var freqKHz: Int?
        var timestampUTC: Date
        var rstSent: String
        var rstRcvd: String
        var operatorCall: String?
    }

    static func sharedFacts(of row: QSO) -> SharedFacts {
        SharedFacts(
            call: row.call, band: row.band, modeClass: row.modeClass, rawMode: row.rawMode,
            freqKHz: row.freqKHz, timestampUTC: row.timestampUTC,
            rstSent: row.rstSent, rstRcvd: row.rstRcvd, operatorCall: row.operatorCall
        )
    }

    static func applying(_ facts: SharedFacts, to row: QSO) -> QSO {
        var changed = row
        changed.call = facts.call
        changed.band = facts.band
        changed.modeClass = facts.modeClass
        changed.rawMode = facts.rawMode
        changed.freqKHz = facts.freqKHz
        changed.timestampUTC = facts.timestampUTC
        changed.rstSent = facts.rstSent
        changed.rstRcvd = facts.rstRcvd
        changed.operatorCall = facts.operatorCall
        return changed
    }

    // MARK: The notice

    /// The notice strip's line for one target. `nil` for `.notApplicable`.
    /// `removed: true` words a copy taken out after an edit to its original.
    static func noticeText(_ decision: Decision, targetLabel: String, removed: Bool = false) -> String? {
        switch decision {
        case .notApplicable:
            return nil
        case .copy(_, let state):
            return "Also logged in \(targetLabel) as \(state)"
        case .skip(let reason):
            let lead = removed ? "Removed from \(targetLabel)" : "Not copied to \(targetLabel)"
            return "\(lead) — \(reasonText(reason))"
        }
    }

    private static func reasonText(_ reason: Skip) -> String {
        switch reason {
        case .dupe(let band, let modeClass):
            "already worked there on \(band.rawValue) \(modeClass.displayName)"
        case .notRunning:
            "not on the air right now"
        case .otherEvent:
            "that log is from another date"
        case .needsExchange(let element):
            switch element {
            case ExchangeElementID.serial: "it needs a serial number"
            case ExchangeElementID.name: "it needs a name"
            default: "it needs a member number"
            }
        case .bandNotRun(let band):
            "it does not run \(band.rawValue)"
        case .modeNotRun(let rawMode):
            "it does not accept \(rawMode)"
        case .stateNotAccepted(let state):
            state.isEmpty ? "the counties are in two states" : "it does not take \(state)"
        }
    }
}
