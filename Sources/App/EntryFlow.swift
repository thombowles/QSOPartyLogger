import Foundation
import Observation

/// The keying-relevant slice of `AppSettings`, as a value.
///
/// A test is never handed a live `AppSettings`: every `didSet` writes
/// `UserDefaults.standard`, so flipping `cwCutNumbers` in a test would rewrite
/// the operator's real preferences.
struct KeyingSettings: Equatable, Sendable {
    var esmEnabled = false
    var cutNumbers = false
    var cutOne = false

    init(esmEnabled: Bool = false, cutNumbers: Bool = false, cutOne: Bool = false) {
        self.esmEnabled = esmEnabled
        self.cutNumbers = cutNumbers
        self.cutOne = cutOne
    }
}

extension AppSettings {
    /// One place for the view to build what the flow needs, so the two cannot
    /// drift apart over which preference drives which macro.
    var keying: KeyingSettings {
        KeyingSettings(
            esmEnabled: esmEnabled,
            cutNumbers: cwCutNumbers,
            cutOne: cwCutNumberOne
        )
    }
}

/// Everything that decides what the radio keys: the entry row, the document it
/// logs into, and the sequence the two move through on a Return.
///
/// Non-`View` on purpose. This code lived inside `MainView` until 2026-07-25,
/// where being private to a SwiftUI `View` put it out of reach of every test —
/// and two bugs that put both stations out of each other's logs shipped through
/// eight review rounds because deleting the QSO number from the air entirely
/// left the whole suite green. See
/// `docs/superpowers/specs/2026-07-25-keying-path-seam-design.md`.
///
/// The rule that makes it testable: **this type never transmits anything.** It
/// returns the `Transmission` it would put on the air — expanded CW text, or a
/// voice memory to play — and the caller hands that to the radio. A caller that
/// has to be handed the resolved transmission cannot send a different one,
/// which is what closes the ordering bug: resolving a message after logging
/// keys the *next* contact's number.
@MainActor
@Observable
final class EntryFlow {
    let entry: EntryState
    let document: LogDocument

    /// Previous contests, indexed by call. Empty until the load finishes, which
    /// costs nothing but a missed prefill in the first second of a contest.
    var archiveIndex = StationMemory.Index.empty

    /// The active party's N1MM call history file, when one is downloaded —
    /// tagged with the party it was parsed for, because the download lands
    /// asynchronously and the operator may have changed parties while it was
    /// in flight. A mismatched tag is simply not consulted.
    ///
    /// Its calls also feed the super check strip, so setting it re-sorts them
    /// once (`historyCalls`) and refreshes the strip for whatever fragment is
    /// already typed — the roster lands after the operator starts typing as
    /// often as before.
    var callHistoryIndex: (partyID: String, parsed: CallHistoryFile.Parsed)? {
        didSet {
            historyCalls = callHistoryIndex.map {
                ($0.partyID, $0.parsed.entriesByCall.keys.sorted())
            }
            scpFragment = nil
            refreshSCPMatches()
        }
    }

    /// The history file's calls, sorted once per download rather than per
    /// keystroke, under the party tag they belong to.
    @ObservationIgnored private var historyCalls: (partyID: String, calls: [String])?

    /// The active party's recordings on this Mac, memory number → rendered
    /// audio — set by the view from `VoiceStore`, like `callHistoryIndex`.
    /// Only read under `PhoneSource.recordings`.
    var voiceRecordings: [Int: VoiceAudio] = [:]
    /// The ones among them that are the station's, played because the operator
    /// signed on has not made their own (`VoiceStore.borrowed`).
    var borrowedRecordings: Set<Int> = []

    /// The callbook's current answer, pushed by the window (the client is
    /// the window's; the flow only reads). Read at logging for the POTA
    /// stamp, and only when it matches the call being logged. Arrival is
    /// also a moment the State field may take an offer — the record lands
    /// asynchronously, well after the keystrokes that asked for it.
    var callbookRecord: CallbookRecord? {
        didSet { offerState() }
    }

    /// The single location a park reference sits in, as the park directory
    /// describes it ("US-ME") — the window wires this to the offline
    /// directory. Where they are sitting outranks where they live, so this
    /// is the State offer's first source (operator request, 2026-08-25).
    @ObservationIgnored var parkLocation: (String) -> String? = { _ in nil }

    /// The park field changed — typed, prefilled, or taken from the board.
    /// The park may now name the state.
    ///
    /// Where the contest counts parks, theirs also decides the dupe warning
    /// and the NEW MULT badge, so the row is judged again.
    func theirParkEdited(_ context: Context? = nil) {
        offerState()
        if let context, let contest = standaloneContest, contest.parks != nil || contest.dupe.perTheirPark {
            revalidate(context)
        }
    }

    /// Offer the State field its best guess, park first — where he is
    /// sitting right now — then what he sent me earlier this log, then the
    /// callbook's home state. Offers ride the same ownership rule as the
    /// name: grey until the operator's first keystroke, taken back when
    /// their call leaves the field, and never over typed text.
    private func offerState() {
        guard standaloneContest?.rowShowsState == true else { return }
        let call = entry.callNormalized
        guard !call.isEmpty else {
            entry.clearAutoFilledState()
            return
        }
        guard entry.stateTyped.isEmpty || entry.stateIsAutoFilled else { return }
        if let hint = parkStateHint() ?? ownLogState(for: call) ?? callbookState(for: call) {
            entry.autoFillState(hint)
        } else {
            entry.clearAutoFilledState()
        }
    }

    /// The state the P2P park(s) pin down: every ref must agree on one
    /// side. A ref's own `@subdivision` answers directly; otherwise the
    /// directory's locationDesc does — and a park that straddles states
    /// claims nothing.
    private func parkStateHint() -> String? {
        guard case .success(let refs) =
                PotaRef.parseList(PotaRef.expandShorthand(entry.theirParkTyped)),
              !refs.isEmpty else { return nil }
        var states = Set<String>()
        for ref in refs {
            let halves = ref.split(separator: "@", maxSplits: 1)
            let state: String? = halves.count == 2
                ? PotaPark.singleState(fromLocationDesc: String(halves[1]))
                : PotaPark.singleState(fromLocationDesc: parkLocation(String(halves[0])))
            guard let state else { return nil }
            states.insert(state)
        }
        return states.count == 1 ? states.first : nil
    }

    private func ownLogState(for call: String) -> String? {
        document.log.qsos.last {
            $0.call.uppercased() == call && !($0.theirState ?? "").isEmpty
        }?.theirState
    }

    private func callbookState(for call: String) -> String? {
        guard let record = callbookRecord, record.call == call,
              let state = record.state, !state.isEmpty else { return nil }
        return state.uppercased()
    }

    /// The park the POTA board currently shows a call activating from, if
    /// any — the window wires this to the spot store. An activator hunting
    /// me brings his park along with his call (operator report 2,
    /// 2026-08-25). A closure, not a spot list: the flow stays blind to the
    /// band map and the tests state the board in one line.
    @ObservationIgnored var parkOnBoard: (String) -> String? = { _ in nil }

    /// The log's current key sets, when the window holds a `LiveScore` —
    /// the badge and the dupe warning are then answered per keystroke
    /// without re-scoring the log. Closures, not values: the sets move with
    /// every contact and the flow must never hold a stale copy. Nil (the
    /// default, and every existing test) keeps the compute-from-the-log
    /// path exactly as it was.
    @ObservationIgnored var currentMultKeys: () -> Set<ScoreEngine.MultKey>? = { nil }
    @ObservationIgnored var loggedDupeKeys: () -> Set<DupeChecker.RuleKey>? = { nil }
    @ObservationIgnored var loggedRuleKeys: () -> Set<DupeChecker.RuleKey>? = { nil }

    /// The super check partial database, when the option is on and a
    /// MASTER.SCP is cached or downloaded. Nil (option off, nothing
    /// downloaded yet) empties its half of the strip immediately.
    private(set) var scpDatabase: SCPDatabase?

