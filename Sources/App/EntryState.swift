import Foundation
import Observation

/// Live state of the entry row: field values, validation, dupe/mult status.
@Observable
final class EntryState {
    var call = ""

    /// Whether `call` holds text the app put there — a spot click, ⌘↑/⌘↓,
    /// or the call frame — rather than text the operator typed. The same
    /// ownership rule as the exchange, name and member: tuning away may take
    /// back only what the app wrote, and never what was typed.
    private(set) var callIsAutoFilled = false

    /// The call as the operator edits it; the entry field binds here, never
    /// to `call`. Writing through it is what makes the text theirs.
    var callTyped: String {
        get { call }
        set {
            call = newValue
            callIsAutoFilled = false
        }
    }

    func autoFillCall(_ text: String) {
        call = text
        callIsAutoFilled = !text.isEmpty
    }

    /// N1MM's call frame: the spot the VFO is sitting on while searching. Drawn
    /// as a ghost in the empty call field and taken by Space, or by Return
    /// under ESM. It never writes `call` by itself — "When the call-sign
    /// textbox is empty, pressing the space bar will copy the call-sign from
    /// the call-frame to the call-sign textbox" (Entry window, fetched
    /// 2026-08-15).
    var callFrame: Spot?

    /// Whether the row holds anything the operator typed: a call, exchange,
    /// name or member element that is not auto-filled, a received number, a
    /// park, a sent-number override, or a report changed from the default.
    /// The one question the erase rule asks — a row the operator has engaged
    /// with is never cleared by tuning.
    var hasOperatorText: Bool {
        if !call.isEmpty, !callIsAutoFilled { return true }
        if !exchange.isEmpty, !exchangeIsAutoFilled { return true }
        if !nameRcvd.isEmpty, !nameIsAutoFilled { return true }
        if !memberRcvd.isEmpty, !memberIsAutoFilled { return true }
        if !serialRcvd.trimmingCharacters(in: .whitespaces).isEmpty, !serialRcvdIsHeard { return true }
        if !theirParkTyped.trimmingCharacters(in: .whitespaces).isEmpty { return true }
        if !stateRcvd.trimmingCharacters(in: .whitespaces).isEmpty, !stateIsAutoFilled { return true }
        if !notesTyped.trimmingCharacters(in: .whitespaces).isEmpty { return true }
        if hasElementText { return true }
        if hasSerialOverride { return true }
        let defaults = Set(ModeClass.allCases.map(\.defaultRST))
        if !rstSent.isEmpty, !defaults.contains(rstSent) { return true }
        if !rstRcvd.isEmpty, !defaults.contains(rstRcvd), !rstRcvdIsHeard { return true }
        return false
    }

    var rstSent = ""
    var rstRcvd = ""
    var serialRcvd = ""
    /// The name copied from the other station, for parties whose exchange
    /// carries one (NAQP, MNQP). The *sent* name is not entry state at all:
    /// it is the log's contest-long setting, typed once in Contest Setup.
    var nameRcvd = ""

    /// What was typed into each field of a contest that is its own exchange
    /// spec (`ContestEntryForm.fields`), keyed by element id — Sweepstakes'
    /// precedence, check and section, Field Day's class and section. The
    /// received report and number keep their own slots (`rstRcvd`,
    /// `serialRcvd`). A key is never held for empty text, so two empty rows
    /// compare equal. Empty for every party, and for POTA.
    ///
    /// A field holds either the operator's own text or an offer the app put
    /// there (`elementOrigins`) — what this station sent earlier in this
    /// log or an earlier one, or what the contest's call history file says
    /// it sends. The exchange field's ownership rule, per field: an offer
    /// only ever goes into a field that is empty or already the app's, the
    /// first keystroke makes the text the operator's, and the app takes back
    /// only what it wrote.
    private(set) var elementValues: [String: String] = [:]

    /// The element fields holding text the app offered, and where each offer
    /// came from. A field absent from here is the operator's.
    private(set) var elementOrigins: [String: ExchangeOrigin] = [:]

    func elementValue(_ id: String) -> String { elementValues[id] ?? "" }

    /// The field as the operator edits it — the view binds here. Writing
    /// through it is what makes the text theirs.
    func setElementValue(_ text: String, for id: String) {
        if text.isEmpty {
            elementValues.removeValue(forKey: id)
        } else {
            elementValues[id] = text
        }
        if elementOrigins[id] != nil { elementOrigins.removeValue(forKey: id) }
    }

