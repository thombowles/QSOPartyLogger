import Foundation

/// The entry row's shape, computed once per contest change — which fields
/// exist, the exchange field's label, and where Space routes. For a
/// `PartyDefinition` it reproduces the row's old flag branches exactly
/// (`EntryLayoutTests` proves it per party); for a v2-only contest (POTA) it
/// derives from the exchange spec, which is what lets the row exist for a
/// contest that has no party at all. Spec 2026-08-25 §entry row, decision 12.
struct EntryLayout: Equatable {
    var showsRST: Bool
    var showsSerial: Bool
    var showsName: Bool
    var member: MemberExchange?
    var showsLocation: Bool
    var locationLabel: String
    var showsTheirPark: Bool
    /// A POTA log's park is the one field an operator fills every P2P
    /// contact, so Space reaches it there — and only there: in a party the
    /// fast path must not grow a stop (the old routing, kept).
    var theirParkInSpaceCycle: Bool
    /// The POTA row's advisory fields (operator report 1, 2026-08-25):
    /// their state — "59 Missouri" is the usual POTA exchange, so it sits
    /// in the Space cycle between the reports and the park — and a
    /// free-text note, Tab-only.
    var showsTheirState: Bool
    var showsNotes: Bool
    /// Space walks the report fields too (operator report, 2026-08-26). A
    /// party's Space skips its pre-filled 59/599 — the N1MM convention the
    /// row has always had — but a POTA report is real copy that varies per
    /// contact, so the cycle stops there.
    var rstInSpaceCycle: Bool

    /// The fields of a contest that is its own exchange spec (ARRL DX,
    /// Sweepstakes, Field Day): one per received element, in the order the
    /// exchange is sent, read off `ContestEntryForm`. Nil for every party
    /// and for POTA — and where it is set, the party's own number, name,
    /// location and member fields are all off, so no element is drawn twice.
    var contestRow: ContestRow?

    struct ContestRow: Equatable {
        /// The sent-number field's label; nil where this side sends none.
        var serialSentLabel: String?
        /// The received number, where a side this entrant works sends one.
        var serial: ContestEntryForm.Field?
        var serialRcvdLabel: String
        /// Every other received element, in send order.
        var fields: [ContestEntryForm.Field]
    }

    /// How wide a field holding `columns` characters is drawn: the row's
    /// monospaced body face at about nine points a character, plus the
    /// rounded border's insets. Four characters comes to the 58 points a
    /// report has always had, near enough.
    static func fieldWidth(columns: Int) -> CGFloat {
        max(44, CGFloat(columns) * 9 + 22)
    }

    /// `form` is the entry form of a contest that is its own exchange spec
    /// (`EntryFlow.contestForm`); nil — the default — is every party, POTA
    /// and a special event, whose rows are built exactly as they were.
    init(party: PartyDefinition?, contest: ContestDefinition?,
         form: ContestEntryForm? = nil, isActivation: Bool) {
        contestRow = nil
        if let party {
            showsRST = party.exchangeIncludesRST
            showsSerial = party.exchangeIncludesSerial
            showsName = party.exchangeIncludesName
            member = party.memberExchange
            // Every QSO party's exchange has a location; MST's has none.
            showsLocation = party.exchangeIncludesLocation
            locationLabel = Self.locationLabel(for: party)
            showsTheirPark = isActivation
            theirParkInSpaceCycle = false
            showsTheirState = false
            showsNotes = false
            rstInSpaceCycle = false
        } else if let form, form.hasExchange {
            let contest = form.contest
            let sent = contest.sentElements(for: form.side)
            // Both reports wherever either way exchanges one.
            showsRST = form.rst != nil || sent.contains { $0.kind == .rst }
            // The party's own fields are all off: the number, a name and a
            // location are elements like any other here.
            showsSerial = false
            showsName = false
            member = nil
            showsLocation = false
            locationLabel = "Exchange"
            showsTheirPark = contest.potaProgram || isActivation
            theirParkInSpaceCycle = contest.potaProgram
            showsTheirState = contest.rowShowsState
            showsNotes = contest.rowShowsNotes
            rstInSpaceCycle = contest.rowReportsInSpaceCycle
            // The number each way wears the element's own label — "Nr S" and
            // "Nr R" side by side, a bare "Nr" where only the other side
            // sends one (a W/VE entrant in the 10-Meter Contest).
            let sentNumber = sent.first { $0.isSerial(for: form.side) }
            let sentLabel = sentNumber.map { $0.kind == .serial ? "\($0.shortLabel ?? $0.label) S" : "Nr S" }
            contestRow = ContestRow(
                serialSentLabel: sentLabel,
                serial: form.serial,
                serialRcvdLabel: form.serial.map { sentLabel == nil ? $0.label : "\($0.shortLabel) R" } ?? "",
                fields: form.fields)
        } else if let contest {
            showsRST = contest.exchange.contains { $0.kind == .rst }
            showsSerial = contest.exchange.contains { $0.kind == .serial }
            showsName = contest.exchange.contains { $0.kind == .name }
            // No standalone contest carries a member element; a party's
            // comes through the branch above.
            member = nil
            showsLocation = contest.exchange.contains { $0.id == ExchangeElementID.location }
            locationLabel = "Exchange"
            showsTheirPark = contest.potaProgram || isActivation
            theirParkInSpaceCycle = contest.potaProgram
            // The contest's own row traits — POTA answers yes to all three,
            // and so does any contest that asks for them (`entryRow`).
            showsTheirState = contest.rowShowsState
            showsNotes = contest.rowShowsNotes
            rstInSpaceCycle = contest.rowReportsInSpaceCycle
        } else {
            // An unrecognised partyID: the row the bar has always drawn.
            showsRST = true
            showsSerial = false
            showsName = false
            member = nil
            showsLocation = true
            locationLabel = "Exchange"
            showsTheirPark = isActivation
            theirParkInSpaceCycle = false
            showsTheirState = false
            showsNotes = false
            rstInSpaceCycle = false
        }
    }