    /// What the strip under the entry bar shows for the fragment in the
    /// call field right now: the database's calls and the party's call
    /// history calls, merged and ranked by `SuperCheck`. Recomputed once per
    /// call-field change — the view only reads it.
    private(set) var superCheckMatches: SuperCheck.Matches = .none

    /// Whether the strip has a source to draw from — the database, or the
    /// active party's history file — so a cached roster shows before
    /// MASTER.SCP has landed.
    var superCheckLive: Bool {
        scpDatabase != nil || !historyCallsForParty.isEmpty
    }

    /// The most calls the strip offers; past this it says "+N more".
    static let scpDisplayCap = 24

    /// The fragment `superCheckMatches` was computed for — the memo that lets
    /// the refresh ride `revalidate` (which also runs on exchange keystrokes)
    /// without rescanning 50k calls for a fragment that has not moved.
    @ObservationIgnored private var scpFragment: String?

    /// How the strip computes its matches. `.immediate` — the default, and
    /// every test — scans synchronously, exactly as always. `.background`
    /// (set by the window) runs the ~7 ms MASTER.SCP scan off the main
    /// actor and applies the result only if the fragment still stands, so a
    /// stale scan can never overwrite a newer one and a call keystroke
    /// costs the main thread nothing.
    enum SCPScanMode { case immediate, background }
    @ObservationIgnored var scpScanMode: SCPScanMode = .immediate
    @ObservationIgnored private var scpTask: Task<Void, Never>?

    func updateSCPDatabase(_ database: SCPDatabase?) {
        scpDatabase = database
        scpFragment = nil
        refreshSCPMatches()
    }

    /// The history calls the strip may use: the downloaded file's, and only
    /// while its tag is this log's contest.
    private var historyCallsForParty: [String] {
        guard let historyCalls, historyCalls.partyID == document.log.partyID else { return [] }
        return historyCalls.calls
    }

    private func refreshSCPMatches() {
        let fragment = entry.callNormalized
        guard fragment != scpFragment else { return }
        scpFragment = fragment
        scpTask?.cancel()
        let scpCalls = scpDatabase?.calls ?? []
        let historyCalls = historyCallsForParty
        switch scpScanMode {
        case .immediate:
            applySCPMatches(SuperCheck.matches(
                for: fragment, scpCalls: scpCalls,
                historyCalls: historyCalls, limit: Self.scpDisplayCap
            ), for: fragment)
        case .background:
            let cap = Self.scpDisplayCap
            scpTask = Task.detached(priority: .userInitiated) { [weak self] in
                let fresh = SuperCheck.matches(
                    for: fragment, scpCalls: scpCalls,
                    historyCalls: historyCalls, limit: cap
                )
                guard !Task.isCancelled else { return }
                await self?.applySCPMatches(fresh, for: fragment)
            }
        }
    }

    /// Only the freshest fragment's result may land — a scan that outlived
    /// its keystroke is dropped here, whichever order the tasks finish in.
    private func applySCPMatches(_ fresh: SuperCheck.Matches, for fragment: String) {
        guard fragment == scpFragment else { return }
        if fresh != superCheckMatches { superCheckMatches = fresh }
    }

    /// Everything that changes between one Return and the next and is owned by
    /// the view — the radio's band and mode, where the cursor is, whether the
    /// radio is connected at all.
    ///
    /// Passed per call rather than mirrored into stored properties, so a test
    /// states the conditions directly instead of reproducing the `onChange`
    /// wiring that keeps them current.
    struct Context: Equatable {
        var band: Band
        var modeClass: ModeClass
        var rawMode: String
        var freqKHz: Int?
        var radioConnected: Bool
        var cursor: ESM.Cursor
        var keying: KeyingSettings
        /// How many voice memories the connected radio actually has, 0 for none.
        /// A count rather than a Bool so `transmission(at:)` can tell an
        /// unassigned key from one pointing past the end of this radio's
        /// memories — the second is a mapping built for a different radio, and
        /// must not fire a neighbouring recording.
        var voiceMemoryCount: Int
        /// Where phone keys get their audio. `.radioMemories` reads
        /// `voiceMemoryCount`; `.recordings` reads `voiceRecordings` on the
        /// flow, and only when `ready`. Defaulted to the radio, so every
        /// context built before recordings existed means what it did.
        var phoneSource: PhoneSource
        /// Whether a spot's county is offered into the exchange when a
        /// station arrives from the call frame — the band map's "Offer the
        /// spotted county as the exchange" option. Defaulted on, so every
        /// context built before the frame existed means what it did.
        var offersSpotCounty: Bool
        /// Whether RTTY can be sent (`RadioController.rttyStatus`). Defaulted
        /// to not ready, so every context built before RTTY could send means
        /// what it did.
        var rtty: RTTYPathStatus
        /// Why a ready recordings path is withheld right now — the radio not
        /// in a voice mode (`RadioController.recordingModeUnreadyReason`).
        /// The phone source already reads not ready then; this is only the
        /// notice's words. Defaulted to nil, so every context built before
        /// the gate means what it did.
        var recordingsUnreadyReason: String?

        init(
            band: Band = .m20,
            modeClass: ModeClass = .cw,
            rawMode: String = "CW",
            freqKHz: Int? = nil,
            radioConnected: Bool = false,
            cursor: ESM.Cursor = .call,
            keying: KeyingSettings = KeyingSettings(),
            voiceMemoryCount: Int = 0,
            phoneSource: PhoneSource = .radioMemories,
            offersSpotCounty: Bool = true,
            rtty: RTTYPathStatus = .notReady(reason: RadioController.rttyNoRadioReason),
            recordingsUnreadyReason: String? = nil
        ) {
            self.recordingsUnreadyReason = recordingsUnreadyReason
            self.band = band
            self.modeClass = modeClass
            self.rawMode = rawMode
            self.freqKHz = freqKHz
            self.radioConnected = radioConnected
            self.cursor = cursor
            self.keying = keying
            self.voiceMemoryCount = voiceMemoryCount
            self.phoneSource = phoneSource
            self.offersSpotCounty = offersSpotCounty
            self.rtty = rtty
        }
    }

    /// The two places a phone key's audio can come from — decided by the view
    /// from the setting, the connected radio and the audio path's readiness
    /// (Article 11 as amended 2026-08-15).
    enum PhoneSource: Equatable, Sendable {
        /// The radio's own recorder, memories 1...`voiceMemoryCount`.
        case radioMemories
        /// Recordings on this Mac. An unready path leaves every key silent,
        /// with the reason shown by the row — it never falls back to the
        /// radio's recorder, which would put a different recording on the
        /// air than the one the operator chose.
        case recordings(ready: Bool)
    }

    /// What a message slot puts on the air.
    ///
    /// CW carries expanded text; a voice message carries a memory number,
    /// because a recording has no text and no macro can reach inside one. The
    /// caption rides along so the TX badge and the messages row cannot word the
    /// same memory two different ways.
    enum Transmission: Equatable {
        case cw(String)
        /// One of the radio's own voice memories.
        case voice(memory: Int, caption: String)
        /// A recording on this Mac, resolved to its audio here so the caller
        /// hands exactly this to the radio path — it cannot pick a different
        /// clip than the one the flow decided on.
        case recording(memory: Int, audio: VoiceAudio, caption: String)
        /// RTTY: the RTTY set's text, expanded, for the app's own tones
        /// (`RadioController.sendRTTY`).
        case rtty(text: String)
        /// An empty CW slot, an unassigned phone key, one pointing at a memory
        /// this radio does not have, or one with nothing recorded in it; in a
        /// digital mode, every key but a ready RTTY one with something RTTY
        /// can carry.
        case silent
    }

    /// What Return decided, for the caller to apply.
    ///
    /// The resolved `Transmission` rides in the value rather than going
    /// straight to the radio, because what would go on the air *is* the thing
    /// under test.
    enum Outcome: Equatable {
        /// "14025", "40M", "CW" in the call field: a QSY, not a contact.
        case qsy(EntryCommand)
        /// Nothing was logged; `transmission` goes on the air.
        case send(index: Int, transmission: Transmission)
        /// `rows` were appended and `transmission` goes out after them —
        /// resolved *before* the append, which is the whole point.
        case logged(rows: [QSO], transmission: Transmission)
        /// The exchange is valid but the station has no location: Contest Setup
        /// has never run.
        case needsSetup
        /// The contact is complete, but this log is on a multi-op network and
        /// nobody has signed on here to be credited with it.
        case needsOperator
        case nothing
    }