    func clearElementValues() {
        if !elementValues.isEmpty { elementValues = [:] }
        if !elementOrigins.isEmpty { elementOrigins = [:] }
    }

    func elementIsAutoFilled(_ id: String) -> Bool { elementOrigins[id] != nil }

    /// Whether any field on the row is showing the call history file's
    /// word — the row says so, as it does for a party's exchange.
    var hasCallHistoryElement: Bool { elementOrigins.values.contains(.callHistory) }

    /// The element fields the operator typed — what is worth keeping for a
    /// station left unlogged. An offer is re-derivable, and stashing it
    /// would launder a hint into "something he copied".
    var typedElementValues: [String: String] {
        elementOrigins.isEmpty ? elementValues : elementValues.filter { elementOrigins[$0.key] == nil }
    }

    /// What the app has to offer for the station now in the call field, by
    /// element id — everything it has, or nothing when the call is gone. A
    /// field the operator typed in is never touched; a field the app owns
    /// takes the new offer, or empties where there no longer is one. Writes
    /// only what moved: the row observes these on every call keystroke.
    ///
    /// What was heard off the air (`offerHeard`) outranks these offers: a
    /// field holding it is left alone here, as a typed one is.
    func offerElements(_ offers: [String: ContestPrefill.Offer]) {
        for id in Array(elementOrigins.keys) where offers[id] == nil && elementOrigins[id] != .heard {
            elementValues.removeValue(forKey: id)
            elementOrigins.removeValue(forKey: id)
        }
        for (id, offer) in offers where !offer.value.isEmpty {
            guard elementOrigins[id] != .heard else { continue }
            guard elementOrigins[id] != nil || elementValues[id] == nil else { continue }
            let origin: ExchangeOrigin = offer.source == .callHistory ? .callHistory : .ownLog
            if elementValues[id] != offer.value { elementValues[id] = offer.value }
            if elementOrigins[id] != origin { elementOrigins[id] = origin }
        }
    }

    // MARK: The exchange heard off the air (design 2026-12-09, "Exchange offered")

    /// The call the heard offers on the row were read for; nil with none.
    private(set) var heardOfferCall: String?
    /// The received number and report as last offered from the air; the
    /// field is still the offer while it holds exactly that. Those two
    /// fields bind straight to their text, so the value is the ownership.
    private(set) var heardSerialRcvd: String?
    private(set) var heardRSTRcvd: String?

    var serialRcvdIsHeard: Bool { heardSerialRcvd.map { !$0.isEmpty && $0 == serialRcvd } ?? false }
    var rstRcvdIsHeard: Bool { heardRSTRcvd.map { !$0.isEmpty && $0 == rstRcvd } ?? false }
    func elementIsHeard(_ id: String) -> Bool { elementOrigins[id] == .heard }

    /// Whether any field on the row shows what was heard.
    var hasHeardOffer: Bool {
        serialRcvdIsHeard || rstRcvdIsHeard || elementOrigins.values.contains(.heard)
    }

    /// Offer what was heard for `call`, by element id (`RTTYExchangeReader`),
    /// into `form`'s fields. Ranks above every prefill and below the
    /// operator: a field he typed in is never touched; an empty field, one
    /// holding a prefill offer, or one holding an earlier heard offer takes
    /// it. The report goes only over the mode's default or an earlier heard
    /// report. Returns the ids written.
    @discardableResult
    func offerHeard(_ values: [String: String], call: String, form: ContestEntryForm,
                    defaultRST: String) -> [String] {
        if heardOfferCall != call { heardOfferCall = call }
        var written: [String] = []
        for (id, value) in values.sorted(by: { $0.key < $1.key }) where !value.isEmpty {
            // Tabbed through: his entry now, whatever it holds.
            guard !acceptedHeardFields.contains(id) else { continue }
            if id == form.rst?.id {
                guard rstRcvd.isEmpty || rstRcvd == defaultRST || rstRcvdIsHeard else { continue }
                if rstRcvd != value { rstRcvd = value }
                if heardRSTRcvd != value { heardRSTRcvd = value }
            } else if id == form.serial?.id {
                guard serialRcvd.isEmpty || serialRcvdIsHeard else { continue }
                if serialRcvd != value { serialRcvd = value }
                if heardSerialRcvd != value { heardSerialRcvd = value }
            } else {
                guard elementOrigins[id] != nil || elementValues[id] == nil else { continue }
                if elementValues[id] != value { elementValues[id] = value }
                if elementOrigins[id] != .heard { elementOrigins[id] = .heard }
            }
            written.append(id)
        }
        return written
    }

