import Foundation

/// Contest Setup, read off a `ContestDefinition`: the side an entrant is on,
/// what that side sends, which category values the contest admits, and the
/// entry class, objectives and declared bonuses its `scoreFactors` declare
/// (design 2026-08-17 §2.1).
///
/// Pure: no view, no document. `SetupSheet` holds one as its draft and only
/// draws it, and `LogDocument.updateStation` stores what it hands over, so
/// what a field accepts, what blocks Save and what reaches the log cannot
/// drift apart.
///
/// Two halves, switched on separately:
///
/// - **The category axes and the score factors** are read for every contest,
///   a lowered party included. A party's `Categories` is `.all` and its only
///   factor a class table (the Skeeter Hunt's X1–X4), so a party's Setup
///   draws exactly what it always drew.
/// - **The side and the sent exchange** are asked only of a contest that is
///   its own exchange spec (`ownsExchange`) — no party lowers into it, and
///   it has a side to choose or something to send beyond a report. A party
///   keeps its Inside/Outside control and county grid; POTA and a special
///   event log, which send a report and nothing else, keep theirs. With
///   them goes the one thing such a contest's Cabrillo header may need that
///   its exchange does not carry: the entrant's ARRL/RAC section.
struct ContestSetup: Equatable, Sendable {

    /// The rules being set up; nil where the id names nothing installed.
    let contest: ContestDefinition?
    /// Whether Setup asks for a side and a sent exchange — see the type's
    /// comment. False for every party, for POTA and for a special event log.
    let ownsExchange: Bool

    /// The side the entrant is on. Meaningful only where `ownsExchange`.
    private(set) var sideID: String
    /// Whether the operator picked the side — in this sitting, or by saving
    /// a Setup that showed it. Until then the side follows the callsign.
    private(set) var sideChosen: Bool
    /// What is typed for each sent element, by element id — every side's, so
    /// a side picked by mistake and put back loses nothing.
    private(set) var sent: [String: String]

    /// The self-declared class (`ScoreFactors.entryClasses`), or empty where
    /// the contest has none.
    var entryClassID: String
    private var objectives: Set<String>
    private var bonuses: [String: Int]
    /// The bonus stations as their rows stand: the log's own list, or the
    /// contest's until it is edited.
    private(set) var bonusStations: [StationRow] = []

    // MARK: Building

    /// No contest: nothing to ask, everything allowed.
    init() {
        contest = nil
        ownsExchange = false
        sideID = ""
        sideChosen = false
        sent = [:]
        entryClassID = ""
        objectives = []
        bonuses = [:]
    }

    /// Setup for `contest` as `log` stands. `standalone` says no party lowers
    /// into the contest; `station` is the profile being edited, whose
    /// callsign decides the side until the operator does.
    ///
    /// What the log holds is taken only where it was stored for *this*
    /// contest: a side id or a sent value carried over from another contest's
    /// Setup is not this one's answer.
    init(contest: ContestDefinition?, standalone: Bool, log: ContestLog, station: StationProfile,
         bundle: Bundle = .main) {
        self.contest = contest
        let owns = standalone && (contest.map(Self.isOwnExchangeSpec) ?? false)
        ownsExchange = owns
        let sameContest = contest?.id == log.partyID

        var typed: [String: String] = [:]
        if owns, sameContest, let contest {
            var ids = Self.everySetupElement(of: contest).map(\.id)
            if contest.cabrillo.location == .section { ids.append(Self.headerSectionID) }
            for id in ids {
                if let stored = log.sentExchange[id]?.first { typed[id] = stored.uppercased() }
            }
        }
        sent = typed

        if owns, let contest {
            // A side this log stored for this contest is the operator's: they
            // saved a Setup that showed it. Anything else — a new log, a log
            // arriving from another contest — follows the callsign.
            if sameContest, log.setupCompleted, contest.side(id: log.sideID) != nil {
                sideID = log.sideID
                sideChosen = contest.sides.count > 1
            } else {
                sideID = Self.defaultSide(contest: contest, callsign: station.callsign, sent: typed)
                sideChosen = false
            }
        } else {
            sideID = log.sideID
            sideChosen = false
        }

        let factors = contest?.scoreFactors
        // The match, or the first listed class — the engine's own rule
        // (`ScoreEngine.categoryFactor`), so the picker never shows a class
        // the score is not using.
        entryClassID = (factors?.entryClasses.first { $0.id == log.entryClassID } ?? factors?.entryClasses.first)?.id ?? ""
        let known = Set((factors?.objectives ?? []).map(\.id))
        objectives = Set(log.selectedObjectives).intersection(known)
        var counts: [String: Int] = [:]
        for bonus in factors?.declaredBonuses ?? [] {
            let count = min(max(log.declaredBonuses[bonus.id] ?? 0, 0), Self.maxCount(bonus))
            if count > 0 { counts[bonus.id] = count }
        }
        bonuses = counts
        if takesBonusStations {
            bonusStations = Self.rows((sameContest ? log.bonusStations : nil) ?? namedBonusStations)
        }

        // The `DX` a catch-all side stores for the header is that side's
        // answer, not something the operator typed: it must not be waiting
        // in the field if they move to a side that is asked.
        if headerSection == .dx { sent[Self.headerSectionID] = nil }
        seed(from: station, bundle: bundle)
    }