    init(document: LogDocument, entry: EntryState = EntryState()) {
        self.document = document
        self.entry = entry
        entry.nextSerial = { [weak self] in self?.nextSerialIfUsed }
    }

    // MARK: Party

    /// `PartyCatalog.party(id:)` re-reads the bundle *and* the user parties
    /// folder on every call, and both revalidation and the entry bar's QSO
    /// number read it on every keystroke. Keyed on `partyID`, so a party change
    /// invalidates it and nobody has to remember to.
    ///
    /// `@ObservationIgnored` because a getter that notified would fire during a
    /// view body pass. Correctness still holds: the getter reads
    /// `document.log.partyID`, which *is* observed.
    @ObservationIgnored private var partyCache: (id: String, party: PartyDefinition?)?

    var party: PartyDefinition? {
        let id = document.log.partyID
        if let cached = partyCache, cached.id == id { return cached.party }
        let looked = PartyCatalog.party(id: id)
        partyCache = (id, looked)
        return looked
    }

    /// The definitions of whatever the active party `combines` — empty for
    /// every ordinary party. Cached for the same reason `party` is: the score
    /// sidebar reads it on every render, and resolving four ids means four
    /// passes over the bundle and the user's parties folder.
    @ObservationIgnored private var membersCache: (id: String, members: [PartyDefinition])?

    var combinedMembers: [PartyDefinition] {
        let id = document.log.partyID
        if let cached = membersCache, cached.id == id { return cached.members }
        let looked = (party?.combines ?? []).compactMap { PartyCatalog.party(id: $0) }
        membersCache = (id, looked)
        return looked
    }

    /// The QSO number the next contact will send, or nil for the parties that
    /// exchange none.
    var nextSerialIfUsed: Int? {
        if let form = contestForm { return form.sendsSerial ? nextSerial : nil }
        return (party?.exchangeIncludesSerial ?? false) ? nextSerial : nil
    }

    /// The number a shared log's team has left for this station — given the
    /// log's next number and whether a contact is under way (`TeamLink`). Nil
    /// for a log that is not shared, which numbers itself.
    @ObservationIgnored var teamSerial: (_ logNext: Int, _ isInUse: Bool) -> Int? = { _, _ in nil }

    /// Whether a contact may not be logged until somebody signs on: true for a
    /// log on a multi-op network with nobody at this key (Tom, 2026-12-25).
    @ObservationIgnored var needsOperator: () -> Bool = { false }

    private var nextSerial: Int {
        let logNext = document.log.nextSerial
        return teamSerial(logNext, !entry.callNormalized.isEmpty) ?? logNext
    }

    /// Resolves a v2-only contest for tests without touching the bundle.
    @ObservationIgnored var contestResolver: (String) -> ContestDefinition? =
        { ContestCatalog.contest(id: $0) }
    @ObservationIgnored private var contestCache: (id: String, contest: ContestDefinition?)?

    /// The v2 contest for a log whose id names no party (POTA). Nil whenever
    /// a `PartyDefinition` exists, so every party path stays exactly as it
    /// was. Cached like `party`, for the same per-keystroke reason.
    var standaloneContest: ContestDefinition? {
        guard party == nil else { return nil }
        let id = document.log.partyID
        if let cached = contestCache, cached.id == id { return cached.contest }
        let looked = contestResolver(id)
        contestCache = (id, looked)
        return looked
    }

    // MARK: A contest that is its own exchange spec

    @ObservationIgnored private var formCache: (id: String, side: String, form: ContestEntryForm?)?

    /// The entry form of a contest no party lowers into and whose exchange
    /// is more than a signal report (ARRL DX, Sweepstakes, Field Day), for
    /// the side this log is entered on. Nil for every party, and for POTA
    /// and a special event — whose rows stay exactly as they were. Cached
    /// like the contest itself: the row, the macros and revalidation all ask
    /// on every keystroke.
    var contestForm: ContestEntryForm? {
        guard let contest = standaloneContest else { return nil }
        let side = document.log.sideID
        if let cached = formCache, cached.id == contest.id, cached.side == side { return cached.form }
        let form = ContestEntryForm(contest: contest, sideID: side)
        let looked = form.hasExchange ? form : nil
        formCache = (contest.id, side, looked)
        return looked
    }

    /// What the row reads as, as of the last `revalidate` — which fields
    /// cannot be read, which side the station is on, whether the contact
    /// earns anything. The row draws from this rather than reading the form
    /// again per render. Nil off the contest path.
    private(set) var contestReading: ContestEntryForm.Reading?

    /// Why the station in the row earns this entrant nothing — he is on a
    /// side the contest does not pair with this one (W/VE working W/VE in a
    /// DX contest). In the contest's own side labels; nil when the contact
    /// counts, and off the contest path. The contact still logs: it happened.
    var creditNotice: String? {
        guard let form = contestForm, let reading = contestReading,
              !reading.creditable, let worked = reading.workedSide else { return nil }
        let contest = form.contest
        func label(_ id: String) -> String { contest.sides.first { $0.id == id }?.label ?? id }
        let workable = contest.workableSides(for: form.side).map(label)
        let who = entry.callNormalized.isEmpty ? "This station" : entry.callNormalized
        guard !workable.isEmpty else { return "No credit: \(who) is \(label(worked))" }
        return "No credit: \(who) is \(label(worked)) — \(label(form.side)) works "
            + "\(Self.listed(workable)) only"
    }

    /// "A", "A and B", "A, B and C" — in English, like the notices around
    /// it, whatever the Mac's locale.
    private static func listed(_ items: [String]) -> String {
        guard items.count > 1, let last = items.last else { return items.first ?? "" }
        return items.dropLast().joined(separator: ", ") + " and " + last
    }

    /// What Contest Setup has not been told yet, of the exchange this side
    /// sends — nil once it is complete, and off the contest path. While it
    /// stands nothing logs, and Return on a complete contact opens Setup:
    /// the party path's rule for a missing location.
    var setupNotice: String? {
        guard let form = contestForm else { return nil }
        let missing = form.missingSent(log: document.log)
        guard !missing.isEmpty else { return nil }
        return "Contest Setup still needs your \(Self.listed(missing)) — "
            + "nothing logs until it is set. Return on a complete contact opens Setup."
    }

    // MARK: Messages

    var activeMessages: [String] {
        document.messages.messages(for: document.log.operatingMode)
    }

    func expandMacros(_ template: String, context: Context) -> String {
        AppSettings.expandMacros(
            template,
            myCall: document.log.station.callsign.uppercased(),
            call: entry.callNormalized,
            rst: entry.rstSent.isEmpty ? context.modeClass.defaultRST : entry.rstSent,
            // A contest that is its own exchange spec sends what Contest
            // Setup holds for its side, in send order; a party, its location.
            exchange: contestForm?.exchangeMacro(log: document.log) ?? document.log.myLocation.displayText,
            // The number being sent — the log's next, or the operator's own.
            serial: entry.serialSent,
            name: document.log.exchangeName.uppercased(),
            member: sentMemberMacroText,
            myParks: document.log.myPotaRefs.joined(separator: " "),
            event: document.log.eventName,
            cutNumbers: context.keying.cutNumbers && context.modeClass == .cw,
            cutOne: context.keying.cutOne
        )
    }

    /// What `{MEMBER}` keys: the on-air form of the log's contest-long
    /// element. A member number goes out as "NR 13" — the sponsor's own
    /// sample QSO — and a power as "5W" verbatim, which is why the macro
    /// shapes itself rather than the message template carrying a literal
    /// "NR" that a non-member's power would inherit. Empty for every party
    /// without the element.
    private var sentMemberMacroText: String {
        guard party?.memberExchange != nil else { return "" }
        let raw = document.log.exchangeMember
            .trimmingCharacters(in: .whitespaces).uppercased()
        guard !raw.isEmpty else { return "" }
        if case .member = MemberExchange.parse(raw) { return "NR \(raw)" }
        return raw
    }

