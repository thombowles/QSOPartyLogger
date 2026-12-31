import Foundation

/// The entry row of a contest that is its own exchange spec — a v2
/// `ContestDefinition` no party lowers into (ARRL DX, Sweepstakes, Field
/// Day). One typed field per received element, in the order the exchange is
/// sent on the air (design 2026-08-17, decision 6), read off the contest for
/// the side the entrant is on.
///
/// Pure: no view, no document. The row, Contest Setup and the F-key macros
/// all ask this one value, so what a field accepts, what blocks logging,
/// where Space goes and what is stamped into `QSO.sent` / `QSO.rcvd` cannot
/// drift apart. A party never comes here — its row keeps `ExchangeParser`
/// and the flag-driven `EntryLayout`.
struct ContestEntryForm: Sendable {

    /// One received element as the row shows it.
    struct Field: Equatable, Identifiable, Sendable {
        /// The element id — the key of `QSO.rcvd` and of the typed values.
        let id: String
        let kind: ExchangeElement.Kind
        let label: String
        /// The label where room is short (a table column, a narrow row).
        let shortLabel: String
        /// How wide to draw it, in characters.
        let columns: Int
        let required: Bool
        /// The sides, among those the entrant may work, that send it. A field
        /// only some of them send (the 10-Meter Contest's number, which DX
        /// stations send and W/VE stations do not) is asked for only when the
        /// station in the call field is on one of them.
        let sentBy: Set<String>
        /// The call suffixes it is asked of; nil = every call.
        var onlySuffix: [String]? = nil
    }

    let contest: ContestDefinition
    /// The entrant's side, resolved against the contest's own.
    let side: String
    /// The received signal report, where any workable side sends one.
    let rst: Field?
    /// The received QSO number, where any workable side sends one.
    let serial: Field?
    /// Every other received element, in spec order. The call echo is the
    /// call field itself and has none.
    let fields: [Field]
    /// `rst`, `serial` and `fields` together, in spec order.
    let all: [Field]

    init(contest: ContestDefinition, sideID: String) {
        self.contest = contest
        let side = contest.resolvedSideID(sideID)
        self.side = side
        let workable = Set(contest.workableSides(for: side))
        let all = contest.receivedElements(for: side).map { e in
            Field(id: e.id, kind: e.kind, label: e.label, shortLabel: e.shortLabel ?? e.label,
                  columns: Self.columns(for: e), required: e.required,
                  sentBy: Set(e.sentBy.keys).intersection(workable), onlySuffix: e.onlySuffix)
        }
        self.all = all
        rst = all.first { $0.kind == .rst }
        serial = all.first { $0.kind == .serial }
        fields = all.filter { $0.kind != .rst && $0.kind != .serial }
    }

    /// Whether the row has anything to copy beyond a signal report. False for
    /// POTA and a special event, whose rows stay exactly as they were.
    var hasExchange: Bool { serial != nil || !fields.isEmpty }

    private static func columns(for e: ExchangeElement) -> Int {
        switch e.kind {
        case .rst: 4
        case .serial: 5
        case .name: 10
        case .cqZone, .ituZone: 3
        case .precedence: 2
        case .check: 3
        case .classToken: 4
        case .power: 5
        case .memberOrPower, .grid, .token: 6
        case .report: 4
        case .callEcho: 10
        }
    }

    private func element(_ id: String) -> ExchangeElement? {
        contest.exchange.first { $0.id == id }
    }

    // MARK: The station in the call field

    /// The side the station being worked is on, from its callsign and whatever
    /// has been copied so far; nil with no call, or a call no side claims.
    func workedSide(call: String, values: [String: String] = [:]) -> String? {
        let call = call.trimmingCharacters(in: .whitespaces).uppercased()
        guard !call.isEmpty else { return nil }
        let probe = QSO(call: call, band: contest.bands.first ?? .m20, modeClass: contest.modeClasses.first ?? .cw,
                        rawMode: "", sent: [:], rcvd: values)
        return ScoreEngine.workedSideID(of: probe, contest: contest)
    }