    /// Whether a contest no party lowers into has more to set up than a
    /// callsign: more than one side, or — on any side — something to copy
    /// beyond a report. False for POTA and a special event log.
    static func isOwnExchangeSpec(_ contest: ContestDefinition) -> Bool {
        contest.sides.count > 1
            || contest.sides.contains { ContestEntryForm(contest: contest, sideID: $0.id).hasExchange }
    }

    private static func everySetupElement(of contest: ContestDefinition) -> [ExchangeElement] {
        contest.exchange.filter { $0.kind != .rst && $0.kind != .serial && $0.kind != .callEcho && $0.onlySuffix == nil }
    }

    private var setupElements: [ExchangeElement] {
        guard ownsExchange, let contest else { return [] }
        return ContestEntryForm.setupElements(contest: contest, side: sideID)
    }

    // MARK: Side

    /// The sides to choose between; empty where there is no choice to make.
    var sides: [Side] {
        guard ownsExchange, let contest, contest.sides.count > 1 else { return [] }
        return contest.sides
    }

    /// The operator's own choice. From here on the callsign no longer moves it.
    mutating func chooseSide(_ id: String, station: StationProfile, bundle: Bundle = .main) {
        guard ownsExchange, let contest, contest.side(id: id) != nil else { return }
        sideID = id
        sideChosen = true
        seed(from: station, bundle: bundle)
    }

    /// The callsign changed. The side follows it only while the operator has
    /// not chosen one.
    mutating func callsignChanged(station: StationProfile, bundle: Bundle = .main) {
        guard ownsExchange, !sideChosen, let contest else { return }
        let side = Self.defaultSide(contest: contest, callsign: station.callsign, sent: sent)
        guard side != sideID else { return }
        sideID = side
        seed(from: station, bundle: bundle)
    }

    /// Said under the side picker while the side is still the callsign's.
    var sideNote: String? {
        guard !sides.isEmpty, !sideChosen else { return nil }
        return "From your callsign. Choose the other if you are entering from elsewhere."
    }

    /// `ContestEntryForm.defaultSide`, with the contest's catch-all — its
    /// last-listed side, as `resolvedSideID` reads an unknown id — where no
    /// side claims the call.
    private static func defaultSide(contest: ContestDefinition, callsign: String, sent: [String: String]) -> String {
        let exchange = sent.compactMapValues { value -> [String]? in
            let trimmed = value.trimmingCharacters(in: .whitespaces)
            return trimmed.isEmpty ? nil : [trimmed]
        }
        return ContestEntryForm.defaultSide(contest: contest, callsign: callsign, sentExchange: exchange)
            ?? contest.sides.last?.id ?? ""
    }

    // MARK: What is sent

    /// One sent element as Setup draws it.
    struct SentRow: Identifiable, Equatable, Sendable {
        enum Status: Equatable, Sendable {
            /// Nothing typed, nothing required.
            case optional
            /// Nothing typed and the exchange is not complete without it;
            /// `hint` is what the field takes, in the validator's words.
            case missing(hint: String)
            /// Nothing typed: the value the entrant's category derives is sent.
            case derived(String)
            /// Typed and readable; the value as it will be sent.
            case valid(String)
            /// Typed and not readable, in the validator's words.
            case invalid(String)
        }

