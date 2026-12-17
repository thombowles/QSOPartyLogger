import Foundation

private extension String {
    /// Whether this one message references a macro. The `MessageSets` method
    /// of the same name asks it of a whole set; the mismatch checks below ask
    /// it message by message.
    func mentions(_ macro: MacroToken) -> Bool { contains(macro.rawValue) }
}

/// F1–F8 message sets, one per operating style: CW text to key, and on phone
/// which of the radio's recorded voice memories each key plays. Stored per
/// document so each contest (window) carries its own macros — running two
/// parties at once means two logs with independent messages.
struct MessageSets: Codable, Equatable, Sendable {
    var run: [String]
    var searchPounce: [String]

    /// F1–F8 → the radio's voice memory number, or nil for an unassigned key.
    ///
    /// Defaulted in the declaration so the memberwise initialiser keeps its
    /// two-argument form: `MessageSets(run:searchPounce:)` is called from
    /// `defaults(for:)`, `.standard` and `MessagesDraft.edited`.
    var phoneRun: [Int?] = MessageSets.defaultPhoneRun
    var phoneSearchPounce: [Int?] = MessageSets.defaultPhoneSearchPounce

    /// What is recorded in each of the radio's voice memories, M1 first.
    ///
    /// The operator's own note: nothing in the protocol reports a memory's
    /// contents. Indexed by memory rather than by F-key, so eight recordings
    /// have eight names — naming per key would give Run F2 and S&P F2 separate
    /// names for the same audio, free to disagree.
    var voiceMemoryNames: [String] = MessageSets.defaultVoiceMemoryNames

    /// F1–F8 RTTY text, Run and Search & Pounce — the third set, beside CW
    /// and phone. The same macros as CW; no framing (the new line a message
    /// starts on and the space it ends with are the sender's).
    struct RTTYMessages: Codable, Equatable, Sendable {
        var run: [String]
        var searchPounce: [String]

        func messages(for mode: OperatingMode) -> [String] {
            switch mode {
            case .run: run
            case .searchPounce: searchPounce
            }
        }
    }

    /// This log's own RTTY set, or nil while it has none — then the
    /// contest's defaults stand in (`rttyMessages(defaults:)`), worked out
    /// for the side the station is on when they are asked for. Never written
    /// while nil, so a log or a remembered set that never touched RTTY reads
    /// and writes exactly as before (Article 4).
    var rtty: RTTYMessages? = nil

    /// The RTTY set in force: this log's own, else `defaults` — the
    /// contest's, from `LogDocument.defaultRTTYMessages(contestID:sideID:)`.
    func rttyMessages(defaults: @autoclosure () -> RTTYMessages) -> RTTYMessages {
        rtty ?? defaults()
    }

    static let defaultRun = [
        "CQ TEST {MYCALL}",
        "{CALL} {RST} {EXCH}",
        "TU {MYCALL}",
        "{MYCALL}",
        "AGN?",
        "?",
        "B4",
        "73 TU {MYCALL}",
    ]

    static let defaultSearchPounce = [
        "{MYCALL}",
        "{RST} {EXCH}",
        "TU",
        "{MYCALL}",
        "AGN?",
        "?",
        "R {RST} {EXCH}",
        "73",
    ]

    /// The literal macro set that shipped in every log written before
    /// 2026-07-25 — back when `{RST}` was a fixed default for every party,
    /// regardless of exchange shape. Task 2 compares a log's stored messages
    /// against this constant to tell "the operator never touched the
    /// defaults" from "the operator chose this on purpose," so it must stay
    /// a literal here rather than be re-expressed as `defaults(for: nil)` —
    /// even though the two currently compute the same value, collapsing them
    /// would erase the sentinel a pre-change log is recognised by.
    ///
    /// This is also why the two arrays above spell their tokens out instead of
    /// interpolating `MacroToken`, alone in this file: they record what disk
    /// already holds. Renaming a macro must leave them reading `{RST}` and
    /// `{EXCH}`, or every log written before the rename stops being
    /// recognised as untouched.
    static let standard = MessageSets(run: defaultRun, searchPounce: defaultSearchPounce)

    /// Phone defaults stay inside memories 1–4, so the default mapping never
    /// triggers a bank change on a radio whose memories are banked. Memories
    /// 5–8 exist for an operator who wants them, not to be spent by a default.
    static let defaultPhoneRun: [Int?] = [1, 2, 3, nil, 4, nil, nil, nil]

