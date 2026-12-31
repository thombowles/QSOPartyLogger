import SwiftUI
import UniformTypeIdentifiers

extension UTType {
    static var qplog: UTType {
        UTType(exportedAs: "org.b5n.qsopartylogger.log")
    }

    /// The type behind the ⌘E save panel. The panel only keeps a `.adi`
    /// filename if an allowed content type claims that extension —
    /// `.plainText` does not, and third parties that do claim it (SmartSDR)
    /// don't conform to plain text, so exports came back `.adi.txt`.
    ///
    /// Built by shape, not by identifier: this Mac carries dozens of
    /// registered dev builds of this app, and `UTType(importedAs:)` was
    /// observed resolving to a stale conformance-less shape while the
    /// Info.plist declaration (project.yml) was correct. Shape lookup returns
    /// that declaration when LaunchServices is coherent and synthesizes an
    /// equivalent dynamic type when it is not; the panel keeps `.adi` either
    /// way. The declaration still supplies Finder's "ADIF Amateur Radio Log"
    /// description and the `.adif` alternate-extension claim.
    static var adi: UTType {
        UTType(filenameExtension: "adi", conformingTo: .plainText) ?? .plainText
    }
}

/// Document wrapper around `ContestLog`. Mutations are main-actor and register
/// undo so the document machinery tracks dirty state (and the user gets undo
/// for free). Snapshots hand an immutable `ContestLog` value to the writer,
/// which is what makes the `@unchecked Sendable` sound.
@Observable
final class LogDocument: ReferenceFileDocument, @unchecked Sendable {
    /// What one save writes: the log, and — when the window supplied one —
    /// its score as already folded, so the write queue never re-scores.
    struct SaveSnapshot: Sendable {
        var log: ContestLog
        var score: ScoreSnapshot?
    }

    typealias Snapshot = SaveSnapshot

    static var readableContentTypes: [UTType] { [.qplog] }

    var log: ContestLog {
        didSet { generation &+= 1 }
    }

    /// Bumped by every `log` mutation — the O(1) "did anything change" stamp
    /// `LiveScore` keys its cache on. Observed, so a view that reads the
    /// cached score re-renders exactly when the log changes. Reads never
    /// bump it; the initialisers don't either (a property's own `didSet`
    /// does not fire during `init`), so a freshly opened document starts
    /// at 0 with nothing folded yet.
    private(set) var generation = 0

    /// Where this document currently lives on disk (tracked by the UI from
    /// the NSDocument bridge; nil while still an unsaved draft). Used to skip
    /// redundant iCloud mirroring for documents stored in the logs folder.
    @ObservationIgnored var knownFileURL: URL?

    /// The log is on its way to another file (`MainView.takeOwnFile`). A save
    /// begun now would go to the one being left; there is one afterwards.
    var isChangingFile: Bool { fileChange != nil }
    /// Which change that is, so one that gives up waiting ends only its own.
    @ObservationIgnored var fileChange: UUID?

    /// Where the operator's per-party message sets live between logs. Nil
    /// until the window wires the real store, so a document built in a test
    /// remembers nothing and no test can reach another through the memory.
    @ObservationIgnored var messageMemory: MessageMemory?

    /// The window's already-computed score for the save's stamp, wired like
    /// the flow's closures. Nil — no window yet, a test, an id with no rules
    /// installed, or a call off the main thread — falls back to computing
    /// the snapshot at save time, exactly as before.
    @ObservationIgnored var scoreSnapshotProvider: (() -> ScoreSnapshot?)?

    /// Whoever wants to hear about row changes — the RUMlogNG broadcaster —
    /// receives each mutation with the rows it touched (`QSOChange`). Undo
    /// and redo come back through the same four mutations, so a ⌘Z of a
    /// logged contact reports `.removed` with no extra code. Loading a
    /// document sets `log` directly and reports nothing. Nil until the
    /// window wires it, so a document built in a test tells no one.
    @ObservationIgnored var qsoObserver: ((QSOChange) -> Void)?