        /// The element id — the key of `ContestLog.sentExchange`.
        let id: String
        let label: String
        /// The text as typed.
        let text: String
        /// What the category derives for this element, typed over or not.
        let derivedValue: String?
        let status: Status

        /// What the empty field shows: the derived value and where it is from.
        var placeholder: String {
            derivedValue.map { "\($0) — from your category" } ?? ""
        }

        /// Whether Save must wait for this row.
        var blocksSave: Bool {
            switch status {
            case .missing, .invalid: true
            case .optional, .derived, .valid: false
            }
        }

        /// Only an unreadable value is an error. An empty required field is
        /// unanswered, not wrong.
        var isError: Bool {
            if case .invalid = status { true } else { false }
        }

        /// The line under the field.
        var note: String? {
            switch status {
            case .optional: nil
            case .missing(let hint): hint
            case .derived(let value): "Sends \(value), from your category. Type a value to send something else."
            case .valid(let value):
                derivedValue.flatMap { $0 == value ? nil : "Sent instead of \($0), your category's. Clear the field to send \($0)." }
            case .invalid(let message): message
            }
        }
    }

    /// The typed text for an element, for a field's binding.
    func sentText(_ id: String) -> String { sent[id] ?? "" }

    mutating func setSent(_ id: String, _ text: String) {
        let folded = text.uppercased()
        if (sent[id] ?? "") != folded { sent[id] = folded }
    }

    /// One row per element the chosen side sends and Setup holds, in send
    /// order. `log` supplies the rows the mode axis is derived from and
    /// `station` the categories being edited: a derived value follows the
    /// pickers above it as they move.
    func sentRows(log: ContestLog, station: StationProfile, bundle: Bundle = .main) -> [SentRow] {
        guard ownsExchange, let contest else { return [] }
        var draft = log
        draft.station = station
        let category = draft.categoryValues
        return setupElements.map { element -> SentRow in
            let text = sent[element.id] ?? ""
            let derived = element.derived?.value(for: category).flatMap { $0.isEmpty ? nil : $0 }
            let status: SentRow.Status
            if text.trimmingCharacters(in: .whitespaces).isEmpty {
                if let derived {
                    status = .derived(derived)
                } else if element.required {
                    status = .missing(hint: Self.failureText(
                        ContestEntryForm.validateSent("", element: element, contest: contest, side: sideID, bundle: bundle),
                        element: element))
                } else {
                    status = .optional
                }
            } else {
                switch ContestEntryForm.validateSent(text, element: element, contest: contest, side: sideID, bundle: bundle) {
                case .success(let value): status = .valid(value)
                case .failure(let failure): status = .invalid(Self.failureText(.failure(failure), element: element))
                }
            }
            return SentRow(id: element.id, label: element.label, text: text, derivedValue: derived, status: status)
        } + headerSectionRow(bundle: bundle)
    }

    private static func failureText(_ result: Result<String, ExchangeValidator.Failure>, element: ExchangeElement) -> String {
        if case .failure(let failure) = result, let text = failure.errorDescription { return text }
        return "Enter your \(element.label.lowercased())."
    }

    /// Whether Save may go ahead as far as this contest's own questions go:
    /// every sent element readable, and none the exchange needs left empty.
    /// Always true where Setup asks for no exchange.
    func canSave(log: ContestLog, station: StationProfile, bundle: Bundle = .main) -> Bool {
        sentRows(log: log, station: station, bundle: bundle).allSatisfy { !$0.blocksSave }
    }

    /// The first row still waiting for an answer — where the cursor belongs
    /// when the sheet opens.
    func firstUnanswered(log: ContestLog, station: StationProfile, bundle: Bundle = .main) -> String? {
        let rows = sentRows(log: log, station: station, bundle: bundle)
        return (rows.first { $0.blocksSave } ?? rows.first)?.id
    }