    /// The fields whose heard offer the operator tabbed through: his entry
    /// now, never written by a later transmission. Cleared with the offers.
    private(set) var acceptedHeardFields: Set<String> = []

    /// The operator's own key took the focus out of the field `id`: an
    /// untouched heard offer there becomes his entry — drawn as entered, and
    /// out of reach of later transmissions. False, and nothing changed, when
    /// the field holds no heard offer.
    @discardableResult
    func acceptHeardOffer(_ id: String, form: ContestEntryForm) -> Bool {
        if id == form.rst?.id {
            guard rstRcvdIsHeard else { return false }
            heardRSTRcvd = nil
        } else if id == form.serial?.id {
            guard serialRcvdIsHeard else { return false }
            heardSerialRcvd = nil
        } else {
            guard elementOrigins[id] == .heard else { return false }
            elementOrigins.removeValue(forKey: id)
        }
        acceptedHeardFields.insert(id)
        return true
    }

    /// Take back every heard offer still showing — its call has left the
    /// field. The report goes back to `defaultRST`.
    func clearHeardOffers(defaultRST: String) {
        acceptedHeardFields = []
        for (id, origin) in elementOrigins where origin == .heard {
            elementValues.removeValue(forKey: id)
            elementOrigins.removeValue(forKey: id)
        }
        if serialRcvdIsHeard { serialRcvd = "" }
        if rstRcvdIsHeard { rstRcvd = defaultRST }
        heardSerialRcvd = nil
        heardRSTRcvd = nil
        heardOfferCall = nil
    }