    /// The stamps of a log shared with a team; nil for one that never was.
    /// Taken out of `log` on opening and put back in every save, so there is
    /// one copy, and stamping a contact is not a second change to the log.
    @ObservationIgnored var teamLedger: TeamLedger?

    /// Marks a contact logged here with this station and transmitter while the
    /// log is shared (`TeamLink`). Nil otherwise.
    @ObservationIgnored var teamAttribution: ((QSO) -> QSO)?

    /// This Mac's id, from the window: a sign-on made on another Mac, in a
    /// copy of this file, is not one here.
    var stationID = ""

    /// Who is at the key here, if anyone has signed on (`OperatorSignOn`).
    var operatorOnDuty: String? {
        log.operatorOnDuty.flatMap { $0.station == stationID ? $0.call : nil }
    }

    /// A new operator sits down, or nil: the last one leaves. No undo — ⌘Z
    /// belongs to the log's contacts, like the Run and S&P switch.
    @MainActor
    func signOn(_ call: String?) {
        log.operatorOnDuty = call.map { OperatorOnDuty(call: $0, station: stationID) }
        recallOperatorMessages()
    }

    /// Whose recordings and F-key messages the keys send here; nil for the
    /// station's (`OperatorSignOn.messagesOwner`).
    var messagesOwner: String? {
        OperatorSignOn.messagesOwner(onDuty: operatorOnDuty, stationCall: log.station.callsign)
    }

    /// The F-key messages in force: the operator's own once they have changed
    /// them, else the station's. Not a copy of the station's, so a correction
    /// to those reaches everyone who has not made their own.
    var messages: MessageSets {
        messagesOwner.flatMap { log.operatorMessages[$0] } ?? log.messages
    }

    /// The set the operator saved last for this contest, in another log.
    @MainActor
    private func recallOperatorMessages() {
        guard let owner = messagesOwner, log.operatorMessages[owner] == nil,
              let sets = messageMemory?.forOperator(owner).messages(for: log.partyID) else { return }
        log.operatorMessages[owner] = sets
    }

    /// Nonisolated on purpose: `DocumentGroup`'s new-document factory runs on a
    /// background dispatch queue, so this must not touch main-actor state.
    /// The last station profile is read straight out of `Preferences.store`
    /// (thread-safe) rather than through the @MainActor `AppSettings.shared`.
    init() {
        var initial = ContestLog(partyID: "ksqp")
        initial.station = LogDocument.savedStationProfile() ?? StationProfile()
        self.log = initial
    }

    nonisolated static func savedStationProfile() -> StationProfile? {
        Preferences.store.data(forKey: "lastStationProfile")
            .flatMap { try? JSONDecoder().decode(StationProfile.self, from: $0) }
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        var opened = try LogDocument.decodeUpgrading(data)
        self.teamLedger = opened.team
        opened.team = nil
        self.log = opened
    }

    /// Decode-then-upgrade, split out from `init(configuration:)` because
    /// `ReadConfiguration` has no public initialiser and the open path's
    /// upgrade would otherwise be untestable.
    nonisolated static func decodeUpgrading(_ data: Data) throws -> ContestLog {
        upgradingUntouchedMessages(try ContestLog.decode(from: data))
    }

    /// A log saved before default macros followed the party's exchange shape
    /// carries the old fixed `{RST}` set. An untouched set — byte-identical to
    /// what shipped — carries no operator intent, so it is upgraded to the
    /// party's shape. An edited set is left alone for `MessagesEditor` to warn
    /// about; rewriting a customised message set behind the operator's back is
    /// worse than the bug.
    ///
    /// Separate from `ContestLog.init(from:)` on purpose: a `Codable` init must
    /// not touch the filesystem, and `ContestCatalog.contest(id:)` re-reads
    /// the user folders on every call.
    nonisolated static func upgradingUntouchedMessages(_ log: ContestLog) -> ContestLog {
        guard log.messages == MessageSets.standard else { return log }
        var upgraded = log
        upgraded.messages = defaultMessages(contestID: log.partyID, sideID: log.sideID)
        return upgraded
    }