    /// S&P F1 — "send my call" — is deliberately unassigned: a callsign is
    /// faster spoken than recorded. Return in the call field then does nothing
    /// at all while the operator speaks, which is what an empty CW slot does
    /// too — the call field never logs, so there is nothing else for it to do.
    static let defaultPhoneSearchPounce: [Int?] = [nil, 2, 3, nil, 4, nil, nil, nil]

    static let defaultVoiceMemoryNames = ["CQ", "Exch", "TU", "AGN?", "", "", "", ""]

    /// The number of voice memories the app will ever offer. The *radio's* count
    /// is discovered at connect and is usually smaller; this is only how many
    /// rows the editor draws.
    static let voiceMemorySlots = 8

    /// The default macros for a party's exchange shape. Derived rather than
    /// fixed because three bundled parties send no signal report: CQP and PAQP
    /// send a QSO number instead, and MDC sends call and location only. A fixed
    /// `{RST}` default keys a report those sponsors' exchanges do not contain.
    ///
    /// A nil party — an unrecognised `partyID` — takes the report form. It is
    /// the common shape, and better than handing an operator empty F-keys.
    static func defaults(for party: PartyDefinition?) -> MessageSets {
        let includesRST = party?.exchangeIncludesRST ?? true
        let includesSerial = party?.exchangeIncludesSerial ?? false
        let includesName = party?.exchangeIncludesName ?? false
        let includesLocation = party?.exchangeIncludesLocation ?? true
        let includesMember = party?.memberExchange != nil
        // Report, then number, then name, then location, then the member
        // element — the order they are sent in ("BILL MOW", "TOM TX": the
        // name leads the location; "559 NJ NR 13": the member trails it).
        // A party may put the name ahead of the number (MST: "TOM 12").
        let nameFirst = party?.nameBeforeSerial ?? false
        let exchange: [MacroToken?] = [
            includesRST ? .rst : nil,
            includesName && nameFirst ? .name : nil,
            includesSerial ? .serial : nil,
            includesName && !nameFirst ? .name : nil,
            includesLocation ? .exchange : nil,
            includesMember ? .member : nil,
        ]
        let sent = exchange.compactMap { $0?.rawValue }.joined(separator: " ")

        return MessageSets(
            run: [
                "CQ \(party?.cqLabel ?? "TEST") \(MacroToken.myCall)",
                "\(MacroToken.call) \(sent)",
                "TU \(MacroToken.myCall)",
                "\(MacroToken.myCall)",
                "AGN?",
                "?",
                "B4",
                "73 TU \(MacroToken.myCall)",
            ],
            searchPounce: [
                "\(MacroToken.myCall)",
                sent,
                "TU",
                "\(MacroToken.myCall)",
                "AGN?",
                "?",
                "R \(sent)",
                "73",
            ]
        )
    }

    /// The default macros for a v2 contest's exchange shape — the same
    /// derivation as the party form, read off the exchange elements, plus
    /// the contest's own CQ word ("CQ POTA {MYCALL}"). Proven equal to
    /// `defaults(for party:)` across every bundled party
    /// (`MessageSetsContestDefaultsTests`), which is what lets the document
    /// resolve defaults through the ContestCatalog.
    static func defaults(for contest: ContestDefinition?) -> MessageSets {
        defaults(for: contest, sent: nil)
    }

    /// The defaults for an entrant on `sideID` of a contest that is its own
    /// exchange spec: what that side sends, in send order
    /// (`ContestEntryForm.sentTemplate`) — W/VE send `{RST} {EXCH}` in ARRL
    /// DX where DX sends the same two tokens with a power behind `{EXCH}`,
    /// and the 10-Meter Contest's DX side sends `{RST} {SERIAL}`. A contest
    /// with nothing but a report (POTA) derives exactly as before.
    static func defaults(for contest: ContestDefinition, sideID: String) -> MessageSets {
        let form = ContestEntryForm(contest: contest, sideID: sideID)
        return defaults(for: contest, sent: form.hasExchange ? form.sentTemplate : nil)
    }

    private static func defaults(for contest: ContestDefinition?, sent override: String?) -> MessageSets {
        guard let contest else { return defaults(for: nil as PartyDefinition?) }
        let sent = sentTemplate(for: contest, override: override)
        let cq = "CQ \(contest.cqLabel ?? "TEST") \(MacroToken.myCall)"

        return MessageSets(
            run: [
                cq,
                "\(MacroToken.call) \(sent)",
                "TU \(MacroToken.myCall)",
                "\(MacroToken.myCall)",
                "AGN?",
                "?",
                "B4",
                "73 TU \(MacroToken.myCall)",
            ],
            searchPounce: [
                "\(MacroToken.myCall)",
                sent,
                "TU",
                "\(MacroToken.myCall)",
                "AGN?",
                "?",
                "R \(sent)",
                "73",
            ]
        )
    }