    /// The text F<index+1> would key right now, or "" when that slot is empty.
    func expandedMessage(at index: Int, context: Context) -> String {
        let set = activeMessages
        guard set.indices.contains(index), !set[index].isEmpty else { return "" }
        return expandMacros(set[index], context: context)
    }

    /// What F<index+1> would put on the air right now. `expandedMessage`
    /// survives for its own tests and as this method's CW arm — the CW
    /// preview itself now goes through `transmission`/`messageKeys` like
    /// everything else that keys.
    func transmission(at index: Int, context: Context) -> Transmission {
        if context.modeClass == .phone {
            let memories = document.messages.voiceMemories(for: document.log.operatingMode)
            guard memories.indices.contains(index), let memory = memories[index] else { return .silent }
            let caption = document.messages.voiceMemoryCaption(memory)
            switch context.phoneSource {
            case .radioMemories:
                // Not `(1...count).contains` on a zero count — `1...0` traps.
                guard context.voiceMemoryCount > 0,
                      (1...context.voiceMemoryCount).contains(memory) else { return .silent }
                return .voice(memory: memory, caption: caption)
            case .recordings(let ready):
                guard ready, let audio = voiceRecordings[memory], !isRenamed(borrowed: memory) else { return .silent }
                return .recording(memory: memory, audio: audio, caption: caption)
            }
        }
        if context.modeClass == .digital {
            // RTTY sends the RTTY set, and only on a ready path; FT8, FT4 and
            // PSK31 send nothing from here. Never the CW set, never the keyer
            // (Article 11: chosen, never fallen back to).
            guard Self.isRTTY(context), context.rtty.isReady else { return .silent }
            let set = activeRTTYMessages
            guard set.indices.contains(index), !set[index].isEmpty else { return .silent }
            let text = expandMacros(set[index], context: context)
            return RTTYSender.hasSendableText(text) ? .rtty(text: text) : .silent
        }
        let text = expandedMessage(at: index, context: context)
        return text.isEmpty ? .silent : .cw(text)
    }

    // MARK: RTTY

    private static func isRTTY(_ context: Context) -> Bool {
        context.modeClass == .digital && context.rawMode.uppercased() == "RTTY"
    }

    @ObservationIgnored private var rttyDefaultsCache: (id: String, side: String, set: MessageSets.RTTYMessages)?

    /// The RTTY set in force for this log's posture: its own, else the
    /// contest's defaults for its side — worked out once per contest and
    /// side, since the messages row asks on every render.
    var activeRTTYMessages: [String] {
        let sets = document.messages
        if let own = sets.rtty { return own.messages(for: document.log.operatingMode) }
        let id = document.log.partyID, side = document.log.sideID
        let defaults: MessageSets.RTTYMessages
        if let cached = rttyDefaultsCache, cached.id == id, cached.side == side {
            defaults = cached.set
        } else {
            defaults = document.defaultRTTYMessages
            rttyDefaultsCache = (id, side, defaults)
        }
        return defaults.messages(for: document.log.operatingMode)
    }

    /// Why the F-keys send nothing in a digital mode, or nil when they can —
    /// the message row's inline notice, from the same gates that silence
    /// `transmission(at:)`. Nil while disconnected, as the phone notice is.
    func digitalKeysNotice(context: Context) -> String? {
        guard context.modeClass == .digital, context.radioConnected else { return nil }
        guard Self.isRTTY(context) else {
            return "F-keys send nothing in \(context.rawMode.uppercased()) — of the digital modes this app "
                + "sends only RTTY; type RTTY to use it."
        }
        guard let reason = context.rtty.reason else { return nil }
        return "RTTY keys send nothing: \(reason)"
    }

    // MARK: ESM

    /// ESM drives Return on CW, and on phone once there is something to play
    /// — the radio's memories, or a ready path with a recording in it.
    /// Otherwise Return is a plain log key.
    /// Why every phone key is silent right now, or nil when the source can
    /// play — the message row's inline notice. Each branch is the same guard
    /// `transmission(at:)` goes silent on, so the text can only name a
    /// blocker that is really blocking; a KSQP phone afternoon was lost to
    /// bare dashes whose reason lived only in the Messages editor
    /// (2026-08-29). Nil while disconnected — manual phone logging keeps its
    /// keys silent on purpose — and nil off phone, where the CW texts speak
    /// for themselves.
    func phoneKeysNotice(context: Context, voiceStatus: VoiceKeyerStatus) -> String? {
        guard context.modeClass == .phone, context.radioConnected else { return nil }
        switch context.phoneSource {
        case .radioMemories:
            // The row's own gate, not `voiceStatus.isReady`: the keys go
            // silent on the count in the context, so the notice follows it
            // exactly; the status only chooses the wording.
            if context.voiceMemoryCount > 0 { return nil }
            if case .notInstalled = voiceStatus {
                return "Phone keys play the radio's voice memories, and this radio's recorder "
                    + "isn't installed — switch to Mac recordings in the Messages editor (⇧⌘V)."
            }
            return "Phone keys play the radio's voice memories, and it hasn't reported any — "
                + "disconnect and reconnect to ask again."
        case .recordings(ready: false):
            if let reason = context.recordingsUnreadyReason { return "Phone keys send nothing: \(reason)" }
            return "Phone keys play recordings from this Mac, and the audio path isn't set up — "
                + "pick devices in the Messages editor (⇧⌘V), or switch to the radio's memories."
        case .recordings(ready: true):
            if voiceRecordings.isEmpty {
                return "Phone keys play recordings from this Mac, and none are recorded for this "
                    + "party — record in the Messages editor (⇧⌘V), or switch to the radio's memories."
            }
            return nil
        }
    }

    /// An operator who renamed a memory means another message by it, so the
    /// station's recording under the old name is not theirs to send.
    private func isRenamed(borrowed memory: Int) -> Bool {
        borrowedRecordings.contains(memory)
            && document.messages.voiceMemoryCaption(memory) != document.log.messages.voiceMemoryCaption(memory)
    }

    /// Which phone keys send somebody else's voice, said for as long as they
    /// do: the station's recordings stand in until the operator makes theirs.
    func borrowedVoiceNotice(context: Context) -> String? {
        guard context.modeClass == .phone, context.radioConnected, let owner = document.messagesOwner,
              case .recordings(ready: true) = context.phoneSource else { return nil }
        let keys = document.messages.voiceMemories(for: document.log.operatingMode).enumerated().compactMap { index, memory in
            memory.flatMap { borrowedRecordings.contains($0) && !isRenamed(borrowed: $0) ? "F\(index + 1)" : nil }
        }
        guard !keys.isEmpty else { return nil }
        return "\(Self.listed(keys)) \(keys.count == 1 ? "plays" : "play") the station's recordings — "
            + "\(owner) has none there yet. Record them in the Messages editor (⇧⌘V)."
    }

    func esmDrivesReturn(_ context: Context) -> Bool {
        guard context.keying.esmEnabled, context.radioConnected else { return false }
        switch context.modeClass {
        case .cw: return true
        case .phone:
            switch context.phoneSource {
            case .radioMemories: return context.voiceMemoryCount > 0
            case .recordings(let ready): return ready && !voiceRecordings.isEmpty
            }
        // RTTY once its path is ready; the other digital modes never.
        case .digital: return Self.isRTTY(context) && context.rtty.isReady
        }
    }

    private var esmExchangeState: ESM.ExchangeState {
        // A contest whose row has nothing to copy but the call (POTA, a
        // special event) holds `.idle` on purpose — there is no exchange to
        // parse — and ESM would read that as nothing copied yet, so no field
        // off the call could ever log and send TU. Its row is ready on the
        // same terms as its Log button: a call (ESM checks that itself) and
        // no garbled park.
        if standaloneContest != nil, contestForm == nil {
            return entry.invalidTheirPark() ? .unmatched : .valid
        }
        return switch entry.exchangeStatus {
        case .idle: .empty
        case .valid: .valid
        case .invalid: .unmatched
        }
    }