    /// The contest an id names when it is its own exchange spec: one no
    /// party lowers into. Nil for a party's id — a party's messages, like
    /// its Setup, are read off the `PartyDefinition` shape.
    nonisolated static func catalogStandaloneContest(id: String) -> ContestDefinition? {
        guard PartyCatalog.party(id: id) == nil else { return nil }
        return ContestCatalog.contest(id: id)
    }

    /// How this document finds a standalone contest's rules: the catalog,
    /// everywhere but a test, which hands in a contest built on the spot
    /// rather than read a bundled one.
    @ObservationIgnored var standaloneContest: (String) -> ContestDefinition? = LogDocument.catalogStandaloneContest

    /// The F-key defaults for a log of `contestID` whose entrant is on
    /// `sideID`. A standalone contest's are what that side sends
    /// (`MessageSets.defaults(for:sideID:)`) — a W/VE entrant in ARRL DX and
    /// a DX one do not send the same exchange. A party's, and an unknown
    /// id's, are the side-less defaults they have always been; so are POTA's
    /// and a special event's, whose one side sends a report and nothing else.
    nonisolated static func defaultMessages(
        contestID: String, sideID: String,
        standalone: (String) -> ContestDefinition? = LogDocument.catalogStandaloneContest
    ) -> MessageSets {
        if let contest = standalone(contestID) {
            return MessageSets.defaults(for: contest, sideID: sideID)
        }
        return MessageSets.defaults(for: ContestCatalog.contest(id: contestID))
    }

    /// The RTTY defaults for a log of `contestID` whose entrant is on
    /// `sideID` — the fallback a log's RTTY set takes while it has none of
    /// its own (`MessageSets.rtty`), found the way `defaultMessages` finds
    /// the CW set. No party or contest file carries them.
    nonisolated static func defaultRTTYMessages(
        contestID: String, sideID: String,
        standalone: (String) -> ContestDefinition? = LogDocument.catalogStandaloneContest
    ) -> MessageSets.RTTYMessages {
        if let contest = standalone(contestID) {
            return MessageSets.rttyDefaults(for: contest, sideID: sideID)
        }
        return MessageSets.rttyDefaults(for: ContestCatalog.contest(id: contestID))
    }

    /// This log's RTTY defaults, for the side it is on now. Re-reads the
    /// catalog: call it once, not from a view body.
    var defaultRTTYMessages: MessageSets.RTTYMessages {
        Self.defaultRTTYMessages(contestID: log.partyID, sideID: log.sideID, standalone: standaloneContest)
    }

    func snapshot(contentType: UTType) throws -> SaveSnapshot {
        var saved = log
        saved.team = teamLedger
        return SaveSnapshot(log: saved, score: scoreSnapshotProvider.flatMap { $0() })
    }

    func fileWrapper(snapshot: SaveSnapshot, configuration: WriteConfiguration) throws -> FileWrapper {
        let data = try LogDocument.dataForSaving(snapshot.log, score: snapshot.score)
        // Best-effort iCloud mirror on every save; never blocks or fails the
        // primary write. Documents that already live in the logs folder ARE
        // the synced copy — mirroring them would trigger "file changed by
        // another application" churn.
        if CloudMirror.isEnabled, snapshot.log.setupCompleted, !CloudMirror.folderContains(knownFileURL) {
            // A team's Macs may mirror into one iCloud folder: each its own
            // copy, or one would write over a file another has open.
            let name = LogDocument.mirrorFileName(for: snapshot.log)
                + (snapshot.log.team?.isShared == true ? " (\(AppSettings.savedTeamStationName()))" : "")
            DispatchQueue.global(qos: .utility).async {
                CloudMirror.mirror(data: data, fileName: name)
            }
        }
        return FileWrapper(regularFileWithContents: data)
    }

    /// The bytes every save writes — to the document's own file and to the
    /// iCloud mirror alike: the log with its score as of this save stamped
    /// in (`ContestLog.stampingScoreSnapshot`), so the file itself is the
    /// contest history the dashboard reads. The document's model is not
    /// touched; the stamp lives in the file. A `score` the window already
    /// folded is stamped directly; nil computes it here, exactly as before.
    nonisolated static func dataForSaving(_ log: ContestLog, score: ScoreSnapshot? = nil) throws -> Data {
        if let score { return try log.stampingScoreSnapshot(using: score).encoded() }
        return try log.stampingScoreSnapshot().encoded()
    }