    // MARK: RTTY defaults

    /// The RTTY defaults for a contest whose entrants all send one exchange
    /// shape — every party, POTA, a special event — and for an unknown id
    /// (nil), which takes the report-and-exchange form CW's nil party does.
    static func rttyDefaults(for contest: ContestDefinition?) -> RTTYMessages {
        guard let contest else {
            return rttyDefaults(sent: "\(MacroToken.rst) \(MacroToken.exchange)", cqWord: nil)
        }
        return rttyDefaults(sent: sentTemplate(for: contest, override: nil), cqWord: contest.cqLabel)
    }

    /// The RTTY defaults for an entrant on `sideID` of a contest that is its
    /// own exchange spec: a W/VE station in the Roundup sends its state, a DX
    /// one its serial number.
    static func rttyDefaults(for contest: ContestDefinition, sideID: String) -> RTTYMessages {
        let form = ContestEntryForm(contest: contest, sideID: sideID)
        let sent = sentTemplate(for: contest, override: form.hasExchange ? form.sentTemplate : nil)
        return rttyDefaults(sent: sent, cqWord: contest.cqLabel)
    }

    /// The practice banked in `docs/research/rtty_message_practice.md` (W0YK,
    /// CTU 2025, slides 22–23 and 26): the contest's word, own call twice and
    /// `CQ` last ("RU NW6P NW6P CQ"); the report once and the rest of the
    /// exchange twice ("AA5AU 599 CA CA", "Serial number twice"); `TU`, own
    /// call, `CQ` ("TU P49X CQ"); own call twice to answer ("AA5AU AA5AU");
    /// `TU` then the exchange from Search & Pounce ("TU 599 LA LA"). No `DE`,
    /// no `5NN`, spaces not hyphens.
    ///
    /// The app's own, not the source's: a multi-element exchange repeated as
    /// a group (the source shows only one-element exchanges); S&P F3 sending
    /// the exchange twice (the source's repeat key sends it once); `CQ`
    /// leading where the contest has no word (derived from the second-set
    /// key "CQ RU P49X P49X P49X CQ" and slide 26); and the special-event CQ,
    /// whose word is `{EVENT}` — with no event name, no leading word at all.
    static func rttyDefaults(sent: String, cqWord: String?) -> RTTYMessages {
        let rst = MacroToken.rst.rawValue
        let tokens = sent.split(separator: " ").map(String.init)
        let rest = tokens.filter { $0 != rst }.joined(separator: " ")
        let restTwice = rest.isEmpty ? "" : "\(rest) \(rest)"
        // Words, never a trailing space: an exchange with nothing in it
        // (a side-less Field Day) leaves "TU", not "TU ".
        func words(_ parts: String...) -> String { parts.filter { !$0.isEmpty }.joined(separator: " ") }
        let exchange = words(tokens.contains(rst) ? rst : "", restTwice)
        let myCall = MacroToken.myCall.rawValue
        return RTTYMessages(
            run: [
                "\(cqWord ?? "CQ") \(myCall) \(myCall) CQ",
                words(MacroToken.call.rawValue, exchange),
                "TU \(myCall) CQ",
                myCall,
                "AGN",
                "CALL?",
                "QRZ",
                "",
            ],
            searchPounce: [
                "\(myCall) \(myCall)",
                words("TU", exchange),
                restTwice,
                myCall,
                "AGN",
                "",
                "",
                "",
            ]
        )
    }

    /// The characters of a message RTTY cannot carry (`Baudot.unsendable`),
    /// each once, in the order typed. The macros are not text and are never
    /// counted; lower case is sent as upper case and is not either.
    static func rttyUnsendable(in template: String) -> [Character] {
        var text = template
        for token in MacroToken.allCases {
            text = text.replacingOccurrences(of: token.rawValue, with: " ")
        }
        var seen: [Character] = []
        for character in Baudot.unsendable(in: text) where !seen.contains(character) {
            seen.append(character)
        }
        return seen
    }

    /// As `rttyUnsendable(in:)`, and also each character a radio's own modem
    /// refuses (`modemRefuses`, asked of the text as it is sent — upper
    /// case), each once, in the order typed.
    static func rttyUnsendable(in template: String, modemRefuses: (String) -> [Character]) -> [Character] {
        var text = template
        for token in MacroToken.allCases {
            text = text.replacingOccurrences(of: token.rawValue, with: " ")
        }
        let baudot = Set(Baudot.unsendable(in: text))
        let refused = Set(modemRefuses(text.uppercased()))
        var seen: [Character] = []
        for character in text where !seen.contains(character) {
            // "ß" upper-cases to two characters; only a one-to-one case
            // change can be looked up.
            let upper = String(character).uppercased()
            let sent = upper.count == 1 ? Character(upper) : character
            if baudot.contains(character) || refused.contains(sent) { seen.append(character) }
        }
        return seen
    }