    /// `ContestLog.sentExchange` as Save stores it: the chosen side's
    /// elements, each typed value as the validator returns it — trimmed and
    /// upper-cased. A derived element left empty stores nothing, so the
    /// category keeps deciding it; nothing another side sends is kept.
    func storedSentExchange(bundle: Bundle = .main) -> [String: [String]] {
        guard ownsExchange, let contest else { return [:] }
        var stored: [String: [String]] = [:]
        for element in setupElements {
            let text = (sent[element.id] ?? "").trimmingCharacters(in: .whitespaces)
            guard !text.isEmpty,
                  case .success(let value) = ContestEntryForm.validateSent(
                    text, element: element, contest: contest, side: sideID, bundle: bundle)
            else { continue }
            stored[element.id] = [value]
        }
        switch headerSection {
        case .none: break
        case .dx: stored[Self.headerSectionID] = [Self.dxLocation]
        case .asked:
            if case .success(let value) = Self.validateHeaderSection(
                sent[Self.headerSectionID] ?? "", contest: contest, bundle: bundle) {
                stored[Self.headerSectionID] = [value]
            }
        }
        return stored
    }

    // MARK: The section the Cabrillo header needs

    /// The key the Cabrillo `LOCATION:` header reads an entrant's ARRL/RAC
    /// section from (`CabrilloExporter.location`, `.section`): the sent
    /// exchange's `section`, whether or not the exchange has such an element.
    static let headerSectionID = "section"
    /// What that header says for an entrant with no section.
    static let dxLocation = "DX"

    /// A contest whose header names a section (`CabrilloSpec.location ==
    /// .section`) but whose chosen side does not send one — a W/VE entrant
    /// in ARRL DX sends a state or province — has nothing to write there,
    /// and the header would say `DX` for a station that is not.
    private enum HeaderSection: Equatable {
        /// The header needs none, or the side's own exchange carries it.
        case none
        /// Setup asks: one more row under what the side sends.
        case asked
        /// The contest's catch-all side — everyone its other sides do not
        /// claim. That is `DX`, stored without asking.
        case dx
    }

    private var headerSection: HeaderSection {
        guard ownsExchange, let contest, contest.cabrillo.location == .section,
              !setupElements.contains(where: { $0.id == Self.headerSectionID })
        else { return .none }
        if contest.sides.count > 1, contest.side(id: sideID)?.predicate.kind == .always { return .dx }
        return .asked
    }

    private func headerSectionRow(bundle: Bundle) -> [SentRow] {
        guard headerSection == .asked, let contest else { return [] }
        let text = sent[Self.headerSectionID] ?? ""
        let status: SentRow.Status
        switch Self.validateHeaderSection(text, contest: contest, bundle: bundle) {
        case .success(let value): status = .valid(value)
        case .failure(let failure):
            let message = failure.errorDescription ?? "Enter your ARRL/RAC section."
            status = text.trimmingCharacters(in: .whitespaces).isEmpty ? .missing(hint: message) : .invalid(message)
        }
        return [SentRow(id: Self.headerSectionID, label: "ARRL/RAC section", text: text, derivedValue: nil, status: status)]
    }

    /// A section of the bundled ARRL/RAC list, as the list spells it — or
    /// `DX`, for an entrant on a side that takes in stations with none.
    private static func validateHeaderSection(_ raw: String, contest: ContestDefinition,
                                              bundle: Bundle) -> Result<String, ExchangeValidator.Failure> {
        let text = raw.trimmingCharacters(in: .whitespaces).uppercased()
        let hint = "ARRL/RAC section"
        guard !text.isEmpty else {
            return .failure(.badFormat("Your ARRL/RAC section, for the Cabrillo header — \(dxLocation) outside the US and Canada."))
        }
        if text == dxLocation { return .success(text) }
        let sections = contest.tokenSet(id: "sections", bundle: bundle)
        if let section = sections?.canonical(text) { return .success(section) }
        return .failure(.invalid(text, suggestions: ExchangeValidator.suggestions(for: text, inSetOrder: [("sections", sections)]),
                                 hint: hint))
    }

    // MARK: Remembered across contests