    /// The stem the export save panel offers: the log's own name — the file's
    /// for a saved document, the dated name the first auto-save is about to
    /// use for a draft. "2026-08-29 KSQP KE5CW.adi" sorts and reads; the bare
    /// callsign the exports used to offer did neither.
    nonisolated static func exportBaseName(fileURL: URL?, log: ContestLog) -> String {
        fileURL.map { $0.deletingPathExtension().lastPathComponent }
            ?? mirrorFileName(for: log)
    }

    /// Stable per-contest mirror name: dated by the first QSO (or today for
    /// an empty log) so a contest keeps one file across saves.
    nonisolated static func mirrorFileName(for log: ContestLog) -> String {
        defaultDisplayName(
            partyID: log.partyID,
            callsign: log.station.callsign,
            date: log.qsos.map(\.timestampUTC).min() ?? Date(),
            activatedParks: log.myPotaRefs,
            potaProgram: ContestCatalog.contest(id: log.partyID)?.potaProgram ?? false,
            eventName: log.eventName
        )
    }

    // MARK: Mutations (undoable, main-actor)

    var party: PartyDefinition? {
        PartyCatalog.party(id: log.partyID)
    }

    @MainActor
    func append(qsos: [QSO], undoManager: UndoManager?) {
        let onDuty = operatorOnDuty
        insert(qsos.map { row in
            var row = teamAttribution?(row) ?? row
            // A copy of a contact already says who made it.
            if row.operatorCall == nil { row.operatorCall = onDuty }
            return row
        }, undoManager: undoManager)
    }

    /// Rows as they are: new ones just marked, or deleted ones coming back
    /// exactly as they were, whoever is at the key now.
    @MainActor
    private func insert(_ qsos: [QSO], undoManager: UndoManager?) {
        log.qsos.append(contentsOf: qsos)
        let ids = Set(qsos.map(\.id))
        undoManager?.registerUndo(withTarget: self) { doc in
            MainActor.assumeIsolated {
                doc.remove(ids: ids, undoManager: undoManager)
            }
        }
        undoManager?.setActionName("Log Contact")
        if !qsos.isEmpty { qsoObserver?(.added(qsos)) }
    }

    /// Take a teammate's Contest Setup into this log, which has no contacts.
    /// The messages follow the contest, as they do when Setup changes it.
    @MainActor
    func adopt(_ setup: TeamSetup, undoManager: UndoManager?) {
        updateStation(
            setup.station(keeping: log.station), location: .outOfState(location: ""), partyID: setup.contestID,
            entryClassID: setup.entryClassID, myPotaRefs: setup.myPotaRefs, eventName: setup.eventName,
            sideID: setup.sideID, sentExchange: setup.sentExchange,
            selectedObjectives: setup.selectedObjectives, declaredBonuses: setup.declaredBonuses,
            bonusStations: .some(setup.bonusStations),
            undoManager: undoManager)
    }

    @MainActor
    func remove(ids: Set<UUID>, undoManager: UndoManager?) {
        let removed = log.qsos.filter { ids.contains($0.id) }
        log.qsos.removeAll { ids.contains($0.id) }
        undoManager?.registerUndo(withTarget: self) { doc in
            MainActor.assumeIsolated {
                doc.insert(removed, undoManager: undoManager)
            }
        }
        undoManager?.setActionName("Delete Contact")
        if !removed.isEmpty { qsoObserver?(.removed(removed)) }
    }

    @MainActor
    func removeGroup(groupID: UUID, undoManager: UndoManager?) {
        remove(ids: Set(log.qsos.filter { $0.groupID == groupID }.map(\.id)), undoManager: undoManager)
    }