    /// What a contest's entrant sends, as macros in send order: `override`
    /// (a side's own template) when given, else read off the exchange.
    private static func sentTemplate(for contest: ContestDefinition, override: String?) -> String {
        if let override { return override }
        let includesRST = contest.exchange.contains { $0.kind == .rst }
        let includesSerial = contest.exchange.contains { $0.kind == .serial }
        let includesName = contest.exchange.contains { $0.kind == .name }
        let includesLocation = contest.exchange.contains { $0.id == ExchangeElementID.location }
        let includesMember = contest.exchange.contains { $0.kind == .memberOrPower }
        // The name leads the number where the exchange lists it first.
        let nameIndex = contest.exchange.firstIndex { $0.kind == .name }
        let serialIndex = contest.exchange.firstIndex { $0.kind == .serial }
        let nameFirst = if let nameIndex, let serialIndex { nameIndex < serialIndex } else { false }
        let exchange: [MacroToken?] = [
            includesRST ? .rst : nil,
            includesName && nameFirst ? .name : nil,
            includesSerial ? .serial : nil,
            includesName && !nameFirst ? .name : nil,
            includesLocation ? .exchange : nil,
            includesMember ? .member : nil,
        ]
        return exchange.compactMap { $0?.rawValue }.joined(separator: " ")
    }

    /// Whether any message in either set references a macro.
    ///
    /// Takes a `MacroToken` rather than a string so the two ways of getting
    /// this wrong cannot be written: `mentions("R")` used to answer true off
    /// the bare "R" in "R {RST} {EXCH}", and `mentions("{rst}")` false,
    /// because the match is a literal case-sensitive substring.
    func mentions(_ macro: MacroToken) -> Bool {
        (run + searchPounce).contains { $0.mentions(macro) }
    }

    /// How a message set can disagree with its party's exchange. Each case is
    /// a distinct on-air failure, not a style preference.
    enum ExchangeMismatch: Equatable, Sendable {
        /// The party sends a QSO number and no message carries `{SERIAL}`, so
        /// the number never goes on the air (CQP, PAQP).
        case missingSerial
        /// The party's exchange carries no signal report, but a message still
        /// sends `{RST}` (CQP, PAQP, MDC).
        case extraneousRST
        /// The party's exchange carries a report and no message sends one —
        /// reachable when an operator types `{SERIAL}` into a report party's
        /// macros, where it expands to nothing because no number is assigned.
        case missingRST

        /// What the messages editor tells the operator. Exhaustive on purpose:
        /// a new case must supply its own sentence rather than inherit one that
        /// describes a different mistake.
        func warning(partyName: String) -> String {
            switch self {
            case .missingSerial:
                "\(partyName) sends a QSO number, but not every message that "
                    + "sends the exchange uses \(MacroToken.serial)."
            case .extraneousRST:
                "\(partyName)'s exchange does not include a signal report, "
                    + "but a message still sends \(MacroToken.rst)."
            case .missingRST:
                "\(partyName) sends a signal report, but not every message that "
                    + "sends the exchange uses \(MacroToken.rst)."
            }
        }
    }

    /// The first way these macros disagree with the party's exchange, or nil
    /// when they agree. Drives the messages editor's warning, which needs the
    /// reason and not merely the fact.
    ///
    /// **Each set is judged separately, and within a set each message is judged
    /// on its own.** An operator who fixes Run but not Search & Pounce is still
    /// sending the wrong exchange on every contact they answer rather than call,
    /// and a single OR across both sets would call that agreement. A set with
    /// nothing in it is skipped instead of judged: plenty of operators never
    /// call CQ, and an empty message cannot send a wrong exchange.
    func exchangeMismatch(with party: PartyDefinition?) -> ExchangeMismatch? {
        guard let party else { return nil }
        for messages in [run, searchPounce] {
            if let mismatch = Self.mismatch(in: messages, with: party) { return mismatch }
        }
        return nil
    }