    /// Whether `field` is one the worked side sends. With no side known yet
    /// every field is a candidate.
    func applies(_ field: Field, workedSide: String?) -> Bool {
        guard let workedSide else { return true }
        return field.sentBy.contains(workedSide)
    }

    /// Whether the row draws `field` for this call: always, but for one only
    /// stations with a certain suffix send.
    func shows(_ field: Field, call: String) -> Bool { field.onlySuffix.map(call.hasSuffix(in:)) ?? true }

    /// Where Space stops after the call, as element ids in spec order: the
    /// required fields the worked side sends. The reports are skipped — they
    /// are pre-filled — unless the contest walks them. Empty when the worked
    /// side sends this entrant nothing, and then Space has nowhere to go but
    /// the call.
    func spaceStops(workedSide: String?) -> [String] {
        all.filter { field in
            if field.kind == .rst { return contest.rowReportsInSpaceCycle }
            return field.required && applies(field, workedSide: workedSide)
        }.map(\.id)
    }

    /// The stop after `current` (nil: the call field); nil means back to the call.
    func nextSpaceStop(after current: String?, workedSide: String?) -> String? {
        let stops = spaceStops(workedSide: workedSide)
        guard let current else { return stops.first }
        if let at = stops.firstIndex(of: current) {
            return at + 1 < stops.count ? stops[at + 1] : nil
        }
        // From a field the cycle does not stop at: the next stop after it in
        // spec order.
        guard let position = all.firstIndex(where: { $0.id == current }) else { return stops.first }
        return all[(position + 1)...].first { stops.contains($0.id) }?.id
    }

    // MARK: Reading the row

    enum Status: Equatable, Sendable {
        /// Nothing wrong, and not yet complete.
        case idle
        case valid
        /// The first field that cannot be read, in the validator's words.
        case invalid(String)
    }

    struct Failure: Equatable, Sendable {
        let fieldID: String
        let message: String
    }

    /// What the typed row amounts to.
    struct Reading: Equatable, Sendable {
        let workedSide: String?
        /// False when the worked side is one this entrant earns nothing from
        /// (W/VE working W/VE in ARRL DX). The contact still logs — it
        /// happened — and scores zero.
        let creditable: Bool
        /// The received exchange as it will be stored: every readable field,
        /// normalised by its kind. Unreadable and empty fields are absent.
        let rcvd: [String: String]
        let failures: [Failure]
        /// Required fields the worked side sends that are still empty.
        let missing: [String]
        let status: Status

        func failure(for fieldID: String) -> String? {
            failures.first { $0.fieldID == fieldID }?.message
        }
    }

    /// Reads the row. `values` is keyed by element id and holds text as
    /// typed — the report and the number under their own ids too. An empty
    /// report is not an error: `received(_:defaultRST:)` fills the mode's
    /// default when the contact is logged.
    func read(call: String, values: [String: String], bundle: Bundle = .main) -> Reading {
        var rcvd: [String: String] = [:]
        var failures: [Failure] = []
        for field in all {
            let raw = (values[field.id] ?? "").trimmingCharacters(in: .whitespaces)
            guard !raw.isEmpty, let element = element(field.id) else { continue }
            switch ExchangeValidator.validate(raw, element: element, contest: contest, side: side, bundle: bundle) {
            case .success(let accepted):
                // One value per field. A county line — several — belongs to
                // the party row, which expands it into rows; no contest that
                // comes here sends one.
                if accepted.count == 1 {
                    rcvd[field.id] = accepted[0]
                } else {
                    failures.append(Failure(fieldID: field.id, message: "Only one \(field.label.lowercased()) at a time."))
                }
            case .failure(let failure):
                failures.append(Failure(fieldID: field.id, message: failure.errorDescription ?? "Not a valid \(field.label.lowercased())."))
            }
        }

        let callEmpty = call.trimmingCharacters(in: .whitespaces).isEmpty
        let worked = workedSide(call: call, values: rcvd)
        let workable = contest.workableSides(for: side)
        let fieldIDs = Set(all.map(\.id))
        let missing: [String]
        if let worked {
            // The contest's own rule for a creditable row, kept to the fields
            // this entrant actually has.
            missing = contest.missingRequiredReceived(in: rcvd, workedSide: worked).filter(fieldIDs.contains)
        } else {
            // No side known: only what every workable side sends is certain.
            missing = fields.filter { $0.required && $0.sentBy.count == workable.count && rcvd[$0.id] == nil }.map(\.id)
        }

        let status: Status = if let first = failures.first {
            .invalid(first.message)
        } else if callEmpty || !missing.isEmpty {
            .idle
        } else {
            .valid
        }
        return Reading(workedSide: worked, creditable: worked.map(workable.contains) ?? true,
                       rcvd: rcvd, failures: failures, missing: missing, status: status)
    }