    @MainActor
    func update(qso: QSO, undoManager: UndoManager?) {
        guard let idx = log.qsos.firstIndex(where: { $0.id == qso.id }) else { return }
        let old = log.qsos[idx]
        log.qsos[idx] = qso
        undoManager?.registerUndo(withTarget: self) { doc in
            MainActor.assumeIsolated {
                doc.update(qso: old, undoManager: undoManager)
            }
        }
        undoManager?.setActionName("Edit Contact")
        qsoObserver?(.replaced([.init(old: old, new: qso)]))
    }

    /// One field changed across many rows — the bulk editor's single mutation.
    ///
    /// Not `update(qso:)` in a loop. That registers one undo step per row, so
    /// reverting a change whose whole purpose was to touch fifteen rows would
    /// cost fifteen ⌘Z presses. One registration, one action name, one press
    /// back. Rows no longer in the log are skipped rather than re-appended —
    /// undo of a *deletion* is `append`'s job.
    @MainActor
    func update(qsos: [QSO], actionName: String, undoManager: UndoManager?) {
        let byID = Dictionary(qsos.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
        var previous: [QSO] = []
        var replacements: [QSOChange.Replacement] = []
        for idx in log.qsos.indices {
            guard let updated = byID[log.qsos[idx].id] else { continue }
            previous.append(log.qsos[idx])
            replacements.append(.init(old: log.qsos[idx], new: updated))
            log.qsos[idx] = updated
        }
        guard !previous.isEmpty else { return }
        undoManager?.registerUndo(withTarget: self) { doc in
            MainActor.assumeIsolated {
                doc.update(qsos: previous, actionName: actionName, undoManager: undoManager)
            }
        }
        undoManager?.setActionName(actionName)
        qsoObserver?(.replaced(replacements))
    }

    /// Changes another station of the team made (`TeamLink`), in one mutation
    /// of the log. Not undoable here — ⌘Z takes back what this Mac did — and
    /// not reported to `qsoObserver`: the station that made a change is the
    /// one that tells RUMlogNG and its linked logs.
    @MainActor
    func apply(_ merge: TeamMerge) {
        guard !merge.isEmpty else { return }
        var rows = log.qsos
        if !merge.removed.isEmpty { rows.removeAll { merge.removed.contains($0.id) } }
        if !merge.updated.isEmpty {
            let byID = Dictionary(merge.updated.map { ($0.id, $0) }, uniquingKeysWith: { _, last in last })
            for i in rows.indices { if let new = byID[rows[i].id] { rows[i] = new } }
        }
        // Present already only if the stamps and the contacts had parted; a
        // second copy of a contact is the one thing this must never make.
        let present = Set(rows.map(\.id))
        rows.append(contentsOf: merge.added.filter { !present.contains($0.id) })
        log.qsos = rows
    }

    /// A spot from either feed — cluster or hub — reached this session.
    /// An observation, not an operator edit, so it registers no undo: ⌘Z
    /// must never clear an integrity record. Direct mutation is the same
    /// dirty-tracking class as the Run/S&P binding, and the flag rides
    /// along with every subsequent save.
    @MainActor
    func noteSpotsUsed() {
        guard !log.usedSpots else { return }
        log.usedSpots = true
    }

    /// What a log's file should be called once its Contest Setup has gone from
    /// one whose default name was `old` to one with `new` — or nil to leave it:
    /// the operator named it themselves, or nothing in the name changed. The
    /// date the file was made under stays.
    ///
    /// A name of the app's own that says another of `contestIDs` than the log
    /// holds is put right too, whatever Setup was before: a log that changed
    /// contest in a build that did not rename would otherwise keep it for good.
    nonisolated static func fileName(_ current: String, from old: String, to new: String,
                                     contestIDs: Set<String> = []) -> String? {
        let date = current.prefix(10)
        guard date.wholeMatch(of: /\d{4}-\d{2}-\d{2}/) != nil else { return nil }
        let was = old.dropFirst(10), now = new.dropFirst(10), rest = current.dropFirst(10)
        // "… 2", or "… (RUN-1)": the app's own ways of telling copies apart.
        func isCopyMark(_ text: Substring) -> Bool { text.wholeMatch(of: /( \d+)?( \(.+\))?( \d+)?/) != nil }
        if rest.hasPrefix(now), isCopyMark(rest.dropFirst(now.count)) { return nil }
        if was != now, rest.hasPrefix(was), isCopyMark(rest.dropFirst(was.count)) { return "\(date)\(now)" }
        guard let parts = rest.wholeMatch(of: /\ (\S+) (\S+)(.*)/), isCopyMark(parts.3),
              contestIDs.contains(parts.1.lowercased()),
              OperatorSignOn.call(from: parts.2.replacingOccurrences(of: "-", with: "/")) != nil else { return nil }
        return "\(date)\(now)"
    }

    /// "2026-07-25 ALQP KE5CW" — default display name for unsaved logs. A
    /// POTA *activation* is named the way its submission file is —
    /// "2026-07-25-KE5CW@US-1234", the first park naming the outing
    /// (operator report 2, 2026-08-26); a hunter log, a missing callsign,
    /// and every party keep the standard scheme, so no existing log's name
    /// moves.
    /// The short name a log goes by where there is no room for the party's
    /// full name — the band map's title and header, so with several contests
    /// in tabs each map says whose it is. The token the file name carries:
    /// the party's id in capitals, or the park for a POTA activation.
    /// A special event log goes by its event's name — "WAS-250" — where it
    /// has one, as typed.
    nonisolated static func contestShortLabel(
        partyID: String, activatedParks: [String] = [], potaProgram: Bool = false,
        eventName: String = ""
    ) -> String {
        if potaProgram, let park = activatedParks.first, !park.isEmpty {
            return park.uppercased()
        }
        let event = eventName.trimmingCharacters(in: .whitespaces)
        return event.isEmpty ? partyID.uppercased() : event
    }

    /// A special event log's name carries its event's name where a party's
    /// carries the party id — "2026-12-16 WAS-250 W1AW-5". And no default
    /// name holds a `/`: a portable call's, or an event name's, becomes `-`,
    /// the rule saved file names already follow (`EventStation.fileNameSafe`).
    nonisolated static func defaultDisplayName(
        partyID: String, callsign: String, date: Date = Date(),
        activatedParks: [String] = [], potaProgram: Bool = false,
        eventName: String = ""
    ) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_US_POSIX")
        let call = EventStation.fileNameSafe(callsign.uppercased())
        if potaProgram, let park = activatedParks.first, !call.isEmpty {
            return "\(f.string(from: date))-\(call)@\(park.uppercased())"
        }
        let label = EventStation.fileNameSafe(
            contestShortLabel(partyID: partyID, eventName: eventName))
        var parts = [f.string(from: date), label]
        if !call.isEmpty { parts.append(call) }
        return parts.joined(separator: " ")
    }