    /// What Return would do right now. Read both by the Return key and by the
    /// messages row's highlight, so the two can never disagree about which
    /// message is next.
    func esmAction(_ context: Context) -> ESM.Action {
        ESM.nextAction(
            mode: document.log.operatingMode,
            callEmpty: entry.callNormalized.isEmpty,
            exchange: esmExchangeState,
            cursor: context.cursor
        )
    }

    /// The F-key slot Return will send next, or nil when ESM isn't driving it.
    func pendingMessageIndex(_ context: Context) -> Int? {
        esmDrivesReturn(context) ? esmAction(context).messageIndex : nil
    }

    // MARK: The Return sequence

    /// Return: typed QSY commands first, then plain logging or the ESM state
    /// machine.
    func returnPressed(_ context: Context, undoManager: UndoManager?) -> Outcome {
        // "14025", "40M", "CW"… in the call field tunes instead of logging —
        // hands stay on the keyboard.
        if let command = EntryCommand.parse(entry.call) {
            entry.callTyped = ""
            revalidate(context)
            return .qsy(command)
        }

        entry.applyDefaults(modeClass: context.modeClass)
        revalidate(context)

        guard esmDrivesReturn(context) else {
            return logContact(context, undoManager: undoManager)
        }

        // N1MM: "Hitting the space bar (or Enter, in ESM) will pull the
        // call-sign from the call-frame into the Call-sign textbox." Only from
        // the call field — it never logs, so filling it here is always safe;
        // from the exchange field ESM reads the cursor as "I have him", and a
        // row filled with a county could log on the same keystroke.
        // A call heard while running is not taken: Return there is the CQ,
        // ghost or no ghost (ruling R19). Space still takes it.
        if context.cursor == .call, entry.callNormalized.isEmpty, !ghostIsHeardWhileRunning {
            takeCallFrame(context)
        }

        switch esmAction(context) {
        case .sendMessage(let index):
            // The cursor is never moved for you. Wherever it is, that is where
            // it stays, so a Return that called once calls again — Space is
            // what advances, when the operator decides the contact has.
            let outgoing = transmission(at: index, context: context)
            return outgoing == .silent ? .nothing : .send(index: index, transmission: outgoing)

        case .logAndSend(let index):
            // Resolve before logging: logging advances the entry to the next
            // QSO number, so resolving afterwards would key a number one higher
            // than the one just written to the log — and the other station
            // would log that, putting both of us NIL.
            //
            // This ordering is the 2026-07-25 bug. It is why the resolution
            // happens here rather than in the caller.
            let pending = transmission(at: index, context: context)
            switch logContact(context, undoManager: undoManager) {
            case .logged(let rows, _):
                return .logged(rows: rows, transmission: pending)
            case let other:
                // Nothing was logged — a missing location or an invalid
                // exchange. Do not key a report for a contact that did not
                // happen.
                return other
            }

        case .none:
            return logContact(context, undoManager: undoManager)
        }
    }

    func logContact(_ context: Context, undoManager: UndoManager?) -> Outcome {
        guard let party else { return logStandaloneContact(context, undoManager: undoManager) }
        entry.applyDefaults(modeClass: context.modeClass)
        revalidate(context)
        guard case .valid(let theirLocs) = entry.exchangeStatus,
              !entry.callNormalized.isEmpty else { return .nothing }

        // A name party's exchange is not complete without the name — logging
        // a nameless row is the blank ex1 column that blocks submission, and
        // the ESM path must not key a report for a contact that did not
        // happen.
        guard !entry.missingName(party: party) else { return .nothing }

        // A member party's element may be blank — that is a QRO station —
        // but it may not be unreadable: the element decides the QSO's
        // points, so a mis-keyed number would score as QRO in silence.
        guard !entry.invalidMember(party: party) else { return .nothing }

        // One contact, one park set each way. An unparseable park-to-park
        // reference is refused like an unreadable member element — it is
        // what earns the credit at POTA.
        guard case .success(let theirParks) = PotaRef.parseList(PotaRef.expandShorthand(entry.theirParkTyped)) else {
            return .nothing
        }
        // Mine is the log's current Contest Setup value, stamped per row so
        // the record shows where the contact was actually made from — a
        // mid-contest park change affects later rows only.
        let myParks = document.log.myPotaRefs

        // A party with no location in its exchange (MST) has none to set up:
        // its rows carry none either way.
        let myLocs = party.exchangeIncludesLocation
            ? document.log.myLocation.sentExchanges.filter { !$0.isEmpty }
            : EntryState.noLocation
        guard !myLocs.isEmpty else { return .needsSetup }
        // Last, so it is asked only about a contact that would be logged, and
        // before anything is resolved to go on the air for it.
        guard !needsOperator() else { return .needsOperator }

        // One contact, one QSO number — every row of a county-line contact
        // carries the same pair. A blank sent field falls back to the log's next
        // number so a submittable log never ends up with a hole in it.
        let serials = entry.serials(party: party)
        let sentSerial = party.exchangeIncludesSerial
            ? (serials.sent ?? nextSerial)
            : nil

        // One contact, one name each way. The sent name is the log's
        // contest-long setting; the row records what actually went out.
        let sentName = party.exchangeIncludesName
            ? normalizedName(document.log.exchangeName)
            : nil
        let rcvdName = party.exchangeIncludesName
            ? normalizedName(entry.nameRcvd)
            : nil

        // One contact, one member element each way — the sent value is the
        // log's contest-long setting, the received one what was just copied.
        let hasMember = party.memberExchange != nil
        let sentMember = hasMember
            ? normalizedName(document.log.exchangeMember)
            : nil
        let rcvdMember = hasMember
            ? normalizedName(entry.memberRcvd)
            : nil

        let rows = CountyLineExpander.expand(
            entry: .init(
                call: entry.callNormalized,
                rstSent: entry.rstSent.isEmpty ? context.modeClass.defaultRST : entry.rstSent,
                rstRcvd: entry.rstRcvd.isEmpty ? context.modeClass.defaultRST : entry.rstRcvd,
                serialSent: sentSerial,
                serialRcvd: serials.rcvd,
                nameSent: sentName,
                nameRcvd: rcvdName,
                memberSent: sentMember,
                memberRcvd: rcvdMember,
                myPotaRefs: myParks.isEmpty ? nil : myParks,
                theirPotaRefs: theirParks.isEmpty ? nil : theirParks,
                band: context.band,
                modeClass: context.modeClass,
                rawMode: context.rawMode,
                freqKHz: context.freqKHz,
                timestampUTC: Date(),
                // The same flag that picks the message set and decides what
                // ⇧⌘S means. Nothing scores on it and no export carries it —
                // it is what lets the advisor say what running on this band
                // has actually paid tonight.
                posture: document.log.operatingMode
            ),
            myLocs: myLocs,
            theirLocs: theirLocs
        )
        document.append(qsos: rows, undoManager: undoManager)
        // He is in the log now; there is nothing pending about him.
        entry.pendingExchanges.removeValue(forKey: entry.callNormalized)
        entry.clearForNextContact(modeClass: context.modeClass)
        // The call just left the field; no strip may outlive it.
        refreshSCPMatches()
        return .logged(rows: rows, transmission: .silent)
    }