    /// Fills the chosen side's empty fields from what the station sent last
    /// time (`StationProfile.exchangeDefaults`, keyed by element id) — a
    /// section, a check — where this contest accepts it. Never over typed
    /// text, and never an element the category derives: the category is the
    /// newer answer.
    private mutating func seed(from station: StationProfile, bundle: Bundle) {
        guard ownsExchange, let contest else { return }
        if headerSection == .asked,
           (sent[Self.headerSectionID] ?? "").trimmingCharacters(in: .whitespaces).isEmpty,
           let remembered = station.exchangeDefaults[Self.headerSectionID],
           case .success(let value) = Self.validateHeaderSection(remembered, contest: contest, bundle: bundle) {
            sent[Self.headerSectionID] = value
        }
        for element in setupElements where element.derived == nil {
            guard (sent[element.id] ?? "").trimmingCharacters(in: .whitespaces).isEmpty,
                  let remembered = station.exchangeDefaults[element.id],
                  case .success(let value) = ContestEntryForm.validateSent(
                    remembered, element: element, contest: contest, side: sideID, bundle: bundle)
            else { continue }
            sent[element.id] = value
        }
    }

    /// `station` with what this Setup sends remembered for the next contest
    /// that sends an element of the same id. Unchanged where Setup asks for
    /// no exchange.
    func remembering(in station: StationProfile, bundle: Bundle = .main) -> StationProfile {
        guard ownsExchange else { return station }
        let derived = Set(setupElements.filter { $0.derived != nil }.map(\.id))
        var copy = station
        for (id, values) in storedSentExchange(bundle: bundle) where !derived.contains(id) {
            // `DX` in the header's slot says there is no section to remember.
            if id == Self.headerSectionID, headerSection != .none, values.first == Self.dxLocation { continue }
            if let value = values.first { copy.exchangeDefaults[id] = value }
        }
        return copy
    }

    // MARK: Categories

    /// The Cabrillo category axes Setup has a control for. `mode` is not
    /// among them: it is derived from the rows (`ContestLog.categoryValues`).
    enum Axis: Sendable {
        case `operator`, assisted, power, station, transmitter, band, overlay, time

        var noun: String {
            switch self {
            case .operator: "operator"
            case .assisted: "assisted"
            case .power: "power"
            case .station: "station"
            case .transmitter: "transmitter"
            case .band: "band"
            case .overlay: "overlay"
            case .time: "time"
            }
        }
    }

    /// One value a category picker offers.
    struct Choice<Value: Hashable & Sendable>: Identifiable, Equatable, Sendable {
        let value: Value
        let label: String
        /// False for the one value the log holds that the contest does not
        /// admit — offered so the picker can show what is stored, and marked.
        let allowed: Bool
        var id: Value { value }
    }

    var categories: Categories { contest?.categories ?? .all }

    /// The values of an enum axis the contest admits, in the enum's own
    /// order — with the current value kept, marked, where it is not one of
    /// them. A stored category is the operator's claim: it is shown as not
    /// in this contest, never quietly swapped for one that is.
    private static func choices<Value>(_ all: [Value], allowed: [String], current: Value) -> [Choice<Value>]
    where Value: RawRepresentable & Hashable & Sendable, Value.RawValue == String {
        let admitted = Set(allowed.map { $0.uppercased() })
        return all.compactMap { value in
            if admitted.contains(value.rawValue.uppercased()) {
                return Choice(value: value, label: value.rawValue, allowed: true)
            }
            return value == current ? Choice(value: value, label: notOffered(value.rawValue), allowed: false) : nil
        }
    }

    private static func notOffered(_ value: String) -> String { "\(value) — not in this contest" }

    func operatorChoices(current: StationProfile.CategoryOperator) -> [Choice<StationProfile.CategoryOperator>] {
        Self.choices(StationProfile.CategoryOperator.allCases, allowed: categories.allowedOperators, current: current)
    }

    func assistedChoices(current: StationProfile.CategoryAssisted) -> [Choice<StationProfile.CategoryAssisted>] {
        Self.choices(StationProfile.CategoryAssisted.allCases, allowed: categories.allowedAssisted, current: current)
    }

    func powerChoices(current: StationProfile.CategoryPower) -> [Choice<StationProfile.CategoryPower>] {
        Self.choices(StationProfile.CategoryPower.allCases, allowed: categories.allowedPowers, current: current)
    }

    func stationChoices(current: StationProfile.CategoryStation) -> [Choice<StationProfile.CategoryStation>] {
        Self.choices(StationProfile.CategoryStation.allCases, allowed: categories.allowedStations, current: current)
    }