    /// What the exchange field asks for, in the party's own words — moved
    /// verbatim from `EntryBar.exchangeLabel`. A party with no home region
    /// has no host-state codes to hint at — every token is a peer location —
    /// and one whose multipliers are not counties must not be told they are.
    private static func locationLabel(for party: PartyDefinition) -> String {
        guard party.hasHomeRegion else {
            return party.locationAcceptsMemberNumber ? "Nr or S/P/C" : "Location"
        }
        return "\(party.countyTerm.sentenceCased)/State "
            + "(\(party.homeState) ×\(party.countyAbbrLengthHint))"
    }
}

extension EntryBar.Field {
    /// What Return reads the cursor as. Only the call and exchange fields
    /// change what it does; the signal reports and QSO numbers behave like
    /// the exchange without being it — except where the row has no exchange
    /// field at all (MST), and the received number and name *are* the
    /// exchange: sitting in one with something unreadable asks him to
    /// repeat, the way an unmatched county does.
    ///
    /// A field of a contest that is its own exchange spec — its received
    /// number among them, which is why that field is tagged `.element` and
    /// not `.serialRcvd` — is always the exchange: there is no other.
    func esmCursor(hasExchangeField: Bool) -> ESM.Cursor {
        switch self {
        case .call: .call
        case .exchange, .element: .exchange
        case .serialRcvd, .nameRcvd: hasExchangeField ? .other : .exchange
        default: .other
        }
    }

    /// Where Space moves next under `layout` — the routing that lived on the
    /// field enum as `next(includesRST:includesSerial:includesName:
    /// includesMember:)`, with one addition: a POTA layout routes into the
    /// park field where a party routes back to the call.
    ///
    /// The original rationale, kept: Call jumps straight past the pre-filled
    /// RSTs (Tab still walks them); a received QSO number is the one numeric
    /// field an operator must type every contact, so it comes first where a
    /// contest exchanges one; a received name arrives before the location on
    /// the air ("TOM TX"); the member element arrives after it ("559 NJ NR
    /// 13"), so its field trails the exchange.
    func next(layout l: EntryLayout) -> EntryBar.Field {
        // POTA's tail after the reports, in air order: the state, then the
        // park, then home (operator reports, 2026-08-26).
        let potaTail: EntryBar.Field = l.showsTheirState ? .theirState
            : l.theirParkInSpaceCycle ? .theirPark
            : .call
        // The stop after the call: the reports where the cycle walks them
        // (POTA), else the received number, the name, the exchange — or,
        // with no exchange field at all, straight to the POTA tail.
        let afterReports: EntryBar.Field = l.showsSerial ? .serialRcvd
            : l.showsName ? .nameRcvd
            : l.showsLocation ? .exchange
            : potaTail
        let afterExchange: EntryBar.Field = l.theirParkInSpaceCycle ? potaTail : .call
        switch self {
        case .call: return l.rstInSpaceCycle && l.showsRST ? .rstSent : afterReports
        // Without an RST element the report fields are not rendered at all;
        // the old router still sent this vestigial case to the exchange, and
        // the per-party equivalence test pins that verbatim.
        case .rstSent: return l.showsRST ? .rstRcvd
            : l.showsLocation ? .exchange : afterExchange
        case .rstRcvd: return afterReports
        case .serialSent: return .serialRcvd
        case .serialRcvd: return l.showsName ? .nameRcvd
            : l.showsLocation ? .exchange : afterExchange
        case .nameRcvd: return l.showsLocation ? .exchange : afterExchange
        case .exchange: return l.member != nil ? .memberRcvd : afterExchange
        case .memberRcvd: return afterExchange
        case .theirPark: return .call
        case .theirState: return l.theirParkInSpaceCycle ? .theirPark : .call
        case .notes: return .call
        // No party's row has one; a contest's routes through `next(form:)`.
        case .element: return .call
        }
    }

    /// Where Space moves next in the row of a contest that is its own
    /// exchange spec (design 2026-08-17, decision 6): from the call to the
    /// first field the station being worked sends, on through the rest, and
    /// home after the last. Which fields those are is the form's answer
    /// (`ContestEntryForm.nextSpaceStop`), for the side `workedSide` names —
    /// so in the 10-Meter Contest Space goes to the number for a DX call and
    /// to the state for a W/VE one. Tab walks every field regardless.
    ///
    /// The reports are walked only where the contest says so, sent first —
    /// the POTA row's order — and the advisory tail (state, park) follows
    /// the last stop where the contest's row has one.
    func next(form: ContestEntryForm, workedSide: String?, layout l: EntryLayout) -> EntryBar.Field {
        let tail: EntryBar.Field = l.showsTheirState ? .theirState
            : l.theirParkInSpaceCycle ? .theirPark
            : .call
        func field(_ stop: String?) -> EntryBar.Field {
            guard let stop else { return tail }
            return stop == form.rst?.id ? .rstRcvd : .element(stop)
        }
        // The first stop past the reports.
        let afterReports = field(form.nextSpaceStop(after: form.rst?.id, workedSide: workedSide))
        switch self {
        case .call:
            let first = form.nextSpaceStop(after: nil, workedSide: workedSide)
            if let first, first == form.rst?.id, l.showsRST { return .rstSent }
            return field(first)
        case .rstSent: return l.showsRST ? .rstRcvd : afterReports
        case .rstRcvd, .serialSent: return afterReports
        case .element(let id): return field(form.nextSpaceStop(after: id, workedSide: workedSide))
        default: return next(layout: l)
        }
    }
}