    /// The nil-party path: a v2-only contest (POTA). No location element and
    /// no county line — one row per contact, parks each way, the RSTs from
    /// the row or the mode's default. Everything else — pending stash, SCP
    /// strip, clear-for-next — behaves exactly as the party path.
    private func logStandaloneContact(_ context: Context, undoManager: UndoManager?) -> Outcome {
        guard standaloneContest != nil else { return .nothing }
        entry.applyDefaults(modeClass: context.modeClass)
        revalidate(context)
        guard !entry.callNormalized.isEmpty else { return .nothing }
        // A contest that is its own exchange spec logs only a row the form
        // can read — an unreadable field would go into the log as nothing at
        // all — and only once Contest Setup holds everything this side sends.
        let form = contestForm
        if let form {
            guard let reading = contestReading, reading.status == .valid else { return .nothing }
            guard form.missingSent(log: document.log).isEmpty else { return .needsSetup }
        }
        // An unparseable park refuses to log, exactly as in a party — the
        // reference is what earns the P2P credit at POTA.
        guard case .success(let theirParks) = PotaRef.parseList(PotaRef.expandShorthand(entry.theirParkTyped)) else {
            return .nothing
        }
        guard !needsOperator() else { return .needsOperator }
        // Mine is the log's current Contest Setup value, stamped per row so
        // the record shows where the contact was actually made from — a
        // mid-outing rove affects later rows only.
        let myParks = document.log.myPotaRefs
        // The callbook stamp (spec 2026-08-25 decisions 4–5): only where
        // the contest asks, and only the record for this very call — a
        // stale answer for the last station must never mark this one.
        var stamp: QSO.CallbookStamp?
        if standaloneContest?.enrichFromCallbook == true,
           let known = callbookRecord, known.call == entry.callNormalized {
            stamp = QSO.CallbookStamp(name: known.name, qth: known.qth,
                                      state: known.state, grid: known.grid,
                                      source: known.source.label)
        }
        // Their state as copied and the operator's note — advisory fields
        // (operator report 1, 2026-08-25): a token folds to caps, prose
        // keeps its case, and empty stores nothing.
        let state = entry.stateTyped.trimmingCharacters(in: .whitespaces).uppercased()
        let note = entry.notesTyped.trimmingCharacters(in: .whitespaces)
        let rstSent = entry.rstSent.isEmpty ? context.modeClass.defaultRST : entry.rstSent
        var sent = [ExchangeElementID.rst: rstSent]
        var rcvd = [ExchangeElementID.rst: entry.rstRcvd.isEmpty
                        ? context.modeClass.defaultRST : entry.rstRcvd,
                    ExchangeElementID.state: state]
        if let form, let reading = contestReading {
            // One contact, one number: the one in the sent-number field —
            // the log's next, or what the operator typed over it — and never
            // a hole where a typed number does not parse.
            let number = form.sendsSerial
                ? (Int(entry.serialSent.trimmingCharacters(in: .whitespaces)) ?? nextSerial)
                : nil
            sent = form.sent(log: document.log, rst: rstSent, serial: number)
            rcvd = form.received(reading, defaultRST: context.modeClass.defaultRST)
            // The advisory State field, where the contest's row has one and
            // its exchange has no element of that name.
            if rcvd[ExchangeElementID.state] == nil { rcvd[ExchangeElementID.state] = state }
        }
        let row = QSO(
            call: entry.callNormalized,
            band: context.band,
            modeClass: context.modeClass,
            rawMode: context.rawMode,
            freqKHz: context.freqKHz,
            sent: sent,
            rcvd: rcvd,
            myPotaRefs: myParks.isEmpty ? nil : myParks,
            theirPotaRefs: theirParks.isEmpty ? nil : theirParks,
            posture: document.log.operatingMode,
            callbook: stamp,
            notes: note.isEmpty ? nil : note
        )
        // What was heard becomes the entry by being logged.
        if let form, entry.hasHeardOffer {
            let ids = heardFields(form).sorted().joined(separator: " ")
            RTTYStore.log.notice("offer accepted: \(row.call, privacy: .public) logged with \(ids, privacy: .public) as heard")
        }
        document.append(qsos: [row], undoManager: undoManager)
        entry.pendingExchanges.removeValue(forKey: entry.callNormalized)
        entry.clearForNextContact(modeClass: context.modeClass)
        heardFieldsShown = []
        refreshSCPMatches()
        return .logged(rows: [row], transmission: .silent)
    }

    // MARK: Entry housekeeping

    func revalidate(_ context: Context) {
        var reading: ContestEntryForm.Reading?
        if let form = contestForm {
            noteHeardOffersTypedOver(form)
            reading = entry.revalidate(
                form: form,
                log: document.log,
                band: context.band,
                modeClass: context.modeClass,
                currentMultKeys: currentMultKeys(),
                loggedRuleKeys: loggedRuleKeys()
            )
        } else if let contest = standaloneContest {
            entry.revalidate(
                contest: contest,
                log: document.log,
                band: context.band,
                modeClass: context.modeClass,
                loggedRuleKeys: loggedRuleKeys(),
                rawMode: context.rawMode,
                currentMultKeys: contest.parks == nil ? nil : currentMultKeys()
            )
        } else {
            entry.revalidate(
                party: party,
                log: document.log,
                band: context.band,
                modeClass: context.modeClass,
                rawMode: context.rawMode,
                currentMultKeys: currentMultKeys(),
                loggedDupeKeys: loggedDupeKeys()
            )
        }
        // Written only when it moved: the row observes it.
        if contestReading != reading { contestReading = reading }
        refreshSCPMatches()
    }

    /// The call field changed by typing. Refresh what the app is offering for
    /// this station, then revalidate. Safe on every keystroke: the only text it
    /// can overwrite is text it wrote itself.
    func callChanged(_ context: Context) {
        refreshPrefill(context)
        revalidate(context)
    }

    /// A different station, chosen whole — a spot click or ⌘↑ / ⌘↓.
    ///
    /// Distinct from `callChanged` on purpose. Typing is incremental and must
    /// never cost the operator text they typed; arriving at a new station is a
    /// deliberate move away, so what was copied for the last one comes off the
    /// row — kept under his call, not thrown away.
    func stationChanged(
        to call: String, _ context: Context, spotCounty: String? = nil, atKHz: Double? = nil
    ) {
        stashPending()
        entry.exchangeTyped = ""
        entry.serialRcvd = ""
        entry.nameTyped = ""
        entry.memberTyped = ""
        entry.clearElementValues()
        entry.autoFillCall(call)
        // Where the app filled it, for the erase rule; nil when nobody arrived.
        autoFilledCallKHz = entry.callIsAutoFilled ? atKHz : nil
        // Tied to the call it arrived with, so typing over a busted spot does
        // not carry the old station's county to the new one.
        spotCountyHint = spotCounty
            .map { $0.trimmingCharacters(in: .whitespaces).uppercased() }
            .flatMap { $0.isEmpty ? nil : (call: entry.callNormalized, county: $0) }
        refreshPrefill(context)
        revalidate(context)
    }

    /// The operator's own key — Tab, ⇧Tab, or Space where the row uses it to
    /// advance — took the focus out of the field with this element id. An
    /// untouched heard offer there becomes his entry (design, "Exchange
    /// offered": it "becomes the entry when the operator logs or tabs
    /// through it"). Focus the app moves never comes here.
    func operatorLeftField(_ id: String) {
        guard let form = contestForm, entry.heardOfferCall != nil,
              entry.acceptHeardOffer(id, form: form) else { return }
        // Not "replaced by the operator": it is his by tabbing, not typing.
        heardFieldsShown.remove(id)
        RTTYStore.log.notice("offer accepted by tab: \(id, privacy: .public) for \(self.entry.callNormalized, privacy: .public)")
    }

    /// The fields showing a heard offer at the last look — so the moment the
    /// operator types over one is logged.
    @ObservationIgnored private var heardFieldsShown: Set<String> = []

    private func heardFields(_ form: ContestEntryForm) -> Set<String> {
        var ids = Set(form.all.map(\.id).filter { entry.elementIsHeard($0) })
        if let rst = form.rst, entry.rstRcvdIsHeard { ids.insert(rst.id) }
        if let serial = form.serial, entry.serialRcvdIsHeard { ids.insert(serial.id) }
        return ids
    }

    private func noteHeardOffersTypedOver(_ form: ContestEntryForm) {
        let now = heardFields(form)
        let gone = heardFieldsShown.subtracting(now)
        if !gone.isEmpty, entry.heardOfferCall != nil {
            RTTYStore.log.notice("offer replaced by the operator: \(gone.sorted().joined(separator: " "), privacy: .public)")
        }
        heardFieldsShown = now
    }

    /// The station left the row without a contact — the VFO moved on. The
    /// same bookkeeping as arriving at a new one, with nobody arriving.
    func stationLeft(_ context: Context) {
        stationChanged(to: "", context)
    }

    /// The frequency the app filled the call at — a spot's, from the frame, a
    /// click or ⌘↑/⌘↓. Compared with the VFO by `tunedAway`.
    private var autoFilledCallKHz: Double?