    func transmitterChoices(current: StationProfile.CategoryTransmitter) -> [Choice<StationProfile.CategoryTransmitter>] {
        Self.choices(StationProfile.CategoryTransmitter.allCases, allowed: categories.allowedTransmitters, current: current)
    }

    /// The band category's absent value, as the Cabrillo header writes it.
    static let allBands = "ALL"

    /// Band choices, or empty where there is no control to show: the contest
    /// lists no single-band entries and the log claims none. `current` is
    /// `StationProfile.categoryBand`; nil reads `ALL`.
    func bandChoices(current: String?) -> [Choice<String>] {
        let value = Self.folded(current) ?? Self.allBands
        guard categories.band != nil || value != Self.allBands else { return [] }
        return Self.stringChoices(categories.allowedBands, current: value, none: nil)
    }

    /// Overlay choices — "None" first — or empty where the contest has no
    /// overlays and the log claims none.
    func overlayChoices(current: String?) -> [Choice<String>] {
        let value = Self.folded(current) ?? ""
        guard !categories.allowedOverlays.isEmpty || !value.isEmpty else { return [] }
        return Self.stringChoices(categories.allowedOverlays, current: value, none: "None")
    }

    /// Time-category choices — "None" first — or empty likewise.
    func timeChoices(current: String?) -> [Choice<String>] {
        let value = Self.folded(current) ?? ""
        guard !categories.allowedTimes.isEmpty || !value.isEmpty else { return [] }
        return Self.stringChoices(categories.allowedTimes, current: value, none: "None")
    }

    private static func stringChoices(_ allowed: [String], current: String, none: String?) -> [Choice<String>] {
        var out: [Choice<String>] = none.map { [Choice(value: "", label: $0, allowed: true)] } ?? []
        let values = allowed.map { $0.uppercased() }
        out += values.map { Choice(value: $0, label: $0, allowed: true) }
        if !current.isEmpty, !values.contains(current) {
            out.append(Choice(value: current, label: notOffered(current), allowed: false))
        }
        return out
    }

    private static func folded(_ value: String?) -> String? {
        guard let folded = value?.trimmingCharacters(in: .whitespaces).uppercased(), !folded.isEmpty else { return nil }
        return folded
    }

    /// The band picker's selection for a stored `categoryBand`, and back:
    /// `ALL` is stored as nil, which is what every log before these axes
    /// had a control holds.
    static func bandSelection(_ stored: String?) -> String { folded(stored) ?? allBands }
    static func storedBand(_ selection: String) -> String? { selection == allBands ? nil : folded(selection) }

    /// The overlay and time pickers' selection for a stored value, and back:
    /// "None" is the empty selection and is stored as nil.
    static func optionalSelection(_ stored: String?) -> String { folded(stored) ?? "" }
    static func storedOptional(_ selection: String) -> String? { folded(selection) }

    /// What is wrong with the value `station` holds on `axis`, said beside
    /// its picker; nil where the contest admits it.
    func categoryProblem(_ axis: Axis, station: StationProfile) -> String? {
        let value: String
        let allowed: [String]
        switch axis {
        case .operator: (value, allowed) = (station.categoryOperator.rawValue, categories.allowedOperators)
        case .assisted: (value, allowed) = (station.categoryAssisted.rawValue, categories.allowedAssisted)
        case .power: (value, allowed) = (station.categoryPower.rawValue, categories.allowedPowers)
        case .station: (value, allowed) = (station.categoryStation.rawValue, categories.allowedStations)
        case .transmitter: (value, allowed) = (station.categoryTransmitter.rawValue, categories.allowedTransmitters)
        case .band: (value, allowed) = (Self.folded(station.categoryBand) ?? Self.allBands, categories.allowedBands)
        case .overlay:
            guard let overlay = Self.folded(station.categoryOverlay) else { return nil }
            (value, allowed) = (overlay, categories.allowedOverlays)
        case .time:
            guard let time = Self.folded(station.categoryTime) else { return nil }
            (value, allowed) = (time, categories.allowedTimes)
        }
        guard !allowed.contains(where: { $0.uppercased() == value.uppercased() }) else { return nil }
        return "\(contest?.name ?? "This contest") has no \(value) \(axis.noun) category. Choose one it lists."
    }