    /// The `QSO.rcvd` map for a contact being logged: the reading's values,
    /// with the mode's default report where the report field was left empty.
    func received(_ reading: Reading, defaultRST: String) -> [String: String] {
        var rcvd = reading.rcvd
        if let rst, rcvd[rst.id] == nil { rcvd[rst.id] = defaultRST }
        return rcvd
    }

    // MARK: What is sent

    /// The elements this side sends that are set once in Contest Setup:
    /// everything but the report, the number and the echoed call.
    static func setupElements(contest: ContestDefinition, side: String) -> [ExchangeElement] {
        let side = contest.resolvedSideID(side)
        return contest.sentElements(for: side).filter {
            $0.kind != .rst && !$0.isSerial(for: side) && $0.kind != .callEcho && $0.onlySuffix == nil
        }
    }

    /// The value the entrant sends for a Setup element: what Setup holds, else
    /// the value its category derives (Sweepstakes' precedence). An explicit
    /// value wins, so a class the category axes cannot express — Sweepstakes'
    /// School Club — can still be sent.
    static func sentValue(of element: ExchangeElement, log: ContestLog) -> String {
        let typed = (log.sentExchange[element.id]?.first ?? "").trimmingCharacters(in: .whitespaces).uppercased()
        if !typed.isEmpty { return typed }
        return element.derived?.value(for: log.categoryValues) ?? ""
    }

    /// Labels of the Setup elements this log has no value for — what must be
    /// filled before the row can send a complete exchange.
    func missingSent(log: ContestLog) -> [String] {
        Self.setupElements(contest: contest, side: side)
            .filter { $0.required && Self.sentValue(of: $0, log: log).isEmpty }
            .map(\.label)
    }

    /// The `QSO.sent` map for a contact: the report, the number, and every
    /// Setup element's value. The echoed call is not stored — the exporter
    /// writes the station's call in its column.
    func sent(log: ContestLog, rst: String, serial: Int?) -> [String: String] {
        var sent: [String: String] = [:]
        for element in contest.sentElements(for: side) {
            if element.kind != .serial, element.isSerial(for: side) {
                // In the element's own column, and as the row's number, which
                // is where the next one is counted from.
                sent[element.id] = serial.map(String.init) ?? ""
                sent[ExchangeElementID.serial] = sent[element.id]
                continue
            }
            switch element.kind {
            case .rst: sent[element.id] = rst
            case .serial: sent[element.id] = serial.map(String.init) ?? ""
            case .callEcho: continue
            default: sent[element.id] = Self.sentValue(of: element, log: log)
            }
        }
        return QSO.compact(sent)
    }

    /// Whether this side sends a QSO number.
    var sendsSerial: Bool { contest.sentElements(for: side).contains { $0.isSerial(for: side) } }