    // MARK: The call frame

    /// The spot under the VFO, or nil. Written by the view on every VFO
    /// change while searching; never touches the call field.
    func updateCallFrame(_ spot: Spot?) {
        spotFrame = spot
        chooseCallFrame()
    }

    /// The best call the RTTY decoder heard (`RTTYGhost.best`), or nil —
    /// written by the RTTY pane's wiring as the calls heard, the mode, the
    /// transmitter and the clock move. Never touches the call field.
    func updateHeardFrame(_ heard: RTTYHeardCall?, atKHz kHz: Double?) {
        let frame = heard.map {
            (spot: Spot(call: $0.call, freqKHz: kHz ?? 0, spotter: "", comment: "",
                        receivedAt: $0.heardAt, source: .heard), heardAt: $0.heardAt)
        }
        if frame?.spot != heardFrame?.spot || frame?.heardAt != heardFrame?.heardAt { heardFrame = frame }
        chooseCallFrame()
    }

    /// The spot under the VFO, as the view last said.
    @ObservationIgnored private var spotFrame: Spot?
    /// The call heard on offer as the ghost, and when it was heard.
    @ObservationIgnored private var heardFrame: (spot: Spot, heardAt: Date)?
    /// The clock the ghost's 30 seconds are measured on; tests turn it.
    @ObservationIgnored var now: () -> Date = { Date() }

    /// The ghost the empty call field shows, of the two (`RTTYGhost.frame`).
    private func chooseCallFrame() {
        let chosen = RTTYGhost.frame(spot: spotFrame, heard: heardFrame?.spot, heardAt: heardFrame?.heardAt,
                                     running: document.log.operatingMode == .run, now: now())
        if entry.callFrame != chosen { entry.callFrame = chosen }
    }

    /// Space, or Return under ESM, in an empty call field: the frame's call
    /// goes into the field and its county — when the option is on — into the
    /// exchange, exactly as a spot click arrives. False when there is nothing
    /// to take or the field already holds text, typed or filled.
    @discardableResult
    func takeCallFrame(_ context: Context) -> Bool {
        guard entry.callNormalized.isEmpty, let spot = entry.callFrame else { return false }
        stationChanged(
            to: spot.call, context,
            spotCounty: context.offersSpotCounty ? spot.county : nil,
            // A call heard with no frequency known carries none: the erase
            // rule has nothing to measure from.
            atKHz: spot.source == .heard && spot.freqKHz <= 0 ? nil : spot.freqKHz
        )
        if spot.source == .heard {
            RTTYStore.log.notice("call taken: \(spot.call, privacy: .public) (\(RTTYTakeHow.ghost.rawValue, privacy: .public))")
        }
        return true
    }

    /// Whether the ghost showing is a call heard while running — the one
    /// ghost Return never takes (ruling R19): in Run, Return on an empty
    /// call field is the CQ, as it is with no ghost.
    private var ghostIsHeardWhileRunning: Bool {
        document.log.operatingMode == .run && entry.callFrame?.source == .heard
    }

    // MARK: The calls heard in RTTY

    /// What ⇧⌘Return took, with the RTTY pane showing (ruling R21).
    enum HeardKeyTake: Equatable {
        /// The selected call heard.
        case selected(String)
        /// Nothing selected: the heard-call ghost, exactly as Space takes it.
        case ghost(String)
        /// Nothing selected and no heard ghost drawn — or the call field
        /// already holds a call. A spot's ghost is never taken here.
        case nothing
    }

    /// ⇧⌘Return with the RTTY pane showing (ruling R21): the selected call
    /// heard if there is one; otherwise the heard-call ghost, in Run and S&P
    /// alike, by the same function and checks as Space (call field empty);
    /// otherwise nothing. It keys nothing in any case.
    func takeHeardKey(selected: String?, _ context: Context) -> HeardKeyTake {
        if let selected {
            takeHeardCall(selected, how: .key, context)
            return .selected(selected.trimmingCharacters(in: .whitespaces).uppercased())
        }
        guard let ghost = entry.callFrame, ghost.source == .heard,
              takeCallFrame(context) else { return .nothing }
        return .ghost(ghost.call)
    }

    /// ⇧⌘Return on the selected call heard, or a click on a call: the call
    /// goes into the field as a spot click arrives — a deliberate move to a
    /// new station, so what was copied for the last one is kept under his
    /// call. No frequency travels with it: tuning never erases it.
    func takeHeardCall(_ call: String, how: RTTYTakeHow, _ context: Context) {
        let call = call.trimmingCharacters(in: .whitespaces).uppercased()
        guard !call.isEmpty else { return }
        stationChanged(to: call, context)
        RTTYStore.log.notice("call taken: \(call, privacy: .public) (\(how.rawValue, privacy: .public))")
    }

    /// Words heard for the station in the call field — the transmission's
    /// (`RTTYOfferWords`) or one clicked — matched against the contest's
    /// exchange (`RTTYExchangeReader`) and offered in its fields
    /// (`EntryState.offerHeard`). Only for a contest that is its own exchange
    /// spec, and only with a call in the field. A word that fits no field
    /// does nothing.
    func offerHeardExchange(_ words: [String], clicked: Bool = false, _ context: Context) {
        let call = entry.callNormalized
        guard let form = contestForm, !call.isEmpty, !words.isEmpty else { return }
        let side = contestReading?.workedSide
            ?? form.read(call: call, values: entry.values(for: form)).workedSide
        let values = RTTYExchangeReader.read(words: words, form: form, workedSide: side)
        guard !values.isEmpty else { return }
        let before = entry.values(for: form)
        let written = entry.offerHeard(values, call: call, form: form, defaultRST: context.modeClass.defaultRST)
        let changed = written.filter { before[$0] != values[$0] }
        if !changed.isEmpty {
            let text = changed.map { "\($0)=\(values[$0] ?? "")" }.joined(separator: " ")
            RTTYStore.log.notice("offer made for \(call, privacy: .public)\(clicked ? " (click)" : "", privacy: .public): \(text, privacy: .public)")
        }
        let refused = values.keys.filter { !written.contains($0) }.sorted()
        if !refused.isEmpty {
            RTTYStore.log.notice("offer not made for \(call, privacy: .public): \(refused.joined(separator: " "), privacy: .public) already the operator's")
        }
        revalidate(context)
    }

    /// N1MM: "If you tune the VFO outside that range, any call-sign captured
    /// into the Entry window's call-frame or brought into the Entry window's
    /// call-sign textbox will be erased." Here: a call the app filled, once the
    /// VFO is more than the tolerance from where it was filled, and only while
    /// the row holds nothing the operator typed. Typed text is never touched
    /// by tuning.
    func tunedAway(toKHz vfoKHz: Double, toleranceKHz: Double, _ context: Context) {
        guard entry.callIsAutoFilled, !entry.hasOperatorText,
              let filledAt = autoFilledCallKHz,
              abs(vfoKHz - filledAt) > toleranceKHz + 0.0001
        else { return }
        stationLeft(context)
    }

    /// The county a spot claimed for a station, and which station it claimed it
    /// for. Only a hub spot carries one; a cluster spot never does.
    private var spotCountyHint: (call: String, county: String)?

    private func stashPending() {
        let outgoing = entry.callNormalized
        guard !outgoing.isEmpty else { return }
        // Only the operator's own text is worth keeping — an auto-filled
        // field is re-derivable, and stashing it would launder a hint into
        // "something he copied".
        let pending = EntryState.Pending(
            exchange: entry.exchangeIsAutoFilled ? "" : entry.exchange,
            serialRcvd: entry.serialRcvdIsHeard ? "" : entry.serialRcvd,
            nameRcvd: entry.nameIsAutoFilled ? "" : entry.nameRcvd,
            memberRcvd: entry.memberIsAutoFilled ? "" : entry.memberRcvd,
            elements: entry.typedElementValues
        )
        guard !pending.isEmpty else { return }
        entry.pendingExchanges[outgoing] = pending
    }