    /// The editor's Save. The set is also banked under the log's party, so
    /// the next new log for that party starts from it (`MessageMemory`) —
    /// and undo banks the old set again. With an operator signed on the set
    /// is theirs, in the log and in the memory, and the station's is not
    /// touched; one the same as the station's is no set of their own.
    @MainActor
    func updateMessages(_ sets: MessageSets, undoManager: UndoManager?) {
        guard let owner = messagesOwner else { return store(sets, for: nil, undoManager: undoManager) }
        let stations = MessagesDraft(log.messages, rttyDefaults: defaultRTTYMessages).edited
        store(sets == log.messages || sets == stations ? nil : sets, for: owner, undoManager: undoManager)
    }

    /// `sets` is nil only for an operator, who then has none of their own.
    @MainActor
    private func store(_ sets: MessageSets?, for owner: String?, undoManager: UndoManager?) {
        let old = owner.map { log.operatorMessages[$0] } ?? log.messages
        if let owner {
            log.operatorMessages[owner] = sets
        } else if let sets {
            log.messages = sets
        }
        // Best effort, like the iCloud mirror: the set is safe in the log
        // file whatever happens to the memory, and a failure here must never
        // block the Save that already succeeded.
        do {
            let memory = owner.map { messageMemory?.forOperator($0) } ?? messageMemory
            if let sets {
                try memory?.remember(sets, for: log.partyID)
            } else {
                try memory?.forget(log.partyID)
            }
        } catch {
            NSLog("MessageMemory: could not remember \(log.partyID)'s messages: \(error)")
        }
        undoManager?.registerUndo(withTarget: self) { doc in
            MainActor.assumeIsolated {
                doc.store(old, for: owner, undoManager: undoManager)
            }
        }
        undoManager?.setActionName("Edit Messages")
    }