    /// Checks a value typed into Contest Setup for a sent element: a token
    /// must come from the sets *this* side sends (a W/VE entrant in ARRL DX
    /// sends a state or province, never a power), every other kind has the
    /// shape it has when received. Returns the value as it will be sent.
    static func validateSent(_ raw: String, element: ExchangeElement, contest: ContestDefinition,
                             side: String, bundle: Bundle = .main) -> Result<String, ExchangeValidator.Failure> {
        let text = raw.trimmingCharacters(in: .whitespaces).uppercased()
        guard element.kind == .token else {
            return ExchangeValidator.validate(text, element: element, contest: contest, side: side, bundle: bundle)
                .map { $0.first ?? text }
        }
        let entries: [(id: String, set: TokenSet?)] = (element.sentBy[contest.resolvedSideID(side)]?.sets ?? []).map {
            ($0, contest.tokenSet(id: $0, bundle: bundle))
        }
        let resolved = ExchangeValidator.ResolvedSets(
            entries: entries,
            accepted: entries.reduce(into: Set<String>()) { $0.formUnion($1.set?.acceptedTokens ?? []) })
        let terms = entries.map { $0.set?.term ?? $0.id }
        let hint = terms.isEmpty ? element.label.lowercased() : terms.joined(separator: " or ")
        guard !text.isEmpty else { return .failure(.empty(hint: hint)) }
        guard ExchangeValidator.owningSet(of: text, in: resolved) != nil else {
            return .failure(.invalid(text, suggestions: ExchangeValidator.suggestions(for: text, inSetOrder: entries), hint: hint))
        }
        return .success(text)
    }

    // MARK: Messages

    /// What `{EXCH}` keys: every Setup element this side sends, in the order
    /// it goes out, with the station's own call where the exchange echoes it
    /// (Sweepstakes: `A KE5CW 71 NTX`). The report, the number and the name
    /// have macros of their own.
    func exchangeMacro(log: ContestLog) -> String {
        contest.sentElements(for: side).compactMap { element -> String? in
            if element.isSerial(for: side) || element.onlySuffix != nil { return nil }
            switch element.kind {
            case .rst, .serial, .name: return nil
            case .callEcho: return log.station.callsign.trimmingCharacters(in: .whitespaces).uppercased()
            default:
                let value = Self.sentValue(of: element, log: log)
                return value.isEmpty ? nil : value
            }
        }.joined(separator: " ")
    }

    /// The sent exchange as a message template, in send order: `{RST}`,
    /// `{SERIAL}`, `{NAME}` where the side sends them, and one `{EXCH}` for
    /// everything else — `{RST} {EXCH}` for W/VE in ARRL DX, `{SERIAL}
    /// {EXCH}` in Sweepstakes, `{EXCH}` on Field Day.
    var sentTemplate: String {
        var tokens: [MacroToken] = []
        for element in contest.sentElements(for: side) where element.onlySuffix == nil {
            let token: MacroToken = switch element.isSerial(for: side) ? .serial : element.kind {
            case .rst: .rst
            case .serial: .serial
            case .name: .name
            default: .exchange
            }
            if !tokens.contains(token) { tokens.append(token) }
        }
        return tokens.map(\.rawValue).joined(separator: " ")
    }

    // MARK: The entrant's side

    /// The side a station signing `callsign` is on: the first whose
    /// `predicate` accepts the callsign's entity and continent and the
    /// exchange Setup holds. What Contest Setup offers before the operator
    /// has chosen; nil when no side claims the call.
    static func defaultSide(contest: ContestDefinition, callsign: String,
                            sentExchange: [String: [String]] = [:]) -> String? {
        let call = callsign.trimmingCharacters(in: .whitespaces).uppercased()
        let needsGeo = contest.sides.contains { $0.predicate.kind == .dxccIn || $0.predicate.kind == .continentIn }
        let geo = needsGeo && !call.isEmpty ? CTYTable.shared?.match(callsign: call) : nil
        let context = SidePredicate.Context(
            exchange: sentExchange, entityCode: geo?.entity.entityCode, continent: geo?.continent, call: call,
            sets: { contest.tokenSet(id: $0) })
        return contest.sides.first { $0.predicate.matches(context) }?.id
    }
}