    /// Trimmed and uppercased, nil when nothing is left — the form a name
    /// takes on a QSO row.
    private func normalizedName(_ raw: String) -> String? {
        let name = raw.trimmingCharacters(in: .whitespaces).uppercased()
        return name.isEmpty ? nil : name
    }

    /// Offer what we know about the call now in the field, or take back what we
    /// offered for the last one.
    private func refreshPrefill(_ context: Context) {
        let call = entry.callNormalized

        // The park an activator gave earlier comes back offered on the next
        // band. **This log only** — never the call history file or the
        // archive the exchange chain below draws on: a park is where someone
        // is sitting today, and last season's is worse than nothing. Typed
        // text is never overwritten, and nothing is taken back either: the
        // field may hold a half-typed park for the contact being entered
        // right now, and `clearForNextContact` is what resets it between
        // contacts. Above the party gate on purpose — a POTA log has no
        // party and hunts parks all day.
        if !call.isEmpty, entry.theirParkTyped.isEmpty {
            // The board first: it is the activator's own current claim,
            // minute-fresh, and outranks the park he gave me hours ago —
            // a rover's old row is exactly what must not come back. The
            // own-log offer stands where the board says nothing. Typed
            // text is never overwritten either way.
            if let onBoard = parkOnBoard(call) {
                entry.theirParkTyped = onBoard
            } else if let previous = document.log.qsos.last(where: {
                $0.call.uppercased() == call && $0.theirPotaRefs != nil
            }) {
                entry.theirParkTyped = (previous.theirPotaRefs ?? []).joined(separator: ",")
            }
        }

        // The State field's offer — the park's side, an earlier row's, or
        // the callbook's — recomputed now that the call (and possibly the
        // park, just above) has changed. Gated inside on the POTA row's own
        // field existing: a party log must not squirrel invisible text into
        // the state and trip the erase rule.
        offerState()

        // A contest that is its own exchange spec. What the operator copied
        // for this station and never logged is his, and comes back with the
        // call — only into a row with nothing copied in it. Then, per field,
        // what the app knows the station sends: this log, earlier logs, the
        // contest's call history file (`ContestPrefill`). An offer goes only
        // into a field the operator has not typed in, and leaves with the
        // call it was for.
        if let form = contestForm {
            // What was heard belongs to the call it was heard for: a new
            // call in the field takes it back, before anything is offered.
            if let heardFor = entry.heardOfferCall, heardFor != call {
                entry.clearHeardOffers(defaultRST: context.modeClass.defaultRST)
            }
            if !call.isEmpty, entry.typedElementValues.isEmpty, entry.serialRcvd.isEmpty,
               let pending = entry.pendingExchanges[call] {
                entry.restorePending(pending)
            }
            entry.offerElements(call.isEmpty ? [:] : ContestPrefill.offers(
                call: call, form: form, log: document.log.qsos, index: archiveIndex,
                callHistory: callHistoryParsed(id: form.contest.id)))
        }

        guard let party else { return }

        guard !call.isEmpty else {
            entry.clearAutoFilledExchange()
            entry.clearAutoFilledName()
            entry.clearAutoFilledMember()
            return
        }

        let role: ExchangeParser.Role =
            document.log.myLocation.isInState ? .inState : .outOfState
        let history = callHistoryCandidate(call: call, party: party, role: role)

        // "Nothing copied yet" is an empty exchange field — or, where the
        // party has no such field (MST), an empty number and no typed name.
        let nothingCopied = party.exchangeIncludesLocation
            ? entry.exchange.isEmpty || entry.exchangeIsAutoFilled
            : entry.serialRcvd.isEmpty && (entry.nameRcvd.isEmpty || entry.nameIsAutoFilled)
        if nothingCopied {
            // What the operator copied outranks anything the app can derive
            // — including what he copied for this station and never logged.
            if let pending = entry.pendingExchanges[call] {
                entry.restorePending(pending)
            }
            // The pending stash can hold a serial or name with no exchange;
            // an exchange the operator owns ends the matter, an empty one
            // still deserves a hint. A party with no location has no field
            // to hint into — a remembered state would be logged unseen.
            if party.exchangeIncludesLocation, entry.exchange.isEmpty || entry.exchangeIsAutoFilled {
                // This log, the archive, then the call history file — the
                // community's roster ranks below anything we copied ourselves.
                // The band map colours spots by the same call, so a red spot
                // is one whose county lands here.
                if let known = StationMemory.knownLocation(
                    call: call,
                    log: document.log.qsos,
                    index: archiveIndex,
                    callHistory: callHistoryParsed(for: party),
                    party: party,
                    role: role
                ) {
                    entry.autoFillExchange(
                        known.text,
                        origin: known.source == .callHistory ? .callHistory : .ownLog
                    )
                } else if let hint = spotCountyHint, hint.call == call {
                    // A spot's county is the last resort and the weakest
                    // evidence there is — a stranger's claim about a station
                    // we have never worked — so it fills the field marked
                    // unconfirmed rather than leaving it blank.
                    entry.autoFillExchange(hint.county, origin: .spot)
                } else {
                    entry.clearAutoFilledExchange()
                }
            }
        }

        // The name has its own chain: this log first (a name party's rows
        // carry what was copied), then the call history file. Independent of
        // the exchange chain, because either half can be known without the
        // other.
        if party.exchangeIncludesName,
           entry.nameRcvd.isEmpty || entry.nameIsAutoFilled {
            let logged = document.log.qsos.last {
                $0.call.uppercased() == call
            }?.nameRcvd
            if let name = logged ?? history?.name {
                entry.autoFillName(name)
            } else {
                entry.clearAutoFilledName()
            }
        }

        // And the member element likewise: this log's own copy first (a
        // station's number does not change mid-contest), then the roster.
        if party.memberExchange != nil,
           entry.memberRcvd.isEmpty || entry.memberIsAutoFilled {
            let logged = document.log.qsos.last {
                $0.call.uppercased() == call
            }?.memberRcvd
            if let member = logged ?? history?.member {
                entry.autoFillMember(member)
            } else {
                entry.clearAutoFilledMember()
            }
        }

    }

    private func callHistoryCandidate(
        call: String, party: PartyDefinition, role: ExchangeParser.Role
    ) -> CallHistoryFile.Candidate? {
        guard let callHistoryIndex, callHistoryIndex.partyID == party.id else {
            return nil
        }
        return CallHistoryFile.candidate(
            for: call, in: callHistoryIndex.parsed, party: party, role: role)
    }

    /// The party's parsed call history file, or nil when the one loaded is
    /// another party's (the download may land after a party change).
    private func callHistoryParsed(for party: PartyDefinition) -> CallHistoryFile.Parsed? {
        callHistoryParsed(id: party.id)
    }

    private func callHistoryParsed(id: String) -> CallHistoryFile.Parsed? {
        guard let callHistoryIndex, callHistoryIndex.partyID == id else { return nil }
        return callHistoryIndex.parsed
    }

    /// The call history file this log's contest reads — a party's, or that
    /// of a contest that is its own exchange spec — under the id its cache
    /// and its index are tagged with. Nil where the contest has none.
    var callHistoryFeed: (id: String, source: CallHistorySource)? {
        if let party { return party.callHistory.map { (party.id, $0) } }
        if let contest = standaloneContest { return contest.sources.callHistory.map { (contest.id, $0) } }
        return nil
    }

    /// Mode changes (radio or manual): swap pre-filled RST defaults (599 ↔ 59)
    /// and re-check validation/dupes for the new mode.
    func modeChanged(_ context: Context) {
        entry.syncRSTDefaults(modeClass: context.modeClass)
        revalidate(context)
    }

    /// F12 — wipe a half-typed contact.
    func clearEntry(_ context: Context) {
        autoFilledCallKHz = nil
        entry.clearForNextContact(modeClass: context.modeClass)
        revalidate(context)
    }

    /// Deliberately does *not* seed the QSO number. It follows the log, so
    /// there is no seeding moment here to get wrong — which is the whole
    /// reason the 2026-07-25 blank-number bug cannot recur.
    func onAppear(_ context: Context) {
        entry.applyDefaults(modeClass: context.modeClass)
    }
}