    @MainActor
    func updateStation(
        _ station: StationProfile,
        location: MyLocation,
        partyID: String,
        exchangeName: String? = nil,
        exchangeMember: String? = nil,
        entryClassID: String? = nil,
        myPotaRefs: [String]? = nil,
        eventName: String? = nil,
        sendsToLogbook: Bool? = nil,
        w1awStatesElsewhere: [String]? = nil,
        sideID: String? = nil,
        sentExchange: [String: [String]]? = nil,
        selectedObjectives: [String]? = nil,
        declaredBonuses: [String: Int]? = nil,
        // Two layers: `.some(nil)` is "the contest's own list", and leaving
        // it out leaves the log's as it is.
        bonusStations: [BonusStation]?? = .none,
        undoManager: UndoManager?
    ) {
        let (oldStation, oldLoc, oldParty) = (log.station, log.myLocation, log.partyID)
        let oldSideID = log.sideID
        let oldSentExchange = log.sentExchange
        let oldObjectives = log.selectedObjectives
        let oldBonuses = log.declaredBonuses
        let oldBonusStations = log.bonusStations
        let oldEventName = log.eventName
        let oldSendsToLogbook = log.sendsToLogbook
        let oldW1AWStates = log.w1awStatesElsewhere
        let oldMessages = log.messages
        let oldOperatorMessages = log.operatorMessages
        let oldMode = log.operatingMode
        let oldExchangeName = log.exchangeName
        let oldExchangeMember = log.exchangeMember
        let oldEntryClassID = log.entryClassID
        let oldMyPotaRefs = log.myPotaRefs
        log.station = station
        log.myLocation = location
        log.partyID = partyID
        if let exchangeName {
            log.exchangeName = exchangeName.trimmingCharacters(in: .whitespaces).uppercased()
        }
        if let exchangeMember {
            log.exchangeMember = exchangeMember.trimmingCharacters(in: .whitespaces).uppercased()
        }
        if let entryClassID {
            log.entryClassID = entryClassID.trimmingCharacters(in: .whitespaces)
        }
        // A contest that is its own exchange spec (`ContestSetup`): the side
        // is one of the contest's own, not the party pair `location` implies,
        // and what is sent is the whole map — its elements are the contest's,
        // not a party's location, name and member. After the three above, so
        // these are what the log keeps.
        if let sideID {
            log.sideID = sideID
        }
        if let sentExchange {
            log.sentExchange = sentExchange
        }
        if let selectedObjectives {
            log.selectedObjectives = selectedObjectives
        }
        if let declaredBonuses {
            log.declaredBonuses = declaredBonuses.filter { $0.value > 0 }
        }
        // One contest's stations are never another's.
        if let bonusStations {
            log.bonusStations = bonusStations
        } else if partyID != oldParty {
            log.bonusStations = nil
        }
        // Already grammar-checked by whatever offered them: the picker only
        // ever adds references `PotaRef` accepted.
        if let myPotaRefs {
            log.myPotaRefs = myPotaRefs
        }
        // A special event log's own settings. A name keeps the case it
        // was typed in — it is a name, not a token.
        if let eventName {
            log.eventName = eventName.trimmingCharacters(in: .whitespaces)
        }
        if let sendsToLogbook {
            log.sendsToLogbook = sendsToLogbook
        }
        if let w1awStatesElsewhere {
            log.w1awStatesElsewhere = w1awStatesElsewhere
        }
        // …and only an event log's. Setup can turn one into a party log, and
        // the name must not follow it there: it would title a Kansas log's
        // band map and file, key `{EVENT}`, and ride in the party's JSON.
        // Whatever the caller sent, a log of any other contest has none of them.
        if ContestCatalog.contest(id: partyID)?.eventStation != true {
            log.eventName = ""
            log.sendsToLogbook = false
            log.w1awStatesElsewhere = []
        }
        log.setupCompleted = true
        // Macros the operator never edited follow the new party: the set they
        // saved last for it (`MessageMemory`), or its defaults — this is what
        // gives a CQP log {SERIAL} instead of Kansas's {RST}, and a Skeeter
        // Hunt log last year's Skeeter Hunt messages. "Never edited" means
        // equal to the old party's defaults, or to the old party's remembered
        // set: this log's own edits are banked under the old party the moment
        // they are saved, so taking the new party's set loses nothing — the
        // old habit is one setup away. A set matching neither is theirs and
        // is left alone. Undo restores it exactly, below.
        //
        // A standalone contest's defaults are its side's
        // (`defaultMessages(contestID:sideID:)`), so the same rule moves an
        // untouched set when Setup moves the side: still the old side's
        // defaults — or the side-less ones a log starts with — it becomes the
        // new side's. For a party the two forms are one and nothing changes.
        let untouched = oldMessages == Self.defaultMessages(contestID: oldParty, sideID: oldSideID, standalone: standaloneContest)
            || oldMessages == MessageSets.defaults(for: standaloneContest(oldParty) ?? ContestCatalog.contest(id: oldParty))
            || oldMessages == messageMemory?.messages(for: oldParty)
        if untouched {
            log.messages = messageMemory?.messages(for: partyID)
                ?? Self.defaultMessages(contestID: partyID, sideID: log.sideID, standalone: standaloneContest)
        }
        // The operators' own sets were made for the old contest. Those banked
        // under it go, and whoever is signed on gets theirs for the new one.
        if partyID != oldParty {
            log.operatorMessages = log.operatorMessages.filter { call, sets in
                messageMemory?.forOperator(call).messages(for: oldParty) != sets
            }
        }
        recallOperatorMessages()
        // Crossing the state line is the one location change that implies a
        // different operating style — the in-state station is the multiplier
        // being chased and runs, the out-of-state station chases. Any other
        // edit (a callsign typo, a different county, a different state) must
        // not overwrite a deliberate mid-contest switch.
        if oldLoc.isInState != location.isInState {
            log.operatingMode = log.derivedOperatingMode
        }
        // What the next new log opens as. An event log's callsign is the
        // event's, so it must never become the remembered one: the identity
        // remembered before stays, and only this station's facts — grid,
        // county, zones, address — are taken (`EventStation`).
        if ContestCatalog.contest(id: partyID)?.eventStation == true {
            AppSettings.shared.lastStationProfile = EventStation.profileToRemember(
                station, previous: AppSettings.shared.lastStationProfile)
        } else {
            AppSettings.shared.lastStationProfile = station
        }
        undoManager?.registerUndo(withTarget: self) { doc in
            MainActor.assumeIsolated {
                doc.updateStation(
                    oldStation, location: oldLoc, partyID: oldParty,
                    exchangeName: oldExchangeName, exchangeMember: oldExchangeMember,
                    entryClassID: oldEntryClassID, myPotaRefs: oldMyPotaRefs,
                    eventName: oldEventName, sendsToLogbook: oldSendsToLogbook,
                    w1awStatesElsewhere: oldW1AWStates,
                    sideID: oldSideID, sentExchange: oldSentExchange,
                    selectedObjectives: oldObjectives, declaredBonuses: oldBonuses,
                    bonusStations: .some(oldBonusStations),
                    undoManager: undoManager
                )
                // Restore the macros and the mode exactly afterwards, whatever
                // the nested call's own re-derivation decided: both are
                // conditionally re-derived above, so without this, undo would
                // be a second guess rather than an exact inverse — and for the
                // mode, that guess is silent, because the value it lands on
                // is often the same one the operator chose by hand.
                // `setupCompleted` is deliberately not restored — a draft that
                // has been through Contest Setup stays through it.
                doc.log.messages = oldMessages
                doc.log.operatorMessages = oldOperatorMessages
                doc.log.operatingMode = oldMode
            }
        }
        undoManager?.setActionName("Change Station Setup")
    }
}