    /// Every axis whose stored value the contest does not admit.
    func categoryProblems(station: StationProfile) -> [String] {
        [Axis.operator, .assisted, .power, .station, .transmitter, .band, .overlay, .time]
            .compactMap { categoryProblem($0, station: station) }
    }

    /// The mode categories a contest lists, said where a picker would be.
    /// There is none: the mode category is whatever the logged contacts make
    /// it, exactly as the Cabrillo header derives it.
    var modeNote: String? {
        guard let modes = categories.mode, !modes.isEmpty else { return nil }
        return "Mode category (\(modes.joined(separator: ", "))) follows the contacts you log."
    }

    // MARK: Bonus stations

    /// One station as its row holds it while it is being typed.
    struct StationRow: Identifiable, Equatable, Sendable {
        let id: Int
        var call: String
        /// 0 while the field is empty: the contest's usual points then.
        var points: Int
        let scope: BonusRule.WorkStationScope?
    }

    /// The stations the contest's own rules name.
    private var namedBonusStations: [BonusStation] {
        contest.map { BonusStation.published(bonuses: $0.bonuses, points: $0.points) } ?? []
    }

    /// Whether this contest pays for working a station: it names one, or it
    /// has said what one is worth and not which.
    var takesBonusStations: Bool { !namedBonusStations.isEmpty || contest?.bonusStationRule != nil }

    /// What a new row pays, and how often: as the last station the contest
    /// names does.
    private var usualBonus: BonusStationRule? {
        namedBonusStations.last.map { BonusStationRule(points: $0.points, scope: $0.scope) } ?? contest?.bonusStationRule
    }

    /// What an empty points field stands for.
    var bonusStationPoints: Int { usualBonus?.points ?? 0 }

    private static func rows(_ stations: [BonusStation], from id: Int = 0) -> [StationRow] {
        stations.enumerated().map { StationRow(id: id + $0, call: $1.call.uppercased(), points: $1.points, scope: $1.scope) }
    }

    private var nextStationID: Int { (bonusStations.map(\.id).max() ?? -1) + 1 }

    /// Adds an empty row, for its call to be typed in; returns its id.
    mutating func addBonusStation() -> Int {
        let id = nextStationID
        bonusStations.append(StationRow(id: id, call: "", points: bonusStationPoints, scope: usualBonus?.scope))
        return id
    }

    mutating func removeBonusStation(_ id: Int) { bonusStations.removeAll { $0.id == id } }

    mutating func setBonusStation(_ id: Int, call: String) {
        guard let at = bonusStations.firstIndex(where: { $0.id == id }) else { return }
        bonusStations[at].call = call.uppercased()
    }

    mutating func setBonusStation(_ id: Int, points: Int) {
        guard let at = bonusStations.firstIndex(where: { $0.id == id }) else { return }
        bonusStations[at].points = max(points, 0)
    }

    mutating func restoreBonusStations() { bonusStations = Self.rows(namedBonusStations, from: nextStationID) }

    /// Whether there is a sponsor's list to go back to, and this is not it.
    var canRestoreBonusStations: Bool { !namedBonusStations.isEmpty && storedBonusStations != nil }

    /// `ContestLog.bonusStations` as Save stores it: nil while the list is
    /// the contest's own. A row with no call is left out, so clearing the
    /// call takes a station off; one listed twice counts once.
    var storedBonusStations: [BonusStation]? {
        guard takesBonusStations else { return nil }
        var seen: Set<String> = []
        let list = bonusStations.compactMap { row -> BonusStation? in
            let call = row.call.filter { !$0.isWhitespace }
            guard !call.isEmpty, seen.insert(call).inserted else { return nil }
            return BonusStation(call: call, points: row.points > 0 ? row.points : bonusStationPoints, scope: row.scope)
        }
        return list == namedBonusStations ? nil : list
    }