    /// The mismatch within one message set, or nil for a set that agrees — or
    /// that has no messages to disagree with.
    ///
    /// Judged per message rather than per set. CQP's Search & Pounce defaults
    /// carry the exchange twice — the answer and the repeat-back — so asking
    /// only whether the set mentions `{SERIAL}` *somewhere* lets an intact F7
    /// mask an F2 the operator has broken, which is the same defect as ORing
    /// the two sets together.
    private static func mismatch(
        in messages: [String], with party: PartyDefinition
    ) -> ExchangeMismatch? {
        let live = messages.filter { !$0.isEmpty }
        guard !live.isEmpty else { return nil }

        // The messages that send the exchange. A populated set with none of them
        // is judged as though its exchange message existed and were blank, since
        // it cannot send the exchange either. ("Sends no {EXCH}" is a fourth
        // kind of mistake, outside this enum's three.)
        // Where the exchange has no location (MST) nothing mentions `{EXCH}`;
        // the number and the name are what an exchange message carries.
        let carriers = live.filter {
            party.exchangeIncludesLocation
                ? $0.mentions(.exchange)
                : $0.mentions(.serial) || $0.mentions(.name)
        }
        let judged = carriers.isEmpty ? [""] : carriers

        // A *missing* token is judged per exchange-bearing message, because
        // CQP's Search & Pounce defaults carry the exchange twice — the answer
        // and the repeat-back — so a set-wide check lets an intact F7 mask an
        // F2 the operator has broken.
        if party.exchangeIncludesSerial, judged.contains(where: { !$0.mentions(.serial) }) {
            return .missingSerial
        }
        // An *extraneous* report is judged across every live message instead:
        // unlike a missing token, it is a should-never-appear check. `{RST}`
        // fat-fingered into F5 ("AGN? {RST}") still keys a literal report every
        // time F5 is pressed, for a party whose exchange has no room for one.
        if !party.exchangeIncludesRST, live.contains(where: { $0.mentions(.rst) }) {
            return .extraneousRST
        }
        if party.exchangeIncludesRST, judged.contains(where: { !$0.mentions(.rst) }) {
            return .missingRST
        }
        return nil
    }

    func messages(for mode: OperatingMode) -> [String] {
        switch mode {
        case .run: run
        case .searchPounce: searchPounce
        }
    }

    func voiceMemories(for mode: OperatingMode) -> [Int?] {
        switch mode {
        case .run: phoneRun
        case .searchPounce: phoneSearchPounce
        }
    }

    /// "M4 AGN?", or a bare "M6" when that memory has no name.
    ///
    /// The number always leads. A name can go stale when a recording is
    /// replaced from the front panel, and nothing in the protocol reports what
    /// a memory holds — so the caption degrades to a still-true "M6" rather
    /// than to a claim the app cannot check.
    func voiceMemoryCaption(_ memory: Int) -> String {
        let name = voiceMemoryNames.indices.contains(memory - 1)
            ? voiceMemoryNames[memory - 1].trimmingCharacters(in: .whitespaces)
            : ""
        return name.isEmpty ? "M\(memory)" : "M\(memory) \(name)"
    }
}

/// Run (calling CQ) vs Search & Pounce operating style.
enum OperatingMode: String, Codable, CaseIterable, Sendable {
    case run = "Run"
    case searchPounce = "S&P"
}

/// Additive decoding, Article 4. The phone fields arrived on 2026-08-09; a log
/// written before that carries neither, and must decode with its CW macros
/// untouched and the phone defaults filled in. The RTTY set arrived on
/// 2026-12-10 as an optional: absent, it stays nil and the contest's defaults
/// stand in; nil, the synthesised `encode(to:)` leaves its key out
/// (`encodeIfPresent`), so such a file re-encodes byte for byte.
///
/// `init(from:)` lives in an extension on purpose: an initialiser declared in
/// the struct body would suppress the memberwise `MessageSets(run:searchPounce:)`
/// that `defaults(for:)` and `.standard` are built from. `encode(to:)` stays
/// synthesised from `CodingKeys`.
extension MessageSets {
    enum CodingKeys: String, CodingKey {
        case run, searchPounce, phoneRun, phoneSearchPounce, voiceMemoryNames, rtty
    }

    init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            run: try c.decode([String].self, forKey: .run),
            searchPounce: try c.decode([String].self, forKey: .searchPounce)
        )
        phoneRun = try c.decodeIfPresent([Int?].self, forKey: .phoneRun)
            ?? Self.defaultPhoneRun
        phoneSearchPounce = try c.decodeIfPresent([Int?].self, forKey: .phoneSearchPounce)
            ?? Self.defaultPhoneSearchPounce
        voiceMemoryNames = try c.decodeIfPresent([String].self, forKey: .voiceMemoryNames)
            ?? Self.defaultVoiceMemoryNames
        rtty = try c.decodeIfPresent(RTTYMessages.self, forKey: .rtty)
    }
}