    private var hasElementText: Bool {
        typedElementValues.values.contains { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
    }

    /// The typed row as `ContestEntryForm.read` takes it: every element
    /// field's text, with the received report and number under the ids the
    /// form gives them.
    func values(for form: ContestEntryForm) -> [String: String] {
        var values = elementValues
        if let rst = form.rst { values[rst.id] = rstRcvd }
        if let serial = form.serial { values[serial.id] = serialRcvd }
        return values
    }

    var exchange = ""

    /// Whether `exchange` holds text the app put there rather than text the
    /// operator typed. Auto-fill only ever writes into a field it already owns,
    /// so it can never destroy a copied exchange — and it takes its own text
    /// back when the call it belonged to leaves the field.
    private(set) var exchangeIsAutoFilled = false

    /// Where auto-filled text came from, because the sources do not deserve
    /// equal faith. Our own log is something the operator copied and logged;
    /// a call history file is a curated community roster of what a station
    /// usually sends; a spot is a stranger's live claim, and the captured hub
    /// corpus shows those go wrong — a busted call, a frequency 29 kHz off,
    /// an unparseable typo. A wrong county is cross-checked against the other
    /// station's log and costs the contact.
    enum ExchangeOrigin: Equatable, Sendable {
        case ownLog
        case callHistory
        case spot
        /// Read off the air from what the station in the call field sent,
        /// by the RTTY decoder (design 2026-12-09, "Exchange offered").
        case heard
    }

    private(set) var exchangeOrigin: ExchangeOrigin = .ownLog

    /// Auto-filled from a third party rather than from anything we copied.
    /// Drives the stronger of the two provisional treatments in the entry row.
    var exchangeIsUnconfirmed: Bool { exchangeIsAutoFilled && exchangeOrigin == .spot }

    /// The exchange as the operator edits it. Writing through here is what
    /// marks the text as theirs; the view binds to this, never to `exchange`.
    var exchangeTyped: String {
        get { exchange }
        set {
            exchange = newValue
            exchangeIsAutoFilled = false
        }
    }

    func autoFillExchange(_ text: String, origin: ExchangeOrigin = .ownLog) {
        exchange = text
        exchangeIsAutoFilled = true
        exchangeOrigin = origin
    }

    // MARK: Received-name ownership

    /// Whether `nameRcvd` holds text the app put there — the same ownership
    /// rule the exchange has, for the same reason: an offered name must
    /// vanish when its call leaves the field, and must never overwrite what
    /// the operator copied off the air.
    private(set) var nameIsAutoFilled = false

    /// The received name as the operator edits it. Writing through here is
    /// what marks the text as theirs; the view binds to this, never to
    /// `nameRcvd` directly.
    var nameTyped: String {
        get { nameRcvd }
        set {
            nameRcvd = newValue
            nameIsAutoFilled = false
        }
    }

    func autoFillName(_ text: String) {
        nameRcvd = text
        nameIsAutoFilled = true
    }

    /// Take back a name the app offered. Text the operator typed is untouched.
    func clearAutoFilledName() {
        guard nameIsAutoFilled else { return }
        nameRcvd = ""
        nameIsAutoFilled = false
    }

    // MARK: Received member element ownership

    /// The member-number-or-power element copied from the other station, for
    /// parties whose exchange carries one (Skeeter Hunt). The *sent* element
    /// is the log's contest-long setting, typed once in Contest Setup — the
    /// name's arrangement exactly.
    var memberRcvd = ""

    /// Same ownership rule as the exchange and the name, for the same reason.
    private(set) var memberIsAutoFilled = false

    /// Park-to-park: the other station's POTA reference(s) as typed, comma
    /// separated. Empty for the overwhelming majority of contest contacts —
    /// the field only exists at all while this log is an activation.
    var theirParkTyped = ""

    /// Their state as copied on the air ("59 Missouri") — a POTA-log field
    /// (operator report 1, 2026-08-25). Advisory data: never parsed, never
    /// scored, refused by nothing. Carries the name field's ownership rule
    /// so the app may *offer* a state — the park's side, an earlier row's,
    /// the callbook's — as grey text the first keystroke takes over, and
    /// take back only what it wrote itself.
    private(set) var stateRcvd = ""
    private(set) var stateIsAutoFilled = false

    /// The state as the operator edits it; the view binds here, never to
    /// `stateRcvd`. Writing through it is what makes the text theirs.
    var stateTyped: String {
        get { stateRcvd }
        set {
            stateRcvd = newValue
            stateIsAutoFilled = false
        }
    }

    func autoFillState(_ text: String) {
        stateRcvd = text
        stateIsAutoFilled = !text.isEmpty
    }

    /// Take back a state the app offered. Operator text is untouched.
    func clearAutoFilledState() {
        guard stateIsAutoFilled else { return }
        stateRcvd = ""
        stateIsAutoFilled = false
    }

    /// The operator's own note on this contact — free text, case kept.
    var notesTyped = ""

    /// The received element as the operator edits it. Writing through here is
    /// what marks the text as theirs; the view binds to this, never to
    /// `memberRcvd` directly.
    var memberTyped: String {
        get { memberRcvd }
        set {
            memberRcvd = newValue
            memberIsAutoFilled = false
        }
    }

    func autoFillMember(_ text: String) {
        memberRcvd = text
        memberIsAutoFilled = true
    }

    /// Take back an element the app offered. Operator text is untouched.
    func clearAutoFilledMember() {
        guard memberIsAutoFilled else { return }
        memberRcvd = ""
        memberIsAutoFilled = false
    }

    /// What the operator copied for a station and never logged. Hunting a
    /// station who can be heard but cannot hear you means copying his exchange
    /// with nothing to show for it; moving to the next spot must not carry that
    /// to the next station, and coming back must not mean copying it twice.
    struct Pending: Equatable {
        var exchange: String
        var serialRcvd: String
        var nameRcvd: String = ""
        var memberRcvd: String = ""
        /// The element fields of a contest that is its own exchange spec.
        var elements: [String: String] = [:]

        var isEmpty: Bool {
            exchange.trimmingCharacters(in: .whitespaces).isEmpty
                && serialRcvd.trimmingCharacters(in: .whitespaces).isEmpty
                && nameRcvd.trimmingCharacters(in: .whitespaces).isEmpty
                && memberRcvd.trimmingCharacters(in: .whitespaces).isEmpty
                && elements.values.allSatisfy { $0.trimmingCharacters(in: .whitespaces).isEmpty }
        }
    }

    var pendingExchanges: [String: Pending] = [:]

    /// Put back what was copied for this station, as the operator's own text.
    func restorePending(_ pending: Pending) {
        exchange = pending.exchange
        serialRcvd = pending.serialRcvd
        nameRcvd = pending.nameRcvd
        memberRcvd = pending.memberRcvd
        elementValues = pending.elements.filter { !$0.value.isEmpty }
        elementOrigins = [:]
        exchangeIsAutoFilled = false
        nameIsAutoFilled = false
        memberIsAutoFilled = false
    }

    /// Take back text the app put there. Text the operator typed is untouched.
    func clearAutoFilledExchange() {
        guard exchangeIsAutoFilled else { return }
        exchange = ""
        exchangeIsAutoFilled = false
    }

    /// What the operator typed into Ser S, or nil to follow the log.
    ///
    /// An override rather than a seeded value because seeding needs a moment to
    /// happen at, and on 2026-07-25 the moment was missed: a new document is
    /// `ksqp` until Contest Setup runs, so the seed ran against a party that
    /// exchanges no number, and nothing re-ran it when the real party arrived.
    /// The first contact of a CQP log keyed a blank where the number should be.
    /// Derived, there is no moment left to miss.
    private var serialOverride: String?

    /// The log's next QSO number, or nil for the parties that exchange none.
    /// Supplied by `EntryFlow`; nil until then, which reads as "no number".
    @ObservationIgnored var nextSerial: () -> Int? = { nil }

    /// The number this contact will send. Follows the log until the operator
    /// types over it, which is how a mis-sent number gets recorded as it
    /// actually went out.
    var serialSent: String {
        get { serialOverride ?? nextSerial().map(String.init) ?? "" }
        set { serialOverride = newValue }
    }

    /// Whether the operator has typed a number of their own. Distinct from
    /// `serialSent` being non-empty, which is true of the log's own number too.
    var hasSerialOverride: Bool { serialOverride != nil }

    enum ExchangeStatus: Equatable {
        case idle
        case valid([String])
        case invalid(String)
    }

    var exchangeStatus: ExchangeStatus = .idle
    var dupeWarning: String?
    var isNewMult = false

    var callNormalized: String {
        call.trimmingCharacters(in: .whitespaces).uppercased()
    }

    func applyDefaults(modeClass: ModeClass) {
        if rstSent.isEmpty { rstSent = modeClass.defaultRST }
        if rstRcvd.isEmpty { rstRcvd = modeClass.defaultRST }
    }

    /// The typed numbers, or nil where the party exchanges none / nothing was
    /// entered. Non-numeric text yields nil rather than a wrong number.
    func serials(party: PartyDefinition?) -> (sent: Int?, rcvd: Int?) {
        guard party?.exchangeIncludesSerial ?? false else { return (nil, nil) }
        return (Int(serialSent.trimmingCharacters(in: .whitespaces)),
                Int(serialRcvd.trimmingCharacters(in: .whitespaces)))
    }

    /// Whether this party requires a received name the operator has not
    /// copied yet. A name party will not log without one — the sponsors count
    /// only a "complete, correctly copied" exchange, and a nameless row is
    /// the blank ex1 column that blocks submission.
    func missingName(party: PartyDefinition?) -> Bool {
        (party?.exchangeIncludesName ?? false)
            && nameRcvd.trimmingCharacters(in: .whitespaces).isEmpty
    }

    /// Whether the member element holds something the party cannot read.
    ///
    /// **Blank is not invalid**: a station that sends no number and no power
    /// is a QRO station, which is a real contact worth a point, so an empty
    /// field must log. Text that is neither a number nor a power *is* a
    /// typo, and the element decides the QSO's points — so logging it would
    /// silently score the contact as QRO on a mis-keyed "13".
    func invalidMember(party: PartyDefinition?) -> Bool {
        guard party?.memberExchange != nil else { return false }
        let typed = memberRcvd.trimmingCharacters(in: .whitespaces)
        return !typed.isEmpty && MemberExchange.parse(typed) == nil
    }

    /// An unparseable park-to-park reference blocks logging the way an
    /// unreadable member element does: the reference is what earns the P2P
    /// credit at POTA, so a mis-keyed one must not go into the log in
    /// silence. Empty is always fine — most contacts are not park to park.
    func invalidTheirPark() -> Bool {
        if case .failure = PotaRef.parseList(PotaRef.expandShorthand(theirParkTyped)) { return true }
        return false
    }

    /// Re-validate the exchange and refresh dupe/new-mult hints.
    ///
    /// `currentMultKeys` and `loggedDupeKeys` are the log's own key sets when
    /// the caller already holds them (`LiveScore`) — the badge and the dupe
    /// warning are then answered without re-scoring the log, which is what
    /// makes this safe on every keystroke. Nil falls back to computing both
    /// from the log, exactly as before.
    func revalidate(
        party: PartyDefinition?,
        log: ContestLog,
        band: Band,
        modeClass: ModeClass,
        rawMode: String = "",
        currentMultKeys: Set<ScoreEngine.MultKey>? = nil,
        loggedDupeKeys: Set<DupeChecker.RuleKey>? = nil
    ) {
        guard let party else {
            exchangeStatus = .idle
            return
        }
        guard party.exchangeIncludesLocation else {
            revalidateWithoutLocation(party: party, log: log, band: band, modeClass: modeClass, rawMode: rawMode,
                                      currentMultKeys: currentMultKeys, loggedDupeKeys: loggedDupeKeys)
            return
        }
        let trimmedExchange = exchange.trimmingCharacters(in: .whitespaces)
        guard !trimmedExchange.isEmpty else {
            exchangeStatus = .idle
            dupeWarning = nil
            isNewMult = false
            return
        }

        let role: ExchangeParser.Role = log.myLocation.isInState ? .inState : .outOfState
        switch ExchangeParser.parse(trimmedExchange, party: party, role: role, rawMode: rawMode) {
        case .success(let parsed):
            exchangeStatus = .valid(parsed.locations)
            // The call and the member element ride along because a party may
            // count the worked station itself as the multiplier (FOBB counts
            // Bumblebees, again on each band), so the badge cannot be decided
            // by the location alone. Both are inert for every other party.
            let typedMember = memberRcvd.trimmingCharacters(in: .whitespaces)
            isNewMult = if let currentMultKeys {
                ScoreEngine.wouldAddMultiplier(
                    theirLocs: parsed.locations, band: band, modeClass: modeClass, rawMode: rawMode,
                    log: log, party: party,
                    call: callNormalized,
                    memberRcvd: typedMember.isEmpty ? nil : typedMember,
                    current: currentMultKeys
                )
            } else {
                ScoreEngine.wouldAddMultiplier(
                    theirLocs: parsed.locations, band: band, modeClass: modeClass, rawMode: rawMode,
                    log: log, party: party,
                    call: callNormalized,
                    memberRcvd: typedMember.isEmpty ? nil : typedMember
                )
            }
            updateDupeWarning(myLocs: log.myLocation.sentExchanges, theirLocs: parsed.locations,
                              log: log, band: band, modeClass: modeClass, rawMode: rawMode,
                              rule: PartyLowering.lowered(party).dupe, logged: loggedDupeKeys)
        case .failure(let error):
            exchangeStatus = .invalid(error.localizedDescription)
            isNewMult = false
            dupeWarning = nil
        }
    }

    /// The one location a row of a party with no location carries, each way:
    /// none. A row stores no empty value, so this is what such a row reads
    /// back as, and what the dupe key and the multiplier probe must be asked
    /// with.
    static let noLocation = [""]

    /// Revalidation for a party whose exchange has no location (MST: name
    /// and QSO number). There is no exchange text to parse, so the row is
    /// `.valid` once what the party does exchange has been copied — the
    /// number where it sends one, the name where it sends one — and `.idle`
    /// until then, which is what keeps Return calling rather than logging.
    /// A number that is not a number is `.invalid`: it would otherwise go
    /// into the log as no number at all.
    ///
    /// The dupe warning needs nothing but the call, so it shows as soon as
    /// one is typed — before a word of the exchange.
    private func revalidateWithoutLocation(
        party: PartyDefinition,
        log: ContestLog,
        band: Band,
        modeClass: ModeClass,
        rawMode: String,
        currentMultKeys: Set<ScoreEngine.MultKey>?,
        loggedDupeKeys: Set<DupeChecker.RuleKey>?
    ) {
        guard !callNormalized.isEmpty else {
            exchangeStatus = .idle
            dupeWarning = nil
            isNewMult = false
            return
        }
        let typedMember = memberRcvd.trimmingCharacters(in: .whitespaces)
        isNewMult = if let currentMultKeys {
            ScoreEngine.wouldAddMultiplier(
                theirLocs: Self.noLocation, band: band, modeClass: modeClass, rawMode: rawMode, log: log, party: party,
                call: callNormalized, memberRcvd: typedMember.isEmpty ? nil : typedMember,
                current: currentMultKeys
            )
        } else {
            ScoreEngine.wouldAddMultiplier(
                theirLocs: Self.noLocation, band: band, modeClass: modeClass, rawMode: rawMode, log: log, party: party,
                call: callNormalized, memberRcvd: typedMember.isEmpty ? nil : typedMember
            )
        }
        updateDupeWarning(myLocs: Self.noLocation, theirLocs: Self.noLocation,
                          log: log, band: band, modeClass: modeClass, rawMode: rawMode,
                              rule: PartyLowering.lowered(party).dupe, logged: loggedDupeKeys)

        let number = serialRcvd.trimmingCharacters(in: .whitespaces)
        if party.exchangeIncludesSerial, !number.isEmpty, Int(number) == nil {
            exchangeStatus = .invalid("\"\(number)\" is not a QSO number")
        } else if (party.exchangeIncludesSerial && number.isEmpty) || missingName(party: party) {
            exchangeStatus = .idle
        } else {
            exchangeStatus = .valid(Self.noLocation)
        }
    }

    /// Revalidation for a v2-only contest (POTA): there is no exchange
    /// element to parse, so the status stays `.idle` and `canLog` is decided
    /// by the layout — and ESM's reading of the row, on the same terms, by
    /// `EntryFlow.esmExchangeState`; the dupe check runs the contest's own
    /// rule — the same key the engine scores with, so the warning can never
    /// disagree with the score (utcDay, perMyPark and all).
    func revalidate(
        contest: ContestDefinition,
        log: ContestLog,
        band: Band,
        modeClass: ModeClass,
        now: Date = Date(),
        loggedRuleKeys: Set<DupeChecker.RuleKey>? = nil,
        rawMode: String = "",
        currentMultKeys: Set<ScoreEngine.MultKey>? = nil
    ) {
        exchangeStatus = .idle
        isNewMult = false
        let callSign = callNormalized
        guard !callSign.isEmpty else {
            dupeWarning = nil
            return
        }
        // Read only where the contest's rules read a park; a half-typed one
        // is no park yet.
        let theirParks = (try? PotaRef.parseList(PotaRef.expandShorthand(theirParkTyped)).get()) ?? []
        let probe = QSO(
            timestampUTC: now, call: callSign, band: band,
            modeClass: modeClass, rawMode: rawMode, sent: [:], rcvd: [:],
            myPotaRefs: log.myPotaRefs.isEmpty ? nil : log.myPotaRefs,
            theirPotaRefs: theirParks.isEmpty ? nil : theirParks
        )
        if contest.parks != nil, !theirParks.isEmpty, contest.modeClasses.contains(modeClass) {
            isNewMult = ScoreEngine.wouldAddPark(
                theirParks, contest: contest,
                current: currentMultKeys ?? ScoreEngine.score(log: log, contest: contest).multiplierKeys)
        }
        let logged = loggedRuleKeys ?? Set(log.qsos.map { DupeChecker.key($0, rule: contest.dupe) })
        if Self.isDupe(probe, rule: contest.dupe, logged: logged) {
            let today = contest.dupe.utcDay ? " today" : ""
            let mode = contest.dupe.digitalByMode && modeClass == .digital && !rawMode.isEmpty
                ? rawMode.uppercased() : modeClass.displayName
            dupeWarning = "DUPE: \(callSign) already worked on \(band.rawValue) \(mode)\(today)"
        } else {
            dupeWarning = nil
        }
    }

    /// Revalidation for a contest that is its own exchange spec (ARRL DX,
    /// Sweepstakes, Field Day): the form reads the row, and its verdict is
    /// the status — `.idle` while something the worked station sends is
    /// still to be copied, `.invalid` in the validator's words for the first
    /// field that cannot be read, `.valid` otherwise. The dupe warning is the
    /// contest's own rule, exactly as for POTA.
    ///
    /// `currentMultKeys` is the log's own multiplier keys when the caller
    /// holds them (`LiveScore`), so the badge costs no fold per keystroke;
    /// nil scores the log, as the party path does.
    @discardableResult
    func revalidate(
        form: ContestEntryForm,
        log: ContestLog,
        band: Band,
        modeClass: ModeClass,
        now: Date = Date(),
        currentMultKeys: Set<ScoreEngine.MultKey>? = nil,
        loggedRuleKeys: Set<DupeChecker.RuleKey>? = nil
    ) -> ContestEntryForm.Reading {
        revalidate(contest: form.contest, log: log, band: band, modeClass: modeClass,
                   now: now, loggedRuleKeys: loggedRuleKeys)
        let callSign = callNormalized
        let reading = form.read(call: callSign, values: values(for: form))
        exchangeStatus = switch reading.status {
        case .idle: .idle
        case .valid: .valid([])
        case .invalid(let message): .invalid(message)
        }
        // A field that cannot be read promises nothing, and neither does a
        // row with nobody in it.
        guard !callSign.isEmpty, reading.failures.isEmpty else { return reading }
        let received = [form.received(reading, defaultRST: modeClass.defaultRST)]
        isNewMult = if let currentMultKeys {
            ScoreEngine.wouldAddMultiplier(
                received: received, call: callSign, band: band, modeClass: modeClass,
                log: log, contest: form.contest, current: currentMultKeys)
        } else {
            ScoreEngine.wouldAddMultiplier(
                received: received, call: callSign, band: band, modeClass: modeClass,
                log: log, contest: form.contest)
        }
        return reading
    }

    /// The dupe test `revalidate(contest:)` applies, shared so the decode
    /// list's grey (`DecodeListPanel.dupeTest`) is the entry row's DUPE: the
    /// probe's key under the contest's own dupe rule, against the log's keys
    /// under the same rule.
    static func isDupe(_ probe: QSO, rule: DupeRule, logged: Set<DupeChecker.RuleKey>) -> Bool {
        logged.contains(DupeChecker.key(probe, rule: rule))
    }

    private func updateDupeWarning(
        myLocs: [String],
        theirLocs: [String],
        log: ContestLog,
        band: Band,
        modeClass: ModeClass,
        rawMode: String,
        rule: DupeRule,
        logged: Set<DupeChecker.RuleKey>?
    ) {
        let callSign = callNormalized
        guard !callSign.isEmpty else {
            dupeWarning = nil
            return
        }
        let dupes = if let logged {
            DupeChecker.existingDupePairs(
                call: callSign,
                band: band,
                modeClass: modeClass,
                rawMode: rawMode,
                myLocs: myLocs,
                theirLocs: theirLocs,
                logged: logged,
                rule: rule
            )
        } else {
            DupeChecker.existingDupePairs(
                call: callSign,
                band: band,
                modeClass: modeClass,
                rawMode: rawMode,
                myLocs: myLocs,
                theirLocs: theirLocs,
                log: log.qsos,
                rule: rule
            )
        }
        // Where they were, for a contact that can be worked again from
        // somewhere else; nothing, where the exchange has no location.
        let places = !rule.locationSensitive ? [] : dupes.map(\.theirLoc).filter { !$0.isEmpty }
        let whereFrom = places.isEmpty ? "" : " (\(places.joined(separator: ", ")))"
        dupeWarning = dupes.isEmpty
            ? nil
            : "DUPE: \(callSign) already worked on \(band.rawValue) \(modeClass.displayName)\(whereFrom)"
    }

    /// Swap pre-filled default reports when the operating mode changes
    /// (599 ↔ 59); anything the operator actually typed is left alone.
    func syncRSTDefaults(modeClass: ModeClass) {
        let defaults = Set(ModeClass.allCases.map(\.defaultRST))
        if rstSent.isEmpty || defaults.contains(rstSent) { rstSent = modeClass.defaultRST }
        if rstRcvd.isEmpty || defaults.contains(rstRcvd) { rstRcvd = modeClass.defaultRST }
    }

    func clearForNextContact(modeClass: ModeClass) {
        call = ""
        callIsAutoFilled = false
        rstSent = modeClass.defaultRST
        rstRcvd = modeClass.defaultRST
        // Back to following the log, which has just advanced past the contact
        // that was logged. A number the operator typed belonged to that
        // contact, not this one.
        serialOverride = nil
        serialRcvd = ""
        nameRcvd = ""
        nameIsAutoFilled = false
        memberRcvd = ""
        memberIsAutoFilled = false
        theirParkTyped = ""
        stateRcvd = ""
        stateIsAutoFilled = false
        notesTyped = ""
        elementValues = [:]
        elementOrigins = [:]
        heardOfferCall = nil
        heardSerialRcvd = nil
        heardRSTRcvd = nil
        acceptedHeardFields = []
        exchange = ""
        exchangeIsAutoFilled = false
        exchangeStatus = .idle
        dupeWarning = nil
        isNewMult = false
    }
}