    /// The line under the list: how the points count.
    var bonusStationNote: String {
        guard let usual = usualBonus else { return "" }
        if namedBonusStations.isEmpty, bonusStations.isEmpty {
            return "Not named yet. Add the station when the sponsor announces it."
        }
        let how = switch usual.scope {
        case .once: "Added once for each station."
        case .perMode: "Added once for each mode you work the station on."
        case .perBandMode: "Added once for each band and mode you work the station on."
        case .perHFBandMode: "Added once for each band and mode you work the station on, below 50 MHz."
        case .perQSO: "Added for every contact with the station."
        case nil: "Points for each contact, in place of the usual."
        }
        for case .stationSweep(_, let points) in BonusStation.bonuses(contest?.bonuses ?? [], with: storedBonusStations) {
            return how + " Working them all adds \(points) more."
        }
        return how
    }

    // MARK: Entry class, objectives, declared bonuses

    var entryClasses: [PartyDefinition.EntryClass] { contest?.scoreFactors?.entryClasses ?? [] }

    var objectiveOptions: [ScoreFactors.Objective] { contest?.scoreFactors?.objectives ?? [] }

    func isClaimed(objective id: String) -> Bool { objectives.contains(id) }

    mutating func setObjective(_ id: String, claimed: Bool) {
        guard objectiveOptions.contains(where: { $0.id == id }) else { return }
        if claimed { objectives.insert(id) } else { objectives.remove(id) }
    }

    /// `ContestLog.selectedObjectives` as Save stores it, in the contest's order.
    var storedObjectives: [String] { objectiveOptions.map(\.id).filter(objectives.contains) }

    /// What this entry may claim: a bonus closed to the class typed above is
    /// not offered.
    var bonusOptions: [ScoreFactors.DeclaredBonus] {
        (contest?.scoreFactors?.declaredBonuses ?? []).filter { $0.most(entryClass: entryClass) > 0 }
    }

    /// The class being typed ("3A"); empty until it is one.
    private var entryClass: String {
        guard let element = contest?.exchange.first(where: { $0.kind == .classToken }) else { return "" }
        let typed = (sent[element.id] ?? "").trimmingCharacters(in: .whitespaces).uppercased()
        return typed.last?.isLetter == true ? typed : ""
    }

    /// How many of a bonus are claimed: 0 or 1 for a plain bonus, up to its
    /// `perCount.max` for a counted one.
    func bonusCount(_ id: String) -> Int { bonuses[id] ?? 0 }

    /// Claims `count` of a bonus, held to what the contest pays for.
    mutating func setBonus(_ id: String, count: Int) {
        guard let bonus = bonusOptions.first(where: { $0.id == id }) else { return }
        let held = min(max(count, 0), bonus.most(entryClass: entryClass))
        bonuses[id] = held > 0 ? held : nil
    }

    private static func maxCount(_ bonus: ScoreFactors.DeclaredBonus) -> Int { bonus.perCount?.max ?? 1 }

    /// A bonus with what it pays, for its control's label: "Media publicity
    /// — 100 points", "Emergency power — 100 points each, up to 20
    /// transmitters".
    static func bonusLabel(_ bonus: ScoreFactors.DeclaredBonus) -> String {
        if let per = bonus.perCount {
            var worth = bonus.points > 0 ? ["\(bonus.points) points each"] : []
            if bonus.qsoPoints > 0 { worth.append("\(bonus.qsoPoints) QSO point\(bonus.qsoPoints == 1 ? "" : "s") each") }
            // A most nobody reaches is not a limit worth reading.
            let limit = per.max < 10_000 ? ", up to \(per.max) \(per.label)" : ""
            return "\(bonus.label) — \(worth.joined(separator: " and "))\(limit)"
        }
        return "\(bonus.label) — \(bonus.points) points"
    }

    /// An objective with what it adds to the score factor (1 + the sum of
    /// the claimed objectives' values).
    static func objectiveLabel(_ objective: ScoreFactors.Objective) -> String {
        "\(objective.label) (+\(objective.om))"
    }

    /// A count as its field shows it: nothing for none.
    static func countText(_ count: Int) -> String { count > 0 ? String(count) : "" }

    /// The count typed into a field: its digits, nothing else.
    static func count(fromText text: String) -> Int { Int(text.filter(\.isNumber)) ?? 0 }

    /// `ContestLog.declaredBonuses` as Save stores it: claimed bonuses only.
    var storedBonuses: [String: Int] { bonuses }
}
