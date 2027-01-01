import SwiftUI
import os
import UniformTypeIdentifiers
import os

struct MainView: View {
    @Bindable var document: LogDocument
    @Environment(\.undoManager) private var undoManager

    @State private var settings = AppSettings.shared
    /// The app's one radio, held the way `settings` is — every log window
    /// shares it, and this window counts itself in and out in `onAppear` /
    /// `onDisappear` so the link outlives any one of them.
    @State private var radio = RadioController.shared
    /// Everything the radio puts on the air goes through here. This view builds
    /// the context, calls the flow, and hands the returned transmission to the
    /// radio — it never decides what that transmission is.
    @State private var flow: EntryFlow
    /// The one score fold per log change. Everything in this window that
    /// used to fold the log itself — the sidebar, the table's flags, the
    /// advisor, the badge, the band map — reads this instead.
    @State private var liveScore: LiveScore
    @FocusState private var focusedField: EntryBar.Field?

    /// The RTTY pane's model — the app's one (`RTTYStore.shared`), since a
    /// radio hands over one receive stream; a test hands in its own.
    @State private var rttyStore: RTTYStore

    init(document: LogDocument, rttyStore: RTTYStore? = nil) {
        self.document = document
        // Built once with the document, not per body pass: the flow caches the
        // party lookup and owns the entry row's link to the log's QSO number.
        _flow = State(initialValue: EntryFlow(document: document))
        _liveScore = State(initialValue: LiveScore(document: document))
        _rttyStore = State(initialValue: rttyStore ?? .shared)
    }

    private var entry: EntryState { flow.entry }

    @State private var manualBand: Band = .m20
    @State private var manualRawMode = "CW"
    /// A typed mode this contest does not offer, refused — named inline in the
    /// radio bar until something answers it: the next typed command, a change
    /// of party, or the radio or the picker changing mode.
    @State private var refusedMode: String?

    @State private var showSetup = false
    @State private var showMessagesEditor = false
    @State private var editingQSO: QSO?
    @State private var bulkEditing: BulkEditSheet.Request?
    /// Why contacts chosen for deletion are still there.
    @State private var undeletedContacts: String?
    @State private var exportDoc: TextExportDocument?
    @State private var exportType: UTType = .plainText
    @State private var exportName = ""
    @State private var isExporting = false
    /// Why the last export could not run — the save panel refused, or the
    /// write failed — shown inline under the messages row until dismissed or
    /// the next export succeeds. Never a modal, and never silence: on
    /// 2026-08-15 ⌘E "did nothing" twelve times in a row while AppKit was
    /// logging "Unable to display save panel" (`AppIntegrity`).
    @State private var exportNotice: String?
    /// The linker's line for the notice strip: what became of the contact
    /// just logged here in the other open logs, or which way ⌥⌘L went.
    @State private var copyNotice: String?
    @State private var keyMonitor: Any?
    /// The second monitor: media keys (`.systemDefined`), watched only so an
    /// F-key that arrives as brightness or backlight can say so. Never
    /// consumed.
    @State private var mediaKeyMonitor: Any?
    /// The key monitor's readout and F-row notice — an object, not `@State`,
    /// so a keyDown invalidates the notice strip inside `EntrySection` alone,
    /// never this whole window.
    @State private var keyReadout = KeyReadout()
    /// The worked-before table's height, reported by `EntrySection` so the
    /// log table can give back exactly what that table takes. A plain value:
    /// this view re-renders only when it actually changes, not per keystroke.
    @State private var workedBeforeHeight: CGFloat = 0

    @State private var repeatCQ = false
    @State private var repeatTask: Task<Void, Never>?
    @State private var hostWindow: NSWindow?
    /// The window's frame, remembered across runs (`AppSettings.logWindowFrame`).
    /// Made with the window; released with the view.
    @State private var windowMemory: WindowFrameMemory?
    /// Where the window opened against where it was saved — the one line
    /// that tells a jump the operator saw from one the app made.
    private static let windowLog = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "window")
    private static let linkerLog = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "linker")
    /// ⌃⌘S, or the toolbar's Score button: the score sidebar hidden, so this
    /// window can be pushed into a corner while another keeps its sidebar.
    /// Per window, restored with it. The strip shows the total meanwhile.
    @SceneStorage("scoreSidebarHidden") private var scoreSidebarHidden = false

    /// The active party's recordings on this Mac and the recorder behind the
    /// Messages editor's Phone tab. Per window, like the flow.
    @State private var voiceStore = VoiceStore()
    /// Which tab the Messages editor opens on — ⇧⌘V lands on Phone.
    @State private var messagesEditorClass: ModeClass = .cw
    /// Which F-key slot the editor should open focused on, when it was opened
    /// from one. Nil when it was opened from the toolbar or ⇧⌘V, which are
    /// about the whole set rather than one key.
    @State private var messagesEditorSlot: Int?

    @State private var spotStore = SpotStore()
    @State private var spotClient = SpotClient()
    @State private var hubSpotClient = HubSpotClient()
    @State private var callHistoryClient = CallHistoryClient()
    @State private var dxccLabelClient = DXCCLabelClient()
    @State private var spaceWeatherClient = SpaceWeatherClient()
    @State private var scpClient = SCPClient()
    @State private var potaParkClient = PotaParkClient()
    /// The POTA activator board — the hunting feed (spec 2026-08-25
    /// decision 3). Polled while `SpottingPolicy.potaShouldPoll` says so.
    @State private var potaBoardClient = PotaBoardClient()
    /// Callsign lookup (QRZ/HamQTH). The configuration closure reads the
    /// live settings per lookup, so the pane's edits apply without a
    /// restart — and nothing here touches `AppSettings.shared` until a
    /// lookup actually runs.
    @State private var callbookClient = CallbookClient(configuration: {
        .init(qrzEnabled: AppSettings.shared.qrzEnabled,
              qrzUsername: AppSettings.shared.qrzUsername,
              hamqthEnabled: AppSettings.shared.hamqthEnabled,
              hamqthUsername: AppSettings.shared.hamqthUsername,
              primary: AppSettings.shared.callbookPrimary)
    })
    @State private var showLookupPopover = false
    /// Every row change to RUMlogNG, as N1MM contact packets (2026-09-07).
    /// Wired to the document in `onAppear`; the toolbar popover configures it.
    @State private var broadcaster = QSOBroadcaster()
    @State private var showBroadcastPopover = false
    /// The link to the team's other Macs — the app's one; this window's log is
    /// on it while the operator shares it (`TeamPane`, ⌥⌘N).
    @State private var teamLink = TeamLink.shared
    @State private var showTeamPopover = false
    @State private var showOperatorPopover = false
    /// A contact that waits for somebody to sign on, and the field its Return
    /// was pressed in.
    @State private var waitingCall: String?
    @State private var waitingField: EntryBar.Field?
    @State private var potaSpotClient = PotaSpotClient()
    /// Fans one confirmed spot out to every ticked network and keeps the
    /// receipt. Its transports are wired in `onAppear`, once the clients
    /// exist to wire them to.
    @State private var spotDispatcher = SpotDispatcher(transports: .init(
        sendClusterCommand: { _ in false }, postToHub: { _, _ in }, postToPota: { _ in }
    ))
    @State private var locationProvider = MacLocationProvider()
    @State private var showSpotSheet = false
    @State private var spotDraft = SpotDraft.empty
    /// Who the open sheet is for — it decides POTA's row (your park, or theirs).
    @State private var spotTarget = SpotNetworkAvailability.Target.myself
    /// The county the last self-spot went out for, so a rover is prompted when
    /// it moves — the moment that matters, and the one most often forgotten.
    @State private var lastSelfSpotCounty: String?
    @State private var spotPurgeTask: Task<Void, Never>?
    @State private var showClusterPopover = false
    @State private var clusterCommand = ""
    /// Session-scoped on purpose: a claim that is still wrong earns one nag
    /// per sitting, and the Cabrillo export stands it back up regardless.
    @State private var spotWarningDismissed = false
    /// Reference frequency for ⌘↑/⌘↓ when no live radio frequency exists.
    @State private var spotCursorKHz: Double?
    /// Run frequency captured when CQ is sent; ⌘J jumps back to it. Kept as
    /// the radio's dial (ruling R17); `cqShownHz` is what is drawn.
    @State private var cqMemory = CQFrequencyMemory()
    /// The CQ frequency as the operator sees it — the mark in RTTY.
    private var cqShownHz: Int? { cqMemory.shownHz(on: radio) }
    /// Which side of the CQ frequency the VFO was on at the last report — on
    /// it, near it, or away — so only a *change* of zone switches the mode
    /// (`TuningPolicy`). Reset to `.onFrequency` when a CQ frequency is
    /// captured; nil when there is none.
    @State private var cqZone: TuningPolicy.Zone?

    @State private var bandMapModel: BandMapModel?
    /// The needed multipliers on the air, for the sidebar's marks and ⌘G.
    @State private var spottedMults = SpottedMultModel()
    @State private var bandMapPanel: NSPanel?
    /// The panel's relationship to this window — floating, or bolted to its
    /// side (`settings.bandMapBolted`). Made with the panel; closed with it.
    @State private var bandMapBolt: BandMapBolt.Attachment?

    /// The decode list — FT8 and FT4 through WSJT-X (⇧⌘F). One for the app:
    /// this window's panel exists while this window owns the list
    /// (`DecodeListOwnership`), which is also what the link logs into.
    @State private var decodeListPanel: NSPanel?
    @State private var decodeListTracker: DecodeListPanelTracker?
    /// This window, to `DecodeListOwnership`.
    @State private var decodeListWindowID = UUID()

    private var party: PartyDefinition? {
        flow.party
    }

    /// Cabrillo exists for every party, and for a v2 contest only where its
    /// spec says so — POTA's says not (`cabrillo.submittable`).
    private var cabrilloOffered: Bool {
        CabrilloExporter.submittedContest(party: party, standalone: flow.standaloneContest) != nil
    }

    /// The log's contest as its own exchange spec (ARRL DX, Sweepstakes,
    /// Field Day) — what the log table, the edit sheets and the exports read
    /// in place of a party. `nil` for a party, POTA and a special event.
    private var contestForm: ContestEntryForm? {
        ContestEntryForm.ownExchange(contest: flow.standaloneContest, sideID: document.log.sideID)
    }

    /// The bands and mode classes the log's contest offers — a party's own,
    /// else the standalone contest's (`ContestOffer`).
    private var offeredBands: [Band] {
        ContestOffer.bands(party: party, standalone: flow.standaloneContest)
    }

    private var offeredModeClasses: [ModeClass]? {
        ContestOffer.modeClasses(party: party, standalone: flow.standaloneContest)
    }

    /// The one place the view describes "right now" to the flow. Built in a
    /// single property so there is a single place it can be got wrong, and so a
    /// test constructs the same value rather than reproducing the wiring.
    private var operatingContext: EntryFlow.Context {
        EntryFlow.Context(
            band: currentBand,
            modeClass: currentModeClass,
            rawMode: currentRawMode,
            freqKHz: radio.radioState?.frequencyKHz,
            radioConnected: radio.isConnected,
            cursor: esmCursor,
            keying: settings.keying,
            voiceMemoryCount: radio.voiceStatus.memoryCount,
            phoneSource: phoneSource,
            offersSpotCounty: settings.prefillExchangeFromSpots,
            rtty: radio.rttyStatus,
            recordingsUnreadyReason: radio.recordingModeUnreadyReason
        )
    }

    /// Where phone keys get their audio right now — the one place the setting,
    /// the connected radio and the audio path's readiness are combined
    /// (Article 11 as amended 2026-08-15). A radio that takes no audio from
    /// the Mac falls to its own memories, and the editor says so; a path that
    /// is merely not set up leaves the keys silent, never a different source.
    private var phoneSource: EntryFlow.PhoneSource {
        switch settings.phoneMessageSource {
        case .radioMemories:
            return .radioMemories
        case .recordings:
            switch radio.voicePathStatus {
            case .unsupported: return .radioMemories
            case .notReady: return .recordings(ready: false)
            // A ready road is withheld while the radio is not in a voice
            // mode (2026-12-17); the row's notice gives the reason.
            case .readyOverNetwork, .readyOverDevice: return .recordings(ready: radio.recordingsCanKey)
            }
        }
    }

    /// Whether the phone F-keys can do anything at all: the radio's recorder
    /// is ready, or the recordings path is.
    private var phoneKeysEnabled: Bool {
        switch phoneSource {
        case .radioMemories: radio.voiceStatus.isReady
        case .recordings(let ready): ready
        }
    }


    /// The document owns the mode so it survives a reopen. Writes go straight
    /// to `log` without registering undo — ⌘Z belongs to log edits, and an
    /// operator who toggles Run/S&P four times should not have to press it
    /// four times to reach a deleted QSO. The change rides along with the next
    /// save, which the QSO-append autosave triggers on the next contact.
    private var operatingMode: Binding<OperatingMode> {
        Binding(
            get: { document.log.operatingMode },
            set: { document.log.operatingMode = $0 }
        )
    }

    private var score: ScoreEngine.ScoreBreakdown {
        // One fold per log change, not one per read — reading it also
        // registers this view on `LogDocument.generation`, which is exactly
        // when the score can move.
        liveScore.breakdown
    }

    private var currentBand: Band {
        radio.radioState?.band ?? manualBand
    }

    private var currentRawMode: String {
        ModeCatalog.loggedRawMode(radio: radio.radioState?.rawMode, manual: manualRawMode, digital: digitalModeInForce)
    }

    /// The station's digital mode (`RadioController.digitalRawMode`), as
    /// declared, in every contest. Where this one bars it, the row earns
    /// nothing and the radio bar says so (`ModeCatalog.notices`); it is never
    /// swapped for a mode the contest offers (spec Open question #4, 2026-12-02).
    private var digitalModeInForce: String {
        radio.digitalRawMode.uppercased()
    }

    private var currentModeClass: ModeClass {
        ModeClass.classify(rawMode: currentRawMode)
    }

    var body: some View {
        splitContent
            // 360 holds the radio bar, the strip, the entry and message rows
            // and five log rows; the width is the pane's floor plus the
            // sidebar when it is shown. Two of these fit beside a panadapter
            // (2026-08-22). Narrower than its rows need, the rows fold.
            .frame(minHeight: 360)
            .onAppear(perform: onAppear)
            .onDisappear(perform: onDisappear)
            // A dialog in the middle of the screen, not a sheet: a window
            // against the bottom of the display would cut the sheet off.
            .background(CenteredDialog(isPresented: $showSetup, title: "Contest Setup") {
                SetupSheet(document: document, callHistory: callHistoryClient,
                           scp: scpClient, parks: potaParkClient,
                           locationProvider: locationProvider,
                           undoManager: undoManager,
                           close: { showSetup = false },
                           joinTeam: document.log.setupCompleted || !document.log.qsos.isEmpty
                               ? nil : { DispatchQueue.main.async { showTeamPopover = true } })
            })
            .sheet(isPresented: $showMessagesEditor) {
                MessagesEditor(document: document, settings: settings,
                               voiceStatus: radio.voiceStatus, voiceBank: radio.voiceBank,
                               voiceStore: voiceStore, radio: radio,
                               undoManager: undoManager,
                               onPlayToRadio: playRecordingToRadio,
                               initialClass: messagesEditorClass,
                               initialSlot: messagesEditorSlot)
            }
            .sheet(isPresented: $showSpotSheet) {
                if let scope = spotScope {
                    SpotSheet(
                        target: spotTarget,
                        scope: scope,
                        baseContext: spotContext(target: spotTarget, draftPark: spotDraft.park),
                        draft: $spotDraft,
                        onSend: { draft in
                            showSpotSheet = false
                            // Remember the ticks — for the networks that were
                            // on offer; an unavailable one keeps its old bit.
                            settings.spotNetworks = SpotNetwork.updatedPreference(
                                preferred: settings.spotNetworks,
                                available: SpotNetworkAvailability.available(
                                    in: spotContext(target: spotTarget, draftPark: draft.park)
                                ),
                                selected: draft.networks
                            )
                            spotDispatcher.send(draft, scope: scope)
                        },
                        onCancel: { showSpotSheet = false }
                    )
                }
            }
            .sheet(item: $editingQSO) { qso in
                EditQSOSheet(
                    original: qso,
                    party: party,
                    role: document.log.myLocation.isInState ? .inState : .outOfState,
                    contestEdit: contestForm.map(ContestRowEdit.init),
                    showsOperator: showsOperators
                ) { updated in
                    document.update(qso: updated, undoManager: undoManager)
                }
            }
            .sheet(item: $bulkEditing) { request in
                BulkEditSheet(
                    rows: request.rows,
                    allRows: document.log.qsos,
                    party: party,
                    isInState: document.log.myLocation.isInState,
                    contestForm: contestForm
                ) { updated in
                    document.update(
                        qsos: updated,
                        actionName: updated.count == 1
                            ? "Change 1 Contact" : "Change \(updated.count) Contacts",
                        undoManager: undoManager
                    )
                }
            }
            .fileExporter(
                isPresented: $isExporting,
                document: exportDoc,
                contentType: exportType,
                defaultFilename: exportName
            ) { result in
                // A failure to write is news; a cancel is not.
                if case .failure(let error) = result {
                    exportNotice = "Export failed — \(error.localizedDescription)"
                }
            }
            .toolbar { toolbarContent }
    }

    private var splitContent: some View {
        HSplitView {
            leftPane
                .layoutPriority(1)
            if !scoreSidebarHidden {
                ScoreSidebar(
                    log: document.log, party: party, score: score, members: flow.combinedMembers,
                    advisorInput: advisorInput, onTune: tune,
                    bandModeCounts: liveScore.bandModeCounts,
                    showsEventSpread: isEventLog,
                    contest: liveScore.contestScoreboard,
                    hoursLimit: OperatingHours.Limit(party: party, standalone: flow.standaloneContest),
                    spotted: spottedMults, currentBand: currentBand,
                    team: teamLink.isSharing(document) ? teamLink : nil, currentModeClass: currentModeClass
                )
            }
        }
    }

    /// Everything the Advisor reads, in one expression.
    ///
    /// A closure rather than a value because a rate reading and a trailing
    /// window are both functions of the instant they are taken at, and because
    /// building one on every body pass would cost a fold of the log for
    /// nothing — the section asks for it on its own thirty-second tick.
    private var advisorInput: (Date) -> Advisor.Input {
        { now in
            Advisor.Input.make(
                goal: settings.advisorGoal,
                log: document.log,
                party: party,
                score: score,
                reading: RateMeter.reading(timestamps: scoredTimestamps, now: now),
                currentBand: currentBand,
                currentModeClass: currentModeClass,
                spotsOnBand: visibleSpots(on:),
                spaceWeather: spaceWeatherClient.reading,
                followsBandPlan: settings.followBandPlan,
                mutedKinds: settings.advisorMutedKinds,
                now: now
            )
        }
    }

    /// Timestamps of the rows the score counts — the same exclusion
    /// `ScoreSidebar` makes before handing them to `RateMeter`, so the
    /// advisor's "12/hr last 10" is the figure in the rate column beside it.
    private var scoredTimestamps: [Date] {
        let excluded = score.dupeRowIDs
            .union(score.invalidRowIDs)
            .union(score.outOfScopeRowIDs)
        return document.log.qsos.filter { !excluded.contains($0.id) }.map(\.timestampUTC)
    }

    /// Spots on the current band after every filter — the band map and
    /// ⌘↑/⌘↓ work from this same list so they can't disagree.
    private var visibleSpotsOnBand: [Spot] {
        visibleSpots(on: currentBand)
    }

    /// The same list for any band, which is what the advisor needs to compare
    /// one against another. Each band is filtered against **its own** worked
    /// stations, because a call worked on 20 m is still workable on 40.
    private func visibleSpots(on band: Band) -> [Spot] {
        SpotFilter.filter(
            spotStore.spots(band: band),
            options: settings.spotFilterOptions(
                workedCalls: workedCalls(on: band),
                allowedModes: offeredModeClasses ?? [],
                workedCallCounties: workedCallCounties(on: band)
            )
        )
    }

    /// Calls already in the log on the current band+mode — grays their spots.
    private var workedCallsOnCurrentBandMode: Set<String> {
        workedCalls(on: currentBand)
    }

    private func workedCalls(on band: Band) -> Set<String> {
        liveScore.workedCalls(band: band, modeClass: currentModeClass)
    }

    /// The same, but paired with the county each contact was made in, so a
    /// mobile that has moved is not mistaken for a station already worked.
    /// `DupeChecker.RuleKey` counts a new county as a new contact; without
    /// this the band map would keep hiding a rover through every county it
    /// drives into, which is exactly where the multipliers are.
    private var workedCallCountiesOnCurrentBandMode: Set<String> {
        workedCallCounties(on: currentBand)
    }

    private func workedCallCounties(on band: Band) -> Set<String> {
        liveScore.workedCallCounties(band: band, modeClass: currentModeClass)
    }

    /// The radio bar with the radio-driven wiring — frequency, band, mode,
    /// speed, connection, and the voice path — pulled out of `leftPaneContent`
    /// so that VStack stays under the type-checker's budget (2026-08-04).
    private var radioBar: some View {
        RadioBar(
            settings: settings,
            radio: radio,
            party: party,
            standalone: flow.standaloneContest,
            manualBand: $manualBand,
            manualRawMode: $manualRawMode,
            loggedRawMode: currentRawMode,
            modeNotices: ModeCatalog.notices(refused: refusedMode, logged: currentRawMode, party: party)
        )
        .onChange(of: radio.radioState?.band) { revalidate() }
        .onChange(of: radio.radioState?.rawMode) { modeChanged() }
        // The knob: Run ⇄ S&P round the CQ frequency, and the call frame.
        .onChange(of: radio.radioState?.frequencyHz) { vfoMoved() }
        .onChange(of: radio.radioReportedWPM) { syncSpeedFromRadio() }
        .onChange(of: repeatCQ) { repeatCQChanged() }
        .onChange(of: radio.isConnected) { if !radio.isConnected { interruptRepeat(.disconnected) } }
        // The recordings path re-derives from the voice settings while
        // connected; `connect` derives it itself.
        .onChange(of: settings.voiceOutputDeviceUID) { radio.refreshVoicePath(settings: settings) }
        .onChange(of: settings.voicePTT) { radio.refreshVoicePath(settings: settings) }
        .onChange(of: settings.phoneMessageSource) { radio.refreshVoicePath(settings: settings) }
        // The flow reads recordings by value, like the call history file.
        .onChange(of: voiceStore.playable) { handRecordingsToFlow() }
    }

    /// The pane's content, separate from its `onChange` wiring: one
    /// expression holding both put the type-checker over its budget the day
    /// the super check strip joined the stack (2026-08-04). Splitting at an
    /// opaque seam bounds each half.
    private var leftPaneContent: some View {
        VStack(spacing: 0) {
            radioBar
            Divider()

            stationStrip
                .onChange(of: document.log.partyID) { applyDefaultDocumentName() }
                // A POTA activation is named for its park, so picking one in
                // Setup renames an unsaved draft the way a party pick does.
                .onChange(of: document.log.myPotaRefs) {
                    applyDefaultDocumentName()
                    refreshBandMapTitle()
                }
                .onChange(of: document.log.partyID) { voiceStore.partyID = document.log.partyID }
                .onChange(of: document.messagesOwner) { voiceStore.operatorCall = document.messagesOwner }
                .onChange(of: document.log.station.callsign) { applyDefaultDocumentName() }
                // A special event log is named for its event, in the draft's
                // title and on the band map.
                .onChange(of: document.log.eventName) {
                    applyDefaultDocumentName()
                    refreshBandMapTitle()
                }
                .onChange(of: document.log.setupCompleted) { autoSaveNewDocumentIfNeeded() }
                .onChange(of: document.log.qsos) {
                    autoSaveAfterChange()
                    // Every change to the log changes which multipliers are
                    // still needed — including a row deleted on another band.
                    bandMapModel?.log = document.log
                }
            Divider()

            // Directly above the entry row, and only in RTTY.
            rttyPane

            // The whole typing cluster in one child view, so a keystroke
            // invalidates it alone — this body reads no EntryState at all,
            // and the log table and sidebar re-render per contact, never per
            // character.
            EntrySection(
                document: document, flow: flow, settings: settings, radio: radio,
                callbookClient: callbookClient, potaParkClient: potaParkClient,
                bandMapModel: bandMapModel, keyReadout: keyReadout,
                context: { operatingContext },
                focus: $focusedField,
                workedBeforeHeight: $workedBeforeHeight,
                exportNotice: $exportNotice,
                copyNotice: $copyNotice,
                repeatCQ: $repeatCQ,
                repeatPaused: repeatPaused,
                cqFrequencyHz: cqShownHz,
                onLog: returnPressed,
                onTakeCallFrame: takeCallFrame,
                onSendMessage: sendMessageAt,
                onEditMessage: editMessageAt,
                onJumpToCQ: jumpToCQFrequency
            )
            Divider()

            logTable
        }
    }

    /// The RTTY pane and its wiring, behind one opaque seam
    /// (`RTTYPaneSlot`): `leftPaneContent` is at the type-checker's budget.
    private var rttyPane: some View {
        RTTYPaneSlot(
            store: rttyStore, radio: radio, document: document, flow: flow, spotStore: spotStore,
            qsyToleranceHz: settings.tuningToleranceHz.hz(for: .digital),
            radioOutputUID: settings.voiceOutputDeviceUID,
            status: rttyCallStatus,
            context: { operatingContext },
            onTakeCall: { takeHeardCall($0, how: .click) }
        )
    }

    /// A call heard in RTTY, judged the way the band map judges a spot at
    /// the frequency the pane is on.
    private func rttyCallStatus(_ call: String) -> SpotStatus {
        guard let model = bandMapModel, let hz = radio.radioState?.frequencyHz else { return .unworked }
        return model.status(for: Spot(call: call, freqKHz: Double(hz) / 1000, spotter: "", comment: "",
                                      receivedAt: Date(), source: .local))
    }

    /// The pane with its band-map and spot wiring — the first half of an
    /// `onChange` chain the type-checker cannot swallow whole (the same
    /// budget split as `leftPaneContent`). Document and settings wiring is
    /// the second half, in `leftPane`.
    private var leftPaneSpotWired: some View {
        leftPaneContent
        // The everyday entry row — call, two reports, the exchange, Log — on
        // one line with its padding (535 + 24; `ViewThatFits` picks the line
        // by its ideal width, Log button and all). The widest party's row
        // folds below ~770 (`WindowSizeTests`).
        .frame(minWidth: 560)
        .background(WindowAccessor { window in
            if hostWindow !== window { adoptHostWindow(window) }
            hostWindow = window
            applyDefaultDocumentName()
        })
        .onChange(of: manualBand) { revalidate() }
        .onChange(of: manualRawMode) { manualModeChanged() }
        .onChange(of: currentBand) { bandMapModel?.band = currentBand }
        .onChange(of: workedCallsOnCurrentBandMode) {
            bandMapModel?.workedCalls = workedCallsOnCurrentBandMode
        }
        .onChange(of: workedCallCountiesOnCurrentBandMode) {
            bandMapModel?.workedCallCounties = workedCallCountiesOnCurrentBandMode
            // The log changed, so which counties are still multipliers has too.
            bandMapModel?.log = document.log
        }
        // The marker follows the shown number — a change of its meaning
        // included. The zone is set where the frequency is captured, never
        // here: a change of meaning is no QSY.
        .onChange(of: cqShownHz) {
            bandMapModel?.cqKHz = cqShownHz.map { Double($0) / 1000 }
        }
        .onChange(of: settings.spotMaxAgeMinutes) {
            spotStore.maxAgeMinutes = settings.spotMaxAgeMinutes
            spotStore.purge(now: Date())
        }
        .onChange(of: settings.hubSpotMaxAgeMinutes) {
            spotStore.hubMaxAgeMinutes = settings.hubSpotMaxAgeMinutes
            spotStore.purge(now: Date())
        }
        .onChange(of: settings.hubSpotsEnabled) { syncHubSpotClient() }
        .onChange(of: settings.potaSpotsInParties) { syncPotaBoardClient() }
        .onChange(of: settings.qsoBroadcast) { broadcaster.configure(settings.qsoBroadcast) }
        // A special event log sends only once its own Setup switch says so.
        // And the spotting rule follows the contest too: an event log claims
        // nothing, so leaving one for a NON-ASSISTED entry drops the feeds.
        .onChange(of: document.log.partyID) {
            syncBroadcastHold()
            enforceSpottingPolicy()
        }
        .onChange(of: document.log.sendsToLogbook) { syncBroadcastHold() }
        // Who may join depends on all of these.
        .onChange(of: settings.teamIdentity) { teamIdentityChanged() }
        .onChange(of: TeamSetup(document.log)) { teamIdentityChanged() }
        // ⌥⌘L says which way it went, in the strip — the menu item carries
        // no checkmark (it may not read the setting at launch).
        .onChange(of: settings.copyContactsToInStateLogs) {
            copyNotice = settings.copyContactsToInStateLogs
                ? "Copying contacts to in-state logs is on (⌥⌘L)"
                : "Copying contacts to in-state logs is off (⌥⌘L)"
        }
        // The board lands in the same store as every other feed, wholesale
        // per poll — a row gone from the feed is QRT or expired. Receiving
        // spots is assistance, recorded exactly as the hub records it.
        .onChange(of: potaBoardClient.spots) {
            spotStore.replace(source: .pota, with: potaBoardClient.spots)
            if !potaBoardClient.spots.isEmpty { document.noteSpotsUsed() }
        }
    }

    /// The bolt's wiring: the two settings that fasten the band map to this
    /// window. Its own seam, between the spot and tuning halves, for the same
    /// type-checker reason.
    private var leftPaneBoltWired: some View {
        leftPaneSpotWired
        .onChange(of: settings.bandMapBolted) { applyBandMapBolt() }
        .onChange(of: settings.bandMapBoltSide) { applyBandMapBolt() }
        .onChange(of: settings.bandMapShown) { followBandMapShown() }
        // The decode list's Setup applied: a running link restarts with it.
        .onChange(of: settings.digitalLink) {
            DecodeListOwnership.shared.configChanged(settings.digitalLink)
        }
    }

    /// The mode and tuning wiring — its own seam for the same type-checker
    /// reason as the other two.
    private var leftPaneTuningWired: some View {
        leftPaneBoltWired
        // Leaving Run — by ⌘R or by tuning off the CQ frequency — takes Repeat
        // CQ down (N1MM: turned off "when … the mode changed to S&P"), and
        // the call frame follows the mode: empty in Run.
        .onChange(of: document.log.operatingMode) { operatingModeChanged() }
        .onChange(of: settings.callFrameEnabled) { refreshCallFrame() }
    }

    private var leftPane: some View {
        leftPaneTuningWired
        // Declaring NON-ASSISTED takes effect at once — an open connection is
        // dropped and the network spots come off the map, because a claim
        // that only applies to future spots is not a claim.
        .onChange(of: document.log.station.categoryAssisted) { enforceSpottingPolicy() }
        // A conflict that returns — spots on the record from an assisted
        // stretch, the claim now back to NON-ASSISTED — stands the badge back
        // up; going quiet leaves the dismissal alone.
        .onChange(of: spotClaimConflict) { _, conflict in
            spotWarningDismissed = SpottingPolicy.rearm(
                dismissed: spotWarningDismissed, conflict: conflict
            )
        }
        .onChange(of: document.log.myLocation.sentExchanges) { offerReSpotOnCountyChange() }
        // Setup is where a rover changes county, so the offer waits for it to
        // close rather than stacking a sheet on top of it.
        .onChange(of: showSetup) { _, isOpen in
            guard !isOpen else { return }
            // Setup is also where the callsign and the park arrive, and
            // there is no spotting without the one and no POTA without the
            // other.
            bandMapModel?.canSpot = canSpotStation
            offerReSpotOnCountyChange()
        }
        // The QSO number needs no re-seeding here: `EntryState.serialSent`
        // follows the log until the operator types over it, so a document that
        // is still `ksqp` when the entry appears picks up the real party's
        // numbering the moment Contest Setup chooses it.
        .onChange(of: document.log.partyID) {
            refusedMode = nil
            bandMapModel?.partyBands = offeredBands
            bandMapModel?.allowedModes = offeredModeClasses ?? []
            bandMapModel?.party = party
            bandMapModel?.contest = flow.standaloneContest
            bandMapModel?.canSpot = canSpotStation
            refreshBandMapTitle()
            syncHubSpotClient()
            syncPotaBoardClient()
            activateCallHistory()
            activateSuperCheck()
            checkDXCCLabels()
        }
        .onChange(of: settings.callHistoryEnabled) { activateCallHistory() }
        .onChange(of: settings.superCheckEnabled) { activateSuperCheck() }
    }

    /// All but those an N1MM station keeps: they can be deleted only there.
    private func deleteContacts(where isChosen: (QSO) -> Bool) {
        let chosen = document.log.qsos.filter(isChosen)
        let kept = chosen.filter { teamLink.keeperElsewhere(of: $0, in: document) != nil }
        document.remove(ids: Set(chosen.map(\.id)).subtracting(kept.map(\.id)), undoManager: undoManager)
        guard !kept.isEmpty else { return }
        let stations = Set(kept.compactMap { teamLink.keeperElsewhere(of: $0, in: document) }).sorted().formatted()
        undeletedContacts = kept.count == 1
            ? "\(kept[0].call) was logged at \(stations). N1MM lets only the station that logged a contact delete it, so ask its operator to."
            : "\(kept.count) of these contacts were logged at \(stations). N1MM lets only the station that logged a contact delete it, so ask its operator to."
    }

    private var logTable: some View {
        LogTable(
            rows: liveScore.displayRows,
            groupSizes: liveScore.groupSizes,
            score: score,
            party: party,
            onDeleteRows: { ids in deleteContacts { ids.contains($0.id) } },
            onDeleteGroup: { group in deleteContacts { $0.groupID == group.groupID } },
            onEdit: { editingQSO = $0 },
            showsPotaColumns: flow.standaloneContest.map { $0.rowShowsState || $0.rowShowsNotes } ?? false,
            showsOperator: document.log.qsos.contains { $0.operatorCall != nil },
            contestExchange: contestForm.map { ExchangeSummary.Columns(contest: $0.contest, sideID: $0.side) },
            onBulkEdit: { bulkEditing = BulkEditSheet.Request(rows: $0) },
            canSpot: canSpotStation,
            onSpotStation: { qso in
                beginSpot(
                    station: qso.call,
                    frequencyKHz: qso.freqKHz.map(Double.init),
                    location: qso.theirLoc,
                    target: .station,
                    park: qso.theirPotaRefs?.first ?? ""
                )
            }
        )
        // Whatever the history table takes, the log table gives back, so the
        // pane's minimum content height — and the window — never moves.
        .frame(minHeight: WorkedBeforeTable.logTableMin(tableHeight: workedBeforeHeight))
        .alert("Not Deleted", isPresented: Binding(
            get: { undeletedContacts != nil }, set: { if !$0 { undeletedContacts = nil } })) {
        } message: {
            Text(undeletedContacts ?? "")
        }
    }

    private func onDisappear() {
        pauseRepeat()
        if let monitor = keyMonitor {
            NSEvent.removeMonitor(monitor)
            keyMonitor = nil
        }
        if let monitor = mediaKeyMonitor {
            NSEvent.removeMonitor(monitor)
            mediaKeyMonitor = nil
        }
        spotPurgeTask?.cancel()
        spotPurgeTask = nil
        spottedMults.stop()
        spotClient.disconnect()
        broadcaster.shutdown()
        teamLink.detach(document)
        LogLinker.shared.unregister(document)
        document.qsoObserver = nil
        bandMapBolt?.close()
        bandMapBolt = nil
        bandMapPanel?.close()
        bandMapPanel = nil
        // The decode list's ownership rule (`DecodeListOwnership`): the link's
        // sink holds this window's document strongly, so a window going away
        // — closed, its tab closed, its document closed — must take its log
        // out of the link here, or WSJT-X's next contact would be appended to
        // a closed document. `windowClosed` does that: when this window owns
        // the list it stops the link (unkeyed, detached, WSJT-X put back), so
        // no link runs unseen with no log behind it; the last window out
        // stops it too.
        // The tracker goes first: this close is not the operator's.
        decodeListTracker?.invalidate()
        decodeListTracker = nil
        decodeListPanel?.close()
        decodeListPanel = nil
        DecodeListOwnership.shared.windowClosed(decodeListWindowID)
        // Not `disconnect()`: the radio is the app's, and another window may
        // still be logging on it. The last window out releases the port.
        radio.windowDidClose()
    }

    // MARK: Station strip

    private var stationStrip: some View {
        HStack(spacing: 10) {
            Label(
                document.log.station.callsign.isEmpty ? "No callsign — set up" : document.log.station.callsign,
                systemImage: "person.crop.square"
            )
            .font(.callout.weight(.semibold))

            operatorBadge

            if let party {
                Text(party.name)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else if let contest = flow.standaloneContest {
                // A v2-only contest (POTA) has no PartyDefinition on
                // purpose; its name belongs here, not a warning.
                Text(contest.name)
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                Label("Contest '\(document.log.partyID)' not found", systemImage: "exclamationmark.triangle.fill")
                    .foregroundStyle(.orange)
            }

            Text("From: \(document.log.myLocation.displayText.isEmpty ? "—" : document.log.myLocation.displayText)")
                .font(.callout.monospaced())
                .foregroundStyle(document.log.myLocation.sentExchanges.count > 1 ? .blue : .secondary)

            if document.log.myLocation.sentExchanges.count > 1 {
                Text("COUNTY LINE — logs ×\(document.log.myLocation.sentExchanges.count)")
                    .font(.caption.weight(.bold))
                    .padding(.horizontal, 6)
                    .padding(.vertical, 2)
                    .background(.blue.opacity(0.2), in: Capsule())
            }

            if SpottingPolicy.isVisible(
                conflict: spotClaimConflict,
                dismissed: spotWarningDismissed
            ) {
                HStack(spacing: 5) {
                    Label(SpottingPolicy.badge, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption.weight(.bold))
                    Button {
                        spotWarningDismissed = true
                    } label: {
                        Image(systemName: "xmark.circle.fill")
                    }
                    .buttonStyle(.plain)
                    .keyboardShortcut(".", modifiers: .command)
                    .accessibilityLabel("Dismiss assisted-category warning")
                    .help("Dismiss for this sitting (⌘.) — it returns at Cabrillo export")
                }
                .padding(.horizontal, 6)
                .padding(.vertical, 2)
                .background(.orange.opacity(0.2), in: Capsule())
                .foregroundStyle(.orange)
                .help(SpottingPolicy.detail)
            }

            spotReceiptCapsule

            Spacer()

            // The total, while the sidebar that normally carries it is hidden.
            if scoreSidebarHidden {
                let noOneScore = ScoreSidebar.hasNoOneScore(party: party, eventLog: isEventLog)
                Text(noOneScore ? "\(score.validQSOs.formatted()) QSOs" : "\(score.total.formatted()) pts")
                    .font(.callout.monospacedDigit().weight(.semibold))
                    .help(noOneScore ? "Contacts — the sidebar is hidden; ⌃⌘S shows it"
                                     : "Claimed score — the sidebar is hidden; ⌃⌘S shows it")
            }

            Text("\(currentBand.rawValue) \(currentRawMode)")
                .font(.callout.monospaced().weight(.semibold))

            Button("Setup…") { showSetup = true }
                .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 6)
    }

    /// What became of the last spot — a state per network, live — beside the
    /// other notices. Its own view, so the strip's expression grows by one
    /// name; every string and rule is `SpotReceipt`'s.
    @ViewBuilder
    private var spotReceiptCapsule: some View {
        if let receipt = spotDispatcher.receipt {
            SpotReceiptView(
                receipt: receipt,
                onRetry: retryFailedSpotNetworks,
                onDismiss: { spotDispatcher.dismiss() }
            )
        }
    }

    @ToolbarContentBuilder
    private var toolbarContent: some ToolbarContent {
        ToolbarItemGroup {
            // One export affordance, two formats. The shortcuts on the items
            // are the menu's badge text — the keystrokes themselves are
            // handled by the key monitor (KeyMonitorGate), which consumes
            // them first wherever document focus rules allow an export.
            Menu {
                Button("ADIF (.adi)…") { exportADIF() }
                    .keyboardShortcut("e", modifiers: .command)
                if cabrilloOffered {
                    Button("Cabrillo (.log)…") { exportCabrillo() }
                        .keyboardShortcut("e", modifiers: [.command, .shift])
                }
                if !AdifExporter.ownParks(log: document.log).isEmpty {
                    Button("For POTA — one file per park…") { exportPota() }
                        .keyboardShortcut("e", modifiers: [.command, .option])
                }
            } label: {
                Label("Export", systemImage: "square.and.arrow.up")
            }
            .help("Export the log — ADIF (⌘E), Cabrillo (⇧⌘E), or POTA files (⌥⌘E)")
            .shortcutHint("⌘E · ⇧⌘E · ⌥⌘E")

            // Its own view: the label follows the operating mode and the
            // typed call, and those reads must land on the button, not on
            // this whole window's body (the keystroke fence, 2026-08-30).
            SpotToolbarButton(
                document: document, flow: flow,
                canSpot: { canSpot(target: $0) },
                action: beginSpotForMode
            )

            Button {
                messagesEditorClass = .cw
                messagesEditorSlot = nil
                showMessagesEditor = true
            } label: {
                Label("Messages", systemImage: "keyboard")
            }
            .help("F-key messages — CW text, phone recordings made here, and RTTY text "
                  + "(⇧⌘V opens the Phone tab, ⇧⌘Y the RTTY tab)")
            .shortcutHint("⇧⌘V phone · ⇧⌘Y RTTY")
            // Article 7 — the Phone and RTTY tabs' keyboard paths. Invisible
            // buttons carry the shortcuts, the pattern the Run/S&P toggle uses.
            .background {
                Button("Voice Messages") {
                    messagesEditorClass = .phone
                    messagesEditorSlot = nil
                    showMessagesEditor = true
                }
                .keyboardShortcut("v", modifiers: [.command, .shift])
                .opacity(0)
                .accessibilityHidden(true)
            }
            .background {
                Button("RTTY Messages") {
                    messagesEditorClass = .digital
                    messagesEditorSlot = nil
                    showMessagesEditor = true
                }
                .keyboardShortcut("y", modifiers: [.command, .shift])
                .opacity(0)
                .accessibilityHidden(true)
            }

            Button {
                toggleBandMap()
            } label: {
                Label("Band Map", systemImage: "ruler")
            }
            .help("Band map — spots by frequency with the VFO marker (⌘B)")
            .shortcutHint("⌘B")

            Button {
                scoreSidebarHidden.toggle()
            } label: {
                Label("Score", systemImage: "sidebar.trailing")
                    .foregroundStyle(scoreSidebarHidden ? .secondary : .primary)
            }
            .keyboardShortcut("s", modifiers: [.control, .command])
            .help(scoreSidebarHidden
                  ? "Show the score sidebar (⌃⌘S)"
                  : "Hide the score sidebar (⌃⌘S) — the window can then shrink to half a display, and the strip shows the total")
            .shortcutHint("⌃⌘S")

            Button {
                showClusterPopover.toggle()
            } label: {
                Label(
                    "Spots",
                    systemImage: spotClient.status == .connected
                        ? "antenna.radiowaves.left.and.right.circle.fill"
                        : "antenna.radiowaves.left.and.right"
                )
                .foregroundStyle(spotClient.status == .connected ? .green : .primary)
            }
            .help("DX cluster connection for spots — click a spot to tune, ⌘↑ / ⌘↓ to step")
            .popover(isPresented: $showClusterPopover) {
                clusterPopover
            }

            Button {
                showLookupPopover.toggle()
            } label: {
                Label("Lookup", systemImage: "person.text.rectangle")
            }
            .help("Callsign lookup — QRZ and HamQTH credentials. Advisory only; a lookup never fills an exchange field")
            .popover(isPresented: $showLookupPopover) {
                CallbookSettingsPane(client: callbookClient)
            }

            Button {
                showBroadcastPopover.toggle()
            } label: {
                Label("RUMlog", systemImage: broadcastIsLive ? "paperplane.fill" : "paperplane")
                    .foregroundStyle(broadcastTint)
            }
            .help("Send every QSO to RUMlogNG as it is logged — N1MM's UDP packets. ⇧⌘L sends the whole log again")
            .shortcutHint("⇧⌘L")
            .popover(isPresented: $showBroadcastPopover) {
                QSOBroadcastPane(broadcaster: broadcaster, sendWholeLog: sendWholeLogToRUMlog)
            }

            Button {
                showTeamPopover.toggle()
            } label: {
                Label("Multi-Op Network", systemImage: teamLink.isSharing(document) ? "person.3.fill" : "person.3")
                    .foregroundStyle(teamTint)
            }
            .keyboardShortcut("n", modifiers: [.command, .option])
            .help("Multi-op network — keep one log with the other stations (⌥⌘N)")
            .shortcutHint("⌥⌘N")
            .popover(isPresented: $showTeamPopover) {
                TeamPane(document: document, link: teamLink, setSharing: setTeamSharing,
                         signOn: { call in
                             document.signOn(call)
                             teamLink.operatorChanged(in: document)
                         },
                         adopt: { adoptTeamSetup($0) })
            }

            LogsFolderButton(
                logURL: { nsDocument?.fileURL },
                folderChanged: {
                    // The recordings and the message sets follow the folder,
                    // and earlier contests are the ones in it.
                    voiceStore.reload()
                    adoptMessageSetsIntoCloudFolder()
                    loadArchiveIndex()
                    autoSaveNewDocumentIfNeeded()
                },
                moveLogHere: moveLogToFolder)
        }
    }

    // MARK: DX cluster popover

    private var clusterPopover: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("DX Cluster")
                .font(.headline)
            HStack(spacing: 6) {
                TextField("dxc.example.com", text: $settings.clusterHost)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 180)
                TextField("Port", value: $settings.clusterPort, format: .number.grouping(.never))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 60)
            }
            if !settings.clusterHistory.isEmpty {
                Menu("Recent Clusters") {
                    ForEach(settings.clusterHistory, id: \.self) { entry in
                        Button(entry) {
                            if let parsed = ClusterHistory.parse(entry) {
                                settings.clusterHost = parsed.host
                                settings.clusterPort = Int(parsed.port)
                                connectCluster()
                            }
                        }
                    }
                    Divider()
                    Button("Clear List") { settings.clusterHistory = [] }
                }
                .menuStyle(.borderlessButton)
                .fixedSize()
            }

            VStack(alignment: .leading, spacing: 4) {
                Text("On connect")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                TextField("sh/dx 30", text: $settings.clusterCommands, axis: .vertical)
                    .textFieldStyle(.roundedBorder)
                    .font(.callout.monospaced())
                    .lineLimit(2...4)
                    .frame(width: 246)
                    .help("Commands sent after login, one per line. sh/dx backfills recent spots.")
            }

            Toggle("Connect automatically when a contest opens", isOn: $settings.clusterAutoConnect)
                .font(.callout)

            // The block is stated where the connect controls are, so a
            // switched-off Connect button is never a mystery.
            if !spottingAllowed {
                Label(SpottingPolicy.blockedReason, systemImage: "lock.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                    .frame(maxWidth: 250, alignment: .leading)
            }

            Text("Spot filters (continent, mode, band, age) live in the band map window — ⌘B.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 250, alignment: .leading)

            HStack(spacing: 8) {
                if spotClient.status == .disconnected {
                    Button("Connect") { connectCluster() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(!spottingAllowed)
                } else {
                    Button("Disconnect") {
                        spotClient.disconnect()
                    }
                }
                switch spotClient.status {
                case .disconnected:
                    Text("Not connected").foregroundStyle(.secondary)
                case .connecting:
                    Text("Connecting…").foregroundStyle(.orange)
                case .loggingIn:
                    Text("Logging in…").foregroundStyle(.orange)
                case .connected:
                    Label(
                        "\(spotClient.spotsReceived) spots",
                        systemImage: "checkmark.circle.fill"
                    )
                    .foregroundStyle(.green)
                }
            }
            .font(.callout)
            if let error = spotClient.lastError {
                Label(error, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .frame(maxWidth: 250, alignment: .leading)
            }

            if spotClient.status != .disconnected || !spotClient.console.isEmpty {
                nodeConsole
            }
            Text("Logs in with your callsign. Spots for the current band appear in the sidebar and band map — click to tune, ⌘↑ / ⌘↓ to step through them.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .frame(maxWidth: 250, alignment: .leading)
        }
        .padding(14)
    }

    /// Everything the node has said, plus a box to talk back to it. Without
    /// this a node that rejects a login or needs a SET/… command just looks
    /// like "connected, no spots".
    private var nodeConsole: some View {
        VStack(alignment: .leading, spacing: 4) {
            Text("Node")
                .font(.caption)
                .foregroundStyle(.secondary)
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 1) {
                        ForEach(Array(spotClient.console.enumerated()), id: \.offset) { index, line in
                            Text(line)
                                .font(.system(size: 10, design: .monospaced))
                                .foregroundStyle(line.hasPrefix(">") ? Color.accentColor : .secondary)
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .id(index)
                        }
                    }
                    .padding(4)
                }
                .frame(width: 250, height: 140)
                .background(.background.secondary, in: RoundedRectangle(cornerRadius: 5))
                .onChange(of: spotClient.console.count) {
                    proxy.scrollTo(spotClient.console.count - 1, anchor: .bottom)
                }
            }
            HStack(spacing: 4) {
                TextField("command (e.g. sh/dx 30)", text: $clusterCommand)
                    .textFieldStyle(.roundedBorder)
                    .font(.caption.monospaced())
                    .onSubmit(sendClusterCommand)
                Button("Send", action: sendClusterCommand)
                    .controlSize(.small)
                    .disabled(clusterCommand.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            .frame(width: 250)
            .disabled(spotClient.status == .disconnected)
        }
    }

    private func sendClusterCommand() {
        spotClient.send(clusterCommand)
        clusterCommand = ""
    }

    /// Whether this entry's declared category permits incoming spots at all.
    private var spottingAllowed: Bool {
        SpottingPolicy.allowsIncomingSpots(document.log.station.categoryAssisted,
                                           eventStation: isEventLog)
    }

    /// A log operated under an event's callsign — the contest's own trait.
    /// It has two calls and no entry category.
    private var isEventLog: Bool {
        flow.standaloneContest?.eventStation == true
    }

    /// The call this log signs in and posts spots as: the operator's own in
    /// an event log — a cluster account is a person's — and the station
    /// callsign everywhere else (`EventStation.loginCall`).
    private var loginCall: String {
        EventStation.loginCall(log: document.log, contest: flow.standaloneContest)
    }

    /// Whether spots on the record contradict a NON-ASSISTED claim. An event
    /// log claims nothing, so never there.
    private var spotClaimConflict: Bool {
        SpottingPolicy.claimConflict(recorded: document.log.spotsContradictNonAssistedClaim,
                                     eventStation: isEventLog)
    }

    /// Make the world match the declared category: no feeds, and no spots
    /// left on the map from before the declaration. Runs whenever the claim
    /// changes, so a mid-contest switch to NON-ASSISTED takes effect at once
    /// rather than at the next launch.
    private func enforceSpottingPolicy() {
        guard !spottingAllowed else {
            syncHubSpotClient()  // back to ASSISTED: the hub may resume
            syncPotaBoardClient()  // and the board with it
            return
        }
        spotClient.disconnect()
        hubSpotClient.stop()
        spotStore.removeNetworkSpots()
        // The claim governs contest assistance; POTA itself has no assisted
        // category, so a POTA log's board feed survives the sweep (the sync
        // stops it in party logs, where the claim does apply) and its rows
        // come straight back rather than flapping until the next poll.
        syncPotaBoardClient()
        if potaBoardClient.isPolling {
            spotStore.replace(source: .pota, with: potaBoardClient.spots)
        }
    }

    private func connectCluster() {
        // The one gate every path funnels through — the button, the Recent
        // Clusters menu, and auto-connect all land here.
        guard spottingAllowed else { return }
        let port: UInt16 = (1...65535).contains(settings.clusterPort)
            ? UInt16(settings.clusterPort) : 7300
        spotClient.connect(
            host: settings.clusterHost,
            port: port,
            callsign: loginCall,
            initialCommands: settings.clusterCommands
        )
        guard spotClient.status != .disconnected else { return }  // refused (no host/call)
        settings.clusterHistory = ClusterHistory.adding(
            ClusterHistory.entry(host: settings.clusterHost, port: Int(port)),
            to: settings.clusterHistory
        )
    }

    // MARK: Actions

    private func onAppear() {
        // The per-party message memory, before Contest Setup can read it: a
        // new Skeeter Hunt log starts from last year's Skeeter Hunt messages
        // — from the iCloud logs folder when one is chosen, so the other Macs
        // start from the same set.
        document.messageMemory = .standard
        adoptMessageSetsIntoCloudFolder()
        // New (or never-configured) contests go straight to Contest Setup.
        if !document.log.setupCompleted {
            showSetup = true
        }
        focusedField = .call
        flow.onAppear(operatingContext)
        installKeyMonitor()
        // The party's recordings load and render off the main actor; the
        // `onChange` on `rendered` hands them to the flow when they land.
        document.stationID = settings.teamStationID
        voiceStore.operatorCall = document.messagesOwner
        voiceStore.partyID = document.log.partyID
        // Counted in first: a window that finds the radio already up is
        // counted like the one that brought it up, and `autoConnect` is a
        // no-op on a live link.
        radio.windowDidOpen()
        // What this station sends in RTTY shows in this window's pane, whose
        // decoding pauses while it goes out.
        radio.rttyStore = rttyStore
        radio.autoConnect(settings: settings)
        registerWithDecodeList()

        // A spot can only get this far under an ASSISTED declaration, so the
        // record is of assistance legitimately taken — and it is what makes a
        // later switch to NON-ASSISTED visible, since prevention cannot reach
        // backwards into contacts already made.
        spotClient.onSpot = { spot in
            spotStore.add(spot)
            document.noteSpotsUsed()
            // Our own spot coming back is the node's proof of receipt.
            spotDispatcher.noteIncomingSpot(spot)
        }
        // Hub spots land in the same store, so the band map, filters, stacking
        // and ⌘↑/⌘↓ treat them exactly like any other spot — including the
        // assisted-category record.
        hubSpotClient.onSpots = { spots in
            for spot in spots { spotStore.add(spot) }
            if !spots.isEmpty { document.noteSpotsUsed() }
        }
        // An activator hunting me is on the board; typing his call brings
        // his park along (operator report 2, 2026-08-25). The store keeps
        // only the current board — a row gone from the feed answers nil.
        flow.parkOnBoard = { [weak spotStore] call in
            spotStore?.all.last {
                $0.source == .pota && $0.call == call.uppercased()
            }?.park
        }
        // …and the park names its state for the State offer, from the
        // offline directory (operator request, 2026-08-25).
        flow.parkLocation = { [weak potaParkClient] ref in
            potaParkClient?.directory?.park(reference: ref)?.locationDesc
        }
        // The MASTER.SCP scan leaves the main actor in the window — a call
        // keystroke costs it nothing; the strip fills a few ms later, always
        // for the freshest fragment.
        flow.scpScanMode = .background
        // The log's current key sets, so the badge and the dupe warning are
        // answered per keystroke without re-scoring the log. Closures, not
        // values: `LiveScore` refolds lazily when the log changes, and the
        // flow must always see that fold, never a stashed one.
        flow.currentMultKeys = { [weak liveScore] in liveScore?.multiplierKeys }
        flow.loggedDupeKeys = { [weak liveScore] in liveScore?.dupeKeys }
        flow.loggedRuleKeys = { [weak liveScore] in liveScore?.ruleDupeKeys }
        // The save's stamp reuses the fold the window already holds — the
        // write path used to re-score the log twice per contact. Off the
        // main thread, or for an id with no rules installed, the provider
        // answers nil and the save computes as before.
        document.scoreSnapshotProvider = { [weak liveScore, weak document] in
            guard Thread.isMainThread else { return nil }
            return MainActor.assumeIsolated {
                guard let liveScore, let document, liveScore.scoresWithRules else { return nil }
                return ScoreSnapshot.make(
                    breakdown: liveScore.breakdown,
                    bandModeCounts: liveScore.bandModeCounts,
                    log: document.log
                )
            }
        }
        wireSpotDispatcher()
        syncHubSpotClient()
        syncPotaBoardClient()
        // Every row change to RUMlogNG. The scoring closure reads the fold
        // the window keeps for the table — the same generation, so no
        // second fold — and is never called while sending is off.
        broadcaster.configure(settings.qsoBroadcast)
        syncBroadcastHold()
        document.qsoObserver = { [weak broadcaster, weak document, weak liveScore] change in
            guard let broadcaster, let document else { return }
            broadcaster.handle(
                change, log: document.log,
                contest: ContestCatalog.contest(id: document.log.partyID),
                scoring: { Self.rowScoring($0, liveScore: liveScore) }
            )
            // To the team's other Macs, where this log is shared.
            TeamLink.shared.note(change, in: document)
            // And to the other open logs: a contact logged out-of-state is
            // copied into the in-state log and kept in step (`LogLinker`).
            // After the broadcaster, so RUMlogNG hears the original first.
            LogLinker.shared.handle(change, in: document)
        }
        flow.teamSerial = { [weak document] logNext, isInUse in
            document.flatMap { TeamLink.shared.serial(logNext: logNext, isInUse: isInUse, in: $0) }
        }
        // Once a window this one replaces has let go of the link: it goes
        // after this one has come (`QSOPartyLoggerApp`, a file reloaded).
        DispatchQueue.main.async { rejoinTeam() }
        flow.needsOperator = { [weak document] in
            document.map { TeamLink.shared.isSharing($0) && $0.operatorOnDuty == nil } ?? false
        }
        AppUpdater.shared.start()
        LogLinker.shared.register(
            document,
            keep: { keepLinkedChange() },
            notify: { copyNotice = $0 }
        )
        // The download may land after the operator has moved to another
        // contest; the tag check keeps a late file from leaking into it.
        callHistoryClient.onIndex = { [weak flow] contestID, parsed in
            guard let flow, flow.callHistoryFeed?.id == contestID else { return }
            flow.callHistoryIndex = (contestID, parsed)
            bandMapModel?.callHistory = parsed
            spottedMults.callHistory = parsed
        }
        scpClient.onDatabase = { [weak flow] database in
            flow?.updateSCPDatabase(database)
        }
        activateCallHistory()
        activateSuperCheck()
        checkDXCCLabels()
        checkSpaceWeather()
        // Any keychain ask a copy of the app will raise happens here, at
        // window-open — never an hour into a contest when a lookup session
        // expires (KSQP operator report, 2026-08-31).
        callbookClient.prewarmCredentials()
        if settings.clusterAutoConnect,
           !settings.clusterHost.trimmingCharacters(in: .whitespaces).isEmpty,
           !loginCall.isEmpty,
           spotClient.status == .disconnected {
            connectCluster()
        }
        spotPurgeTask = Task {
            while !Task.isCancelled {
                try? await Task.sleep(nanoseconds: 60_000_000_000)
                spotStore.purge(now: Date())
            }
        }

        spotStore.maxAgeMinutes = settings.spotMaxAgeMinutes
        loadArchiveIndex()

        if bandMapModel == nil {
            let model = BandMapModel(radio: radio, spotStore: spotStore, settings: settings)
            model.band = currentBand
            model.workedCalls = workedCallsOnCurrentBandMode
            model.partyBands = offeredBands
            model.allowedModes = offeredModeClasses ?? []
            model.workedCallCounties = workedCallCountiesOnCurrentBandMode
            model.party = party
            model.contest = flow.standaloneContest
            model.log = document.log
            model.archiveIndex = flow.archiveIndex
            model.callHistory = flow.callHistoryIndex?.parsed
            model.onTuneSpot = { tune(to: $0) }
            model.onTuneKHz = { qsyTo(kHz: $0) }
            model.currentMultKeys = { [weak liveScore] in liveScore?.multiplierKeys }
            model.canSpot = canSpotStation
            model.onSpotStation = { spot in
                // A spot names no park, but the log may: a station worked
                // park-to-park earlier is offered to POTA with that park.
                let park = document.log.qsos.last { $0.call == spot.call }?.theirPotaRefs?.first
                beginSpot(
                    station: spot.call,
                    frequencyKHz: spot.freqKHz,
                    location: spot.county,
                    target: .station,
                    park: park ?? ""
                )
            }
            bandMapModel = model
        }
        refreshBandMapTitle()
        restoreBandMapIfWanted()
        wireSpottedMults()
    }

    /// The sidebar's marks see the spots the band map does, on every band.
    private func wireSpottedMults() {
        spottedMults.inputs = {
            SpottedMultModel.Inputs(
                spots: spotStore.all,
                options: settings.spotFilterOptions(workedCalls: []),
                log: document.log, generation: document.generation,
                party: party, contest: flow.standaloneContest,
                multiplierKeys: liveScore.multiplierKeys
            )
        }
        spottedMults.position = {
            // The frequency just commanded, before the poll has caught up:
            // a second click must know it is still on the first one's station.
            let hz = radio.reckonedFrequencyHz(now: Date()) ?? radio.radioState?.frequencyHz
            return SpottedMultModel.Position(
                band: currentBand, mode: currentModeClass,
                kHz: hz.map { Double($0) / 1000 } ?? spotCursorKHz
            )
        }
        spottedMults.onTune = { tune(to: $0) }
        spottedMults.start()
    }

    /// Serve the active contest's cached call history at once, then let the
    /// client consult the listing in the background. Runs at appear, at
    /// contest change, and when the toggle flips — and clears the index
    /// first, so a disabled toggle or a contest with no file stops the
    /// offers immediately.
    private func activateCallHistory() {
        flow.callHistoryIndex = nil
        bandMapModel?.callHistory = nil
        spottedMults.callHistory = nil
        guard settings.callHistoryEnabled, let feed = flow.callHistoryFeed else { return }
        callHistoryClient.publishCached(id: feed.id, source: feed.source)
        Task { await callHistoryClient.refreshIfStale(id: feed.id, source: feed.source) }
    }

    /// Serve the cached MASTER.SCP at once, then let the client consult
    /// the server in the background — at appear, at contest load, and when
    /// the toggle flips. Clearing first is what stops the strip
    /// immediately when the option goes off. The client's daily throttle
    /// is what makes the triggers free (see `checkDXCCLabels`).
    private func activateSuperCheck() {
        flow.updateSCPDatabase(nil)
        guard settings.superCheckEnabled else { return }
        scpClient.publishCached()
        Task { await scpClient.refreshIfStale() }
    }

    /// Ask AD1C whether the DX multiplier labels have moved. Runs at launch
    /// and at every contest load; the client's own daily throttle is what
    /// makes calling it that often free, so opening six logs in an afternoon
    /// still makes at most one request.
    ///
    /// Detached and silent: this is a HEAD request comparing one date, it
    /// cannot change a score, and nothing about it may reach the entry path.
    /// A newer file takes effect at the next launch rather than mid-contest.
    private func checkDXCCLabels() {
        Task { await dxccLabelClient.refreshIfStale() }
    }

    /// Ask SWPC what the sun is doing. Hourly at most, cached to disk, and
    /// quiet in every failure mode: with no reading the advisor's propagation
    /// weights are identity and it runs on geometry alone, exactly as it would
    /// with no network at all.
    private func checkSpaceWeather() {
        guard settings.advisorEnabled else { return }
        Task { await spaceWeatherClient.refreshIfStale() }
    }

    /// Previous contests — the `.qplog` files in the logs folder — read once
    /// and indexed by call: what a prefill falls back on when this log has
    /// never worked the station. Off the main actor because that is every
    /// QSO of every contest ever logged, and a failure is silent: this is a
    /// convenience, not a correctness path. No logs folder chosen, no memory.
    private func loadArchiveIndex() {
        Task {
            let index = await Task.detached(priority: .userInitiated) {
                () -> StationMemory.Index in
                guard let folder = CloudMirror.activeFolder(),
                      let archive = try? LogFolder(url: folder).history().archive else {
                    return .empty
                }
                var counties: [String: Set<String>] = [:]
                for id in Set(archive.records.map(\.partyID)) {
                    counties[id] = Set(
                        PartyCatalog.party(id: id)?.counties.map(\.abbr) ?? []
                    )
                }
                return StationMemory.Index.build(archive, countiesByParty: counties)
            }.value
            flow.archiveIndex = index
            bandMapModel?.archiveIndex = index
            spottedMults.archiveIndex = index
        }
    }

    // MARK: Band map panel

    /// ⌘B: show the map, or hide it — and remember which.
    private func toggleBandMap() {
        if let panel = bandMapPanel, panel.isVisible {
            bandMapBolt?.hide()
            settings.bandMapShown = false
        } else {
            showBandMap()
        }
    }

    /// The map on screen — where it was last, or beside this window the
    /// first time — bolted to it if the setting says so.
    private func showBandMap() {
        settings.bandMapShown = true
        if let bolt = bandMapBolt {
            bolt.show()
            return
        }
        guard let model = bandMapModel, let host = hostWindow else { return }
        refreshBandMapTitle()
        let panel = BandMapPanel.make(model: model, near: host, frame: settings.bandMapFrame)
        let bolt = BandMapBolt.Attachment(panel: panel, host: host)
        bolt.onFrameChanged = { settings.bandMapFrame = $0 }
        bolt.onClosedByOperator = { settings.bandMapShown = false }
        // Every tab's map at the one remembered place: taken on every show,
        // so a map moved in one tab is where the next tab's map appears.
        bolt.sharedFrame = { settings.bandMapFrame }
        bandMapPanel = panel
        bandMapBolt = bolt
        bolt.apply(bolted: settings.bandMapBolted, side: settings.bandMapBoltSide)
        bolt.show()
    }

    /// ⌘B in any tab is ⌘B in every tab: the setting changed — here or in
    /// another window — and this window's map follows it. A background
    /// tab's map stays off screen until the tab is in front (`sync`).
    private func followBandMapShown() {
        if settings.bandMapShown {
            if bandMapBolt == nil { showBandMap() } else { bandMapBolt?.show() }
        } else {
            bandMapBolt?.hide()
        }
    }

    /// The map says whose it is — title bar and header — from the log's
    /// party or park (`LogDocument.contestShortLabel`), kept current as
    /// setup names either.
    private func refreshBandMapTitle() {
        let label = LogDocument.contestShortLabel(
            partyID: document.log.partyID,
            activatedParks: document.log.myPotaRefs,
            potaProgram: flow.standaloneContest?.potaProgram == true,
            eventName: document.log.eventName
        )
        bandMapModel?.contestLabel = label
        bandMapPanel?.title = BandMapPanel.title(contest: label)
    }

    /// The map was up when the operator last had a say: open it, once both
    /// the model (`onAppear`) and the window (the accessor) exist. Called
    /// from both, in whichever order they come; idempotent.
    private func restoreBandMapIfWanted() {
        guard settings.bandMapShown, bandMapPanel == nil,
              bandMapModel != nil, hostWindow != nil else { return }
        showBandMap()
    }

    /// The hosting window, once known: it tabs with the other logs, comes
    /// back where it was, and brings its band map if that was up.
    private func adoptHostWindow(_ window: NSWindow) {
        hostWindow = window
        LogWindowTabs.configure(window)
        LogWindowTabs.join(window)
        let memory = WindowFrameMemory(window: window, saved: settings.logWindowFrame) {
            settings.logWindowFrame = $0
        }
        windowMemory = memory
        Self.windowLog.notice(
            "log window placed at \(NSStringFromRect(memory.placedAt), privacy: .public); saved \(settings.logWindowFrame.map(NSStringFromRect) ?? "none", privacy: .public); corrected \(memory.corrected, privacy: .public) to \(NSStringFromRect(window.frame), privacy: .public); tabs \(window.tabbedWindows?.count ?? 1, privacy: .public)"
        )
        restoreBandMapIfWanted()
        // No decode list here: the link starts, and WSJT-X is launched, only
        // when the operator asks — ⇧⌘F or Connect (ruling R12).
    }

    /// The bolt settings, applied to the open map — on every change of
    /// either, and from ⇧⌘B.
    private func applyBandMapBolt() {
        bandMapBolt?.apply(bolted: settings.bandMapBolted, side: settings.bandMapBoltSide)
    }

    /// ⇧⌘B: bolt the map to the side of this window — opening it if it is
    /// closed or hidden, since a bolt with nothing on it is not a result —
    /// or set it free.
    private func toggleBandMapBolt() {
        settings.bandMapBolted.toggle()
        applyBandMapBolt()
        if settings.bandMapBolted, !(bandMapPanel?.isVisible ?? false) {
            showBandMap()
        }
    }

    // MARK: Decode list panel — FT8 and FT4 through WSJT-X

    /// This window, to the one decode list: what it may be asked to do. The
    /// rules — hiding never stops logging, the panel follows its window, the
    /// owner going away stops the link — are `DecodeListOwnership`'s.
    private func registerWithDecodeList() {
        DecodeListOwnership.shared.windowOpened(decodeListWindowID, hooks: .init(
            preparePanel: {
                if decodeListPanel == nil, let host = hostWindow { _ = makeDecodeListPanel(near: host) }
            },
            panelOnScreen: { onScreen in
                guard let panel = decodeListPanel else { return }
                if onScreen {
                    if !panel.isVisible { panel.orderFront(nil) }
                } else if panel.isVisible {
                    panel.orderOut(nil)
                }
            },
            showList: { showDecodeList() },
            isFrontmost: { hostWindow?.isKeyWindow == true || hostWindow?.isMainWindow == true },
            title: { hostWindow?.title ?? "" }
        ))
    }

    /// ⇧⌘F: in the window that holds the list, show or hide it — hiding only
    /// takes the panel away; WSJT-X's contacts keep coming into this log. In
    /// any other window, take the list here.
    private func toggleDecodeList() {
        DecodeListOwnership.shared.toggleList(decodeListWindowID)
    }

    /// The list on screen beside this window, owning the link's log — taken
    /// from another window that had it.
    private func showDecodeList() {
        guard hostWindow != nil else { return }
        DecodeListOwnership.shared.take(decodeListWindowID, config: settings.digitalLink,
                                        sink: decodeListSink())
    }

    private func makeDecodeListPanel(near host: NSWindow) -> NSPanel {
        let panel = DecodeListPanel.make(link: DigitalLink.shared, near: host, frame: settings.decodeListFrame)
        let windowID = decodeListWindowID
        decodeListTracker = DecodeListPanelTracker(
            panel: panel,
            host: host,
            onFrameChanged: { settings.decodeListFrame = $0 },
            // The close button: the operator saying "no list" — the panel
            // goes, the logging stays.
            onClosedByOperator: {
                DecodeListOwnership.shared.hideList(windowID)
            },
            onHostShowingChanged: { showing in
                DecodeListOwnership.shared.windowVisibilityChanged(windowID, showing: showing)
            }
        )
        decodeListPanel = panel
        DecodeListOwnership.shared.windowVisibilityChanged(windowID, showing: DecodeListPanel.isShowing(host))
        return panel
    }

    /// Where WSJT-X's contacts go and what colours the list: this window's
    /// log, its contest's rules — the party lowered once per party, as every
    /// export and score reads them — its live multipliers, the entry row's
    /// own dupe test, this window's undo manager, so ⌘Z takes a contact
    /// back, and the keep that saves a contact the way a linked copy is saved.
    private func decodeListSink() -> DigitalLink.Sink {
        let flow = flow
        let liveScore = liveScore
        let undo = undoManager
        let board = potaBoardClient
        let contest = DecodeListOwnership.contestSource(party: { flow.party },
                                                        standalone: { flow.standaloneContest })
        return DigitalLink.Sink(
            document: document,
            contest: contest,
            contestName: { flow.party?.name ?? flow.standaloneContest?.name ?? "" },
            multiplierKeys: { liveScore.multiplierKeys },
            worked: DecodeListPanel.dupeTest(document: document, contest: contest),
            undoManager: { [weak undo] in undo },
            keep: { keepDigitalContact() },
            recentPark: { board.recentPark(of: $0, from: $1, to: $2) }
        )
    }

    /// The Mode picker moved. A digital pick is also the station's digital mode
    /// in force, so connecting a radio afterwards does not forget it.
    private func manualModeChanged() {
        if ModeClass.classify(rawMode: manualRawMode) == .digital { radio.digitalRawMode = manualRawMode }
        modeChanged()
    }

    /// Mode changes (radio or manual): swap pre-filled RST defaults
    /// (599 ↔ 59) and re-check validation/dupes for the new mode.
    private func modeChanged() {
        // The radio or the picker has answered it: a refusal is about the
        // moment it was typed, not a standing verdict.
        refusedMode = nil
        // A repeat started on CW must not keep running after a switch to phone,
        // where F1 means a different recording or text. The mode stays armed.
        interruptRepeat(.modeClassChanged)
        flow.modeChanged(operatingContext)
    }

    /// Return key. The flow decides what happens and what goes on the air; this
    /// only carries the decision out to the radio, the focus ring and the setup
    /// sheet. Nothing here may re-resolve a message — resolution order is
    /// exactly what the flow exists to pin down.
    private func returnPressed() {
        apply(flow.returnPressed(operatingContext, undoManager: undoManager))
    }

    private func apply(_ outcome: EntryFlow.Outcome) {
        switch outcome {
        case .qsy(let command):
            execute(command)
        case .send(let index, let transmission):
            sent(transmission, fromMessageAt: index)
        case .logged(let rows, let transmission):
            addWorkedStationsToBandMap(rows)
            focusedField = .call
            transmit(transmission)
        case .needsSetup:
            showSetup = true
        case .needsOperator:
            waitingField = focusedField
            waitingCall = entry.callNormalized
            showOperatorPopover = true
        case .nothing:
            break
        }
    }

    /// An F-key, its button, or ESM's Return, resolved. F1 in Run is the CQ:
    /// it remembers the run frequency, and while Repeat CQ is armed it starts
    /// the loop (again) rather than sending once — the keystroke that paused
    /// the loop to work a caller left the mode on, and this is what N1MM's
    /// "press F1, Repeat CQ will resume" means (`RepeatCQPolicy`).
    private func sent(_ transmission: EntryFlow.Transmission, fromMessageAt index: Int) {
        if operatingMode.wrappedValue == .run, index == 0 {
            captureCQFrequency()
        }
        switch RepeatCQPolicy.onSend(index: index, operatingMode: operatingMode.wrappedValue, armed: repeatCQ) {
        case .restartLoop:
            restartRepeat(sending: transmission)
        case .sendOnce:
            transmit(transmission)
        }
    }

    /// The one place a resolved transmission reaches the radio. Nothing here
    /// may re-resolve a message — resolution order is exactly what the flow
    /// exists to pin down.
    private func transmit(_ transmission: EntryFlow.Transmission) {
        switch transmission {
        case .cw(let text):
            radio.sendCW(text, settings: settings)
        case .voice(let memory, let caption):
            radio.playVoiceMessage(memory: memory, caption: caption)
        case .recording(_, let audio, let caption):
            radio.playRecording(audio, caption: caption, settings: settings)
        case .rtty(let text):
            radio.sendRTTY(text, settings: settings)
        case .silent:
            break
        }
    }

    private func handRecordingsToFlow() {
        flow.voiceRecordings = voiceStore.rendered
        flow.borrowedRecordings = voiceStore.borrowed
    }

    /// The editor's ⇢ Radio button: memory N to the radio, exactly as an
    /// F-key mapped to it would — the same rendered clip, the same path.
    private func playRecordingToRadio(memory: Int) {
        guard let audio = voiceStore.rendered[memory] else { return }
        radio.playRecording(audio, caption: document.messages.voiceMemoryCaption(memory), settings: settings)
    }

    /// A station nobody spotted leaves nothing on the band map: work him, and
    /// ten minutes later his frequency reads as empty. So the log feeds the
    /// map too — one spot per contact, only where nobody has spotted him
    /// already, and only when the radio gave us a frequency to put him on.
    /// It arrives worked, so it draws struck-through and ⌘↑/⌘↓ steps over it.
    ///
    /// Searching only. Running, the mode is passed in and `WorkedSpot` returns
    /// nothing — see there for why a run frequency is the one that needs no
    /// marking.
    private func addWorkedStationsToBandMap(_ rows: [QSO]) {
        for spot in WorkedSpot.spots(for: rows, myCall: document.log.station.callsign,
                                     mode: operatingMode.wrappedValue) {
            spotStore.addIfAbsent(spot)
        }
    }

    /// Only the call and exchange fields change what Return does; the signal
    /// reports and QSO numbers behave like the exchange without being it.
    private var esmCursor: ESM.Cursor {
        focusedField?.esmCursor(hasExchangeField: party?.exchangeIncludesLocation ?? true) ?? .other
    }

    /// The F-key slot Return will send next, or nil when ESM isn't driving it.

    /// F12 — wipe a half-typed contact and get back to the call field.
    private func clearEntry() {
        flow.clearEntry(operatingContext)
        focusedField = .call
    }

    private func sendMessageAt(_ index: Int) {
        let context = operatingContext
        let transmission = flow.transmission(at: index, context: context)
        guard transmission != .silent else {
            // A digital key that sends nothing says why in the rtty log.
            if context.modeClass == .digital {
                let reason = !context.radioConnected ? "no radio connected"
                    : flow.digitalKeysNotice(context: context) ?? "the slot has nothing RTTY can send"
                RTTYStore.log.notice("F\(index + 1, privacy: .public) refused: \(reason, privacy: .public)")
            }
            return
        }
        sent(transmission, fromMessageAt: index)
    }

    /// Open the Messages editor on one F-key — from ⌥F1–⌥F8, or from that
    /// button's own right-click menu. The tab follows the mode being operated,
    /// because that is the message the key would actually send: CW text on CW,
    /// the recording or memory it fires on phone, the RTTY text in RTTY.
    private func editMessageAt(_ index: Int) {
        // RTTY opens the RTTY tab; FT8, FT4 and PSK31 send nothing, so the CW
        // tab stays theirs, as before.
        messagesEditorClass = switch currentModeClass {
        case .phone: .phone
        case .digital where currentRawMode.uppercased() == "RTTY": .digital
        default: .cw
        }
        messagesEditorSlot = index
        showMessagesEditor = true
    }

    // MARK: Typed QSY commands + spot tuning

    private func execute(_ command: EntryCommand) {
        refusedMode = nil
        switch command {
        case .signOn:
            showOperatorPopover = true
        case .frequency(let kHz):
            qsyTo(kHz: kHz)
        case .band(let band):
            qsyTo(kHz: Double(band.defaultFreqKHz))
        case .mode(let mode):
            switch ModeCatalog.typedMode(mode, digitalInForce: digitalModeInForce, party: party) {
            case .refused(let logged):
                // Nothing changes: not the radio, not the picker, not the
                // station's digital mode — which every contest tab shares.
                refusedMode = logged
            case .accepted(let logged):
                if ModeClass.classify(rawMode: logged) == .digital { radio.digitalRawMode = logged }
                if radio.isConnected {
                    radio.setMode(rawMode: mode)
                } else {
                    manualRawMode = ModeCatalog.pickerToken(for: logged)
                }
                // `FT8` / `FT4` switches WSJT-X's mode too, while linked.
                DecodeListOwnership.shared.setMode(logged)
            }
        }
    }

    /// Tune the radio (or the manual band picker when disconnected) and move
    /// the spot cursor — shared by typed commands and band-map clicks.
    private func qsyTo(kHz: Double) {
        if radio.isConnected {
            radio.setFrequency(kHz: kHz)
        } else if let band = Band.from(freqKHz: Int(kHz.rounded())) {
            manualBand = band
        }
        spotCursorKHz = kHz
        applyBandPlanMode(kHz: kHz)
    }

    /// Put the radio in the mode the band plan expects at a frequency — CW,
    /// SSB or FM.
    ///
    /// Called only from the paths where *the app* moved the frequency — a spot
    /// click, a typed QSY, ⌘↑/⌘↓, ⌘J, a click on empty map. Frequency changes
    /// the operator makes on the VFO knob arrive through `radio.radioState` and
    /// deliberately never reach here: an automatic mode change mid-QSO, because
    /// you drifted across a sub-band edge, is the radio fighting you.
    ///
    /// `BandPlan` decides whether there is a change to make at all — it holds
    /// back where it has no opinion (60 m, and 1.25 m and 70 cm below their FM
    /// edge, except to take FM back to SSB there), when the mode is already
    /// right, and when a digital operator is moving inside the CW/data portion
    /// of a band. A mode the party does not score is never selected either: a
    /// CW-only sponsor's band plan has no phone segment as far as this contest
    /// is concerned. Nor is a raw mode its sponsor bars by name.
    private func applyBandPlanMode(kHz: Double) {
        guard let rawMode = BandPlan.rawModeToCommand(
            toKHz: kHz, currentRawMode: currentRawMode,
            followBandPlan: settings.followBandPlan, allowedClasses: offeredModeClasses,
            excludedRawModes: ContestOffer.excludedRawModes(party: party, standalone: flow.standaloneContest))
        else { return }
        if radio.isConnected {
            radio.setMode(rawMode: rawMode)
        } else {
            manualRawMode = ModeCatalog.pickerToken(for: rawMode)
        }
    }

    private func tune(to spot: Spot) {
        radio.setFrequency(kHz: spot.freqKHz)
        if !radio.isConnected, let band = spot.band {
            manualBand = band
        }
        spotCursorKHz = spot.freqKHz
        applyBandPlanMode(kHz: spot.freqKHz)
        // Not a plain assignment: arriving at a station takes whatever was
        // copied for the last one off the row and keeps it under his call.
        //
        // Only a hub spot names a county, and only as a third party's claim,
        // so it goes in as the weakest candidate — behind anything copied for
        // this station and anything worked before.
        flow.stationChanged(
            to: spot.call,
            operatingContext,
            spotCounty: settings.prefillExchangeFromSpots ? spot.county : nil,
            atKHz: spot.freqKHz
        )
        // A POTA spot names the activator's park; it lands in an empty
        // their-park field the way a previously-given park does — typed
        // text is never overwritten (spec 2026-08-25 decision 3).
        if let park = spot.park, entry.theirParkTyped.isEmpty {
            entry.theirParkTyped = park
        }
        focusedField = .call
    }

    // MARK: Spotting — one sheet, every network

    /// What the availability rules need to know right now. `draftPark` is the
    /// one half that changes while the sheet is open, so the sheet supplies
    /// it live; everything else is read from the clients and the log.
    private func spotContext(
        target: SpotNetworkAvailability.Target, draftPark: String
    ) -> SpotNetworkAvailability.Context {
        SpotNetworkAvailability.Context(
            clusterConnected: spotClient.status == .connected,
            clusterHost: settings.clusterHost,
            clusterBlockedReason: spottingAllowed ? nil : SpottingPolicy.blockedReason,
            hubHost: party?.hubSpots.flatMap { URL(string: $0.postURL)?.host },
            target: target,
            myParks: document.log.myPotaRefs,
            draftPark: draftPark,
            isParty: party != nil
        )
    }

    /// What a spot from this log can carry: a QSO party's own scope — its
    /// Cabrillo name on the cluster, its hub, its counties — or, for a log
    /// with no party, a cluster tag and nothing else: the contest's
    /// identifier (POTA), or a special event log's own event name — and no
    /// tag at all while it has none (`EventStation.clusterTag`). `nil` only
    /// when the log's contest is not installed.
    private var spotScope: SpotScope? {
        if let party { return SpotScope(party: party) }
        return flow.standaloneContest.map {
            SpotScope(clusterTag: EventStation.clusterTag(log: document.log, contest: $0))
        }
    }

    /// Whether spotting is possible at all: a contest to spot from, a
    /// callsign to post under, and — for whichever target ⇧⌘S means right
    /// now — somewhere to send. For another station the sheet opens even with
    /// nothing on offer yet, because typing their park is the way onto POTA.
    private func canSpot(target: SpotNetworkAvailability.Target) -> Bool {
        spotScope != nil && !document.log.station.callsign.isEmpty
            && SpotNetworkAvailability.canOpenSheet(in: spotContext(target: target, draftPark: ""))
    }

    /// The gate for the band map's and the log's right-click — always another
    /// station.
    private var canSpotStation: Bool { canSpot(target: .station) }

    /// The transports the dispatcher fans a spot out through: the open node
    /// session, the hub client, the POTA client — and their reports back.
    /// Wired once the clients exist, in `onAppear`.
    private func wireSpotDispatcher() {
        spotDispatcher.transports = SpotDispatcher.Transports(
            sendClusterCommand: { command in
                guard spotClient.status == .connected else { return false }
                spotClient.send(command)
                return true
            },
            postToHub: { fields, party in
                guard let source = party.hubSpots else { return }
                Task { await hubSpotClient.post(fields, source: source, party: party) }
            },
            postToPota: { fields in
                Task { await potaSpotClient.post(fields) }
            }
        )
        hubSpotClient.onSendStateChange = { spotDispatcher.update(.hub, state: $0) }
        potaSpotClient.onSendStateChange = { spotDispatcher.update(.pota, state: $0) }
    }

    /// The receipt's Retry: the same draft again, only the failed network(s)
    /// ticked — and the sheet again, because every send is confirmed.
    private func retryFailedSpotNetworks() {
        guard let receipt = spotDispatcher.receipt, spotScope != nil else { return }
        spotDraft.networks = Set(receipt.failedNetworks)
        showSpotSheet = true
    }

    /// What ⇧⌘S means right now — running advertises you, searching puts the
    /// station you found on the board.
    private var spotCommand: SpotCommand {
        SpotCommand.target(mode: document.log.operatingMode, entryCall: entry.callNormalized)
    }

    /// Where the radio is, to 10 Hz — finer than that is noise on a spot, and
    /// the hub's frequency field only accepts ten characters. `nil` with no
    /// radio: the sheet would rather show an empty field than a guess.
    private var vfoKHzForSpotting: Double? {
        radio.radioState.map { (Double($0.frequencyHz) / 10).rounded() / 100 }
    }

    /// ⇧⌘S — the only spot shortcut, and the operating mode decides who it
    /// means. Searching takes the county out of the exchange as copied so far,
    /// and only if it really is one of this party's counties — and the park
    /// out of the P2P field, for a station that gave one.
    private func beginSpotForMode() {
        switch spotCommand {
        case .myself:
            beginSelfSpot()
        case .station(let call):
            beginSpot(
                station: call,
                frequencyKHz: vfoKHzForSpotting,
                location: entry.exchange,
                target: .station,
                park: entry.theirParkTyped
            )
        case .blankStation:
            // Heard a call and reached for the command before typing it. The
            // sheet opens on the empty station field, the way it already opens
            // on an empty frequency, and validation holds the send.
            beginSpot(station: "", frequencyKHz: vfoKHzForSpotting, location: nil,
                      target: .station, park: "")
        }
    }

    /// Open the spot sheet — for you, or for a station from the band map, the
    /// log, or the entry field. It still only opens the sheet: every send is
    /// confirmed, because every network takes what it is given, publicly and
    /// at once.
    ///
    /// The county prefill is `HubSpotPrefill`'s, so its rules hold once for
    /// every network: an out-of-state location is not offered as a county, a
    /// county line is offered whole, and no radio means a blank frequency the
    /// sheet holds rather than a band default posted publicly as fact. The
    /// networks open ticked are the ones on offer that were ticked last time.
    private func beginSpot(
        station: String, frequencyKHz: Double?, location: String?,
        target: SpotNetworkAvailability.Target, park: String
    ) {
        guard canSpot(target: target) else { return }
        // A party's prefill knows its counties; a log with no party has no
        // county to offer, and the same rules for the rest — caps, and a
        // blank frequency rather than a guessed one. The poster is whoever
        // is signed in to the cluster: the operator, in an event log.
        let poster = loginCall
        let hub = party.map {
            HubSpotPrefill.fields(station: station, frequencyKHz: frequencyKHz,
                                  location: location, poster: poster, party: $0)
        } ?? HubSelfSpot.Fields(
            station: station.trimmingCharacters(in: .whitespaces).uppercased(),
            frequencyKHz: frequencyKHz ?? 0,
            county: nil,
            comment: "",
            poster: poster.trimmingCharacters(in: .whitespaces).uppercased()
        )
        let context = spotContext(target: target, draftPark: park)
        spotTarget = target
        spotDraft = SpotDraft(
            station: hub.station,
            frequencyKHz: hub.frequencyKHz,
            county: hub.county,
            comment: "",
            poster: hub.poster,
            park: park,
            mode: AdifExporter.adifMode(currentRawMode),
            networks: SpotNetwork.initialSelection(
                available: SpotNetworkAvailability.available(in: context),
                preferred: settings.spotNetworks
            )
        )
        showSpotSheet = true
    }

    /// Open the sheet for yourself, pre-filled from live state.
    ///
    /// Everything here is already known — the call from the station profile,
    /// the frequency from the radio, the counties from the log, the park from
    /// Contest Setup — and retyping it mid-run is exactly why operators stop
    /// self-spotting.
    private func beginSelfSpot() {
        beginSpot(
            station: document.log.station.callsign,
            frequencyKHz: vfoKHzForSpotting,
            location: HubSpotPrefill.ownCounty(document.log.myLocation),
            target: .myself,
            park: document.log.myPotaRefs.first ?? ""
        )
    }

    /// Prompt a rover to re-spot when it changes county. A mobile has to
    /// re-spot on every county change, and the app knows the exact moment it
    /// happens — but it still only opens the sheet, never posts by itself.
    private func offerReSpotOnCountyChange() {
        // Only an in-state operator has a county to re-spot from — an
        // out-of-state entrant's "location" is a state, which is not a token
        // the hub's form would accept.
        //
        // Never while Contest Setup is open. That sheet is where the county
        // gets edited, so this fires mid-edit, and a second sheet over the
        // first is either dropped or lands on a half-finished change. The
        // county is deliberately *not* recorded in that case, so the change is
        // still pending when Setup closes and the offer follows then.
        //
        // Compared whole, not by first county: a line moving MDSN/LIME to
        // MDSN/LAWR changes in the second position only, and that is just as
        // much a county change to re-spot for.
        guard !showSetup else { return }
        guard canSpot(target: .myself), settings.hubSpotsEnabled,
              let county = HubSpotPrefill.ownCounty(document.log.myLocation),
              let previous = lastSelfSpotCounty, previous != county
        else {
            lastSelfSpotCounty = HubSpotPrefill.ownCounty(document.log.myLocation)
            return
        }
        lastSelfSpotCounty = county
        beginSelfSpot()
    }

    /// Start, restart or stop hub polling to match the setting and the party.
    /// Two of the nineteen bundled parties have no hub page at all, so this
    /// quietly does nothing for them rather than polling a dead URL.
    // MARK: RUMlogNG

    /// The toolbar button's colour: orange while the last send failed, green
    /// while sending is on, plain otherwise — and plain while this log is
    /// held, because green would claim contacts are leaving that are not.
    private var broadcastTint: Color {
        if broadcaster.status.isFailure { return .orange }
        return broadcastIsLive ? .green : .primary
    }

    /// Sending is on *and* this log is one that sends.
    private var broadcastIsLive: Bool {
        settings.qsoBroadcastEnabled && !broadcaster.isHeld
    }

    /// Whether this log's contacts go to the operator's logbook at all: a
    /// special event log's stay out unless its Setup switch is on
    /// (`EventStation.broadcasts`). Every other log is never held.
    private func syncBroadcastHold() {
        broadcaster.setHeld(!EventStation.broadcasts(
            log: document.log,
            contest: ContestCatalog.contest(id: document.log.partyID)))
    }

    /// ⇧⌘L and the pane's button: every row again, oldest first.
    private func sendWholeLogToRUMlog() {
        broadcaster.sendWholeLog(
            log: document.log,
            contest: ContestCatalog.contest(id: document.log.partyID),
            scoring: { Self.rowScoring($0, liveScore: liveScore) }
        )
    }

    /// The engine's credit for a row, from the fold the window already
    /// keeps: `points` and `ismultiplier1` in the packet. Nothing when the
    /// log's rules are not installed.
    private static func rowScoring(_ row: QSO, liveScore: LiveScore?) -> N1MMContactBroadcast.RowScoring {
        guard let liveScore, liveScore.scoresWithRules else { return .none }
        let breakdown = liveScore.breakdown
        return .init(points: breakdown.pointsByRowID[row.id] ?? 0,
                     isNewMultiplier: breakdown.newMultRowIDs.contains(row.id))
    }

    // MARK: Who is operating

    /// Whether this log has operators to tell apart. A single-operator log
    /// with nobody signed on looks exactly as it always has.
    private var showsOperators: Bool {
        document.operatorOnDuty != nil || teamLink.isSharing(document) || isEventLog
            || document.log.station.categoryOperator == .multiOp
            || document.log.qsos.contains { $0.operatorCall != nil }
    }

    private var unsignedOperator: String { OperatorSignOn.unsigned(document.log, isEvent: isEventLog) }

    /// ⌃O works in every log; the badge is drawn only where it says something.
    @ViewBuilder
    private var operatorBadge: some View {
        Group {
            if showsOperators {
                // An event log always names its operator, in Contest Setup.
                OperatorBadge(call: document.operatorOnDuty
                                  ?? (isEventLog && !teamLink.isSharing(document) ? unsignedOperator : nil),
                              isRequired: teamLink.isSharing(document),
                              action: { showOperatorPopover = true })
            } else {
                Color.clear.frame(width: 0, height: 0)
            }
        }
        .background {
            Button("Operator") { showOperatorPopover = true }
                .keyboardShortcut("o", modifiers: .control)
                .opacity(0)
                .accessibilityHidden(true)
        }
        .popover(isPresented: $showOperatorPopover, arrowEdge: .bottom) {
            OperatorPane(
                stationCall: document.log.station.callsign,
                current: document.operatorOnDuty,
                fallback: unsignedOperator,
                tallies: OperatorSignOn.tallies(document.log.qsos),
                roster: OperatorSignOn.listed(document.log.station.operators)
                    + teamLink.stations.compactMap(\.status?.operatorCall).filter { !$0.isEmpty },
                signOn: signOn,
                isRequired: teamLink.isSharing(document),
                waiting: waitingCall,
                openTeam: teamLink.isSharing(document) ? nil : {
                    showOperatorPopover = false
                    // One popover at a time: after this one is gone.
                    DispatchQueue.main.async { showTeamPopover = true }
                })
        }
        .onChange(of: showOperatorPopover) { if !showOperatorPopover { waitingCall = nil } }
    }

    private func signOn(_ call: String?) {
        document.signOn(call)
        teamLink.operatorChanged(in: document)
        // Back to where Return was pressed: from the call field it would call
        // the station again instead of logging it.
        let waiting = call == nil ? nil : waitingCall
        focusedField = waiting == nil ? .call : waitingField ?? .call
        showOperatorPopover = false
        copyNotice = if let call {
            waiting.map { "\(call) is operating — press Return again to log \($0)" }
                ?? "\(call) is operating — contacts logged here from now on are theirs"
        } else if teamLink.isSharing(document) {
            "Signed off — the next operator signs on before logging (⌃O)"
        } else {
            "Signed off — contacts are credited to \(unsignedOperator)"
        }
    }

    // MARK: Team

    /// Green while every station heard is in step, orange when one needs
    /// looking at, plain while this log is not shared.
    private var teamTint: Color {
        guard teamLink.isSharing(document) else { return .primary }
        let needsLook = teamLink.trouble != nil || !teamLink.otherCodes.isEmpty
            || teamLink.n1mm.trouble != nil || teamLink.n1mm.isContestUnknown
            || (teamLink.stations.isEmpty && !teamLink.unanswered.isEmpty)
            || teamLink.stations.contains(where: \.needsLook)
        return needsLook ? .orange : .green
    }

    private func setTeamSharing(_ isOn: Bool) -> String? {
        guard isOn else {
            teamLink.unshare(document)
            return nil
        }
        let refusal = teamLink.share(document, host: teamHost, takingOver: true)
        if refusal == nil { renameForContest() }
        return refusal
    }

    /// A log shared when it was last open rejoins by itself while its contest
    /// is still going; an older one waits to be asked (`TeamResume`).
    private func rejoinTeam() {
        guard document.teamLedger?.isShared == true, !teamLink.isTaken(from: document),
              TeamResume.isAutomatic(lastContact: document.log.qsos.map(\.timestampUTC).max(), now: Date())
        else { return }
        if let refusal = teamLink.share(document, host: teamHost) {
            copyNotice = "Not on the multi-op network — \(refusal)"
        } else {
            renameForContest()
        }
    }

    private func teamIdentityChanged() {
        if teamLink.isSharing(document) { teamLink.identityChanged() }
    }

    private var teamHost: TeamLink.Host {
        TeamLink.Host(
            keep: { keepBackgroundChange(kind: "team change", contact: "A contact from the team") },
            changed: { revalidate() },
            activity: {
                TeamLink.Activity(
                    band: currentBand.rawValue, mode: currentRawMode,
                    frequencyKHz: radio.radioState?.frequencyKHz,
                    isRunning: document.log.operatingMode == .run)
            },
            scoring: { [weak liveScore] in Self.rowScoring($0, liveScore: liveScore) },
            syncedPath: { nsDocument?.fileURL.flatMap(CloudMirror.syncedPath) },
            takeOwnFile: { takeOwnFile(from: $0) })
    }

    private var nsDocument: NSDocument? { hostWindow?.windowController?.document as? NSDocument }

    /// Take a teammate's Contest Setup, and name the file for what it now
    /// holds: a KSQP log in a file called WFD is found by nobody. A name the
    /// operator chose stays.
    private func adoptTeamSetup(_ setup: TeamSetup) {
        let old = defaultFileName
        document.adopt(setup, undoManager: undoManager)
        renameForContest(from: old)
    }

    /// Give the file the name of the contest it holds, where the name it has
    /// is the app's own. Each outcome is logged: why a file kept its name is
    /// otherwise anybody's guess.
    private func renameForContest(from old: String? = nil) {
        guard let nsDocument, let url = nsDocument.fileURL else {
            Self.linkerLog.notice("rename: no file yet")
            return
        }
        let ids = Set(ContestCatalog.all().map { $0.id.lowercased() })
        guard !document.isChangingFile,
              let name = LogDocument.fileName(
                url.deletingPathExtension().lastPathComponent, from: old ?? defaultFileName, to: defaultFileName,
                contestIDs: ids) else {
            Self.linkerLog.notice("rename: the name stays; already moving \(document.isChangingFile, privacy: .public)")
            return
        }
        // A teammate on the same iCloud Drive has that name already.
        let folder = url.deletingLastPathComponent()
        var new = folder.appendingPathComponent(name).appendingPathExtension("qplog")
        for suffix in [" (\(settings.teamIdentity.stationName))"] + (2...99).map({ " \($0)" })
        where FileManager.default.fileExists(atPath: new.path(percentEncoded: false)) {
            new = folder.appendingPathComponent(name + suffix.replacingOccurrences(of: "/", with: "-"))
                .appendingPathExtension("qplog")
        }
        moveFile(to: new, failure: "The file could not be renamed to “\(name)”. File ▸ Rename does it")
    }

    /// Into the logs folder, from wherever it was saved.
    private func moveLogToFolder() {
        guard let url = nsDocument?.fileURL, !document.isChangingFile else { return }
        guard let new = CloudMirror.uniqueSaveURL(baseName: url.deletingPathExtension().lastPathComponent) else {
            copyNotice = "The logs folder cannot be reached (⇧⌘O)"
            return
        }
        moveFile(to: new, failure: "The log could not be moved. File ▸ Move To does it")
    }

    private func moveFile(to new: URL, failure: String) {
        guard let nsDocument else { return }
        beginChangingFile()
        Self.linkerLog.notice("moving the file")
        nsDocument.move(to: new) { error in
            Task { @MainActor in
                document.fileChange = nil
                if let error {
                    Self.linkerLog.error("moving the file failed — \(error.localizedDescription, privacy: .public)")
                    copyNotice = failure
                } else {
                    document.knownFileURL = new
                    Self.linkerLog.notice("moved the file; the window has it: \(nsDocument.fileURL == new, privacy: .public)")
                    copyNotice = "This log is now \(new.lastPathComponent), in \(new.deletingLastPathComponent().lastPathComponent)"
                }
                teamLink.identityChanged()
                // Whatever changed while the file did.
                keepBackgroundChange(kind: "moved log", contact: "The latest change")
            }
        }
    }

    /// Saves wait while the file is changing: one to the old place would bring
    /// the old name back (seen in a test app, 2026-12-25). But not for ever.
    /// A change that never reports back must not leave the log unsaved.
    private func beginChangingFile() {
        let change = UUID()
        document.fileChange = change
        Task { @MainActor in
            try? await Task.sleep(for: .seconds(10))
            guard document.fileChange == change else { return }
            document.fileChange = nil
            Self.linkerLog.error("changing the file took over 10 seconds; saving again")
            keepBackgroundChange(kind: "log whose file was changing", contact: "The latest change")
        }
    }

    private var defaultFileName: String {
        LogDocument.defaultDisplayName(
            partyID: document.log.partyID,
            callsign: document.log.station.callsign,
            activatedParks: document.log.myPotaRefs,
            potaProgram: ContestCatalog.contest(id: document.log.partyID)?.potaProgram == true,
            eventName: document.log.eventName
        ).replacingOccurrences(of: "/", with: "-")
    }

    /// A teammate has this log's file open too — one iCloud Drive, two Macs.
    /// Go on in a file of this Mac's own, beside it, and leave theirs alone.
    private func takeOwnFile(from peer: String) {
        guard let nsDocument, let old = nsDocument.fileURL, !document.isChangingFile else { return }
        let name = old.deletingPathExtension().lastPathComponent
        guard let url = CloudMirror.uniqueSaveURL(baseName: "\(name) (\(settings.teamIdentity.stationName))") else {
            copyNotice = "\(peer) has this same file open. Use File ▸ Save As on this Mac, so each has its own"
            return
        }
        beginChangingFile()
        nsDocument.save(to: url, ofType: nsDocument.fileType ?? "QSO Party Log", for: .saveAsOperation) { error in
            Task { @MainActor in
                document.fileChange = nil
                if let error {
                    Self.linkerLog.error("own file: save failed — \(error.localizedDescription, privacy: .public)")
                    copyNotice = "\(peer) has this same file open. Use File ▸ Save As on this Mac, so each has its own"
                    return
                }
                Self.linkerLog.notice("own file: saved")
                document.knownFileURL = url
                copyNotice = "\(peer) has the same file open, so this Mac now keeps its own: \(url.lastPathComponent)"
                teamLink.identityChanged()
                // Whatever changed while the file did.
                keepBackgroundChange(kind: "team change", contact: "A contact from the team")
            }
        }
    }

    private func syncHubSpotClient() {
        guard SpottingPolicy.hubShouldPoll(
            enabled: settings.hubSpotsEnabled,
            hasSource: party?.hubSpots != nil,
            claim: document.log.station.categoryAssisted
        ), let party, let source = party.hubSpots else {
            hubSpotClient.stop()
            return
        }
        hubSpotClient.start(source: source, party: party)
    }

    private func syncPotaBoardClient() {
        if SpottingPolicy.potaShouldPoll(
            isPotaProgramLog: flow.standaloneContest?.potaProgram == true,
            partyOptIn: settings.potaSpotsInParties,
            claim: document.log.station.categoryAssisted,
            eventStation: isEventLog
        ) {
            potaBoardClient.start()
        } else {
            potaBoardClient.stop()
        }
    }

    /// ⌘↑ / ⌘↓. Worked stations stay on the band map, greyed, but
    /// there is nothing left to work on them so the keys step over them.
    ///
    /// A spot reporting a county is judged on call+county, so a rover that has
    /// moved comes back into the rotation.
    private func jumpToSpot(_ direction: SpotStore.Direction) {
        let bandSpots = visibleSpotsOnBand
        let reference = radio.radioState.map { Double($0.frequencyHz) / 1000 }
            ?? spotCursorKHz
            ?? Double(currentBand.defaultFreqKHz)
        guard let spot = SpotStore.next(
            in: bandSpots,
            afterKHz: reference,
            direction: direction,
            workedCalls: workedCallsOnCurrentBandMode,
            workedCallCounties: workedCallCountiesOnCurrentBandMode
        ) else {
            return
        }
        tune(to: spot)
    }

    // MARK: CQ frequency memory

    private func captureCQFrequency() {
        if cqMemory.capture(from: radio) {
            // Captured at the VFO, so by definition on it — even when the
            // frequency is the same one as before and no `onChange` fires.
            cqZone = .onFrequency
        }
    }

    private func jumpToCQFrequency() {
        // The shown number for the kept dial, through the one QSY path,
        // which turns it back into that dial.
        guard let kHz = cqMemory.recallKHz(on: radio) else { return }
        radio.setFrequency(kHz: kHz)
        spotCursorKHz = kHz
        applyBandPlanMode(kHz: kHz)
        operatingMode.wrappedValue = .run
    }

    // MARK: Following the knob — Run ⇄ S&P, and the call frame

    /// Every frequency the radio reports. The zone check runs first so a turn
    /// that leaves Run can seed the call frame in the same pass.
    private func vfoMoved() {
        guard let hz = radio.radioState?.frequencyHz else {
            cqZone = nil
            flow.updateCallFrame(nil)
            return
        }
        followCQFrequency()
        followSpots(vfoHz: hz)
    }

    /// N1MM: on the CQ frequency you are in Run and QSYing switches to S&P;
    /// tuning back within tolerance switches to Run. `TuningPolicy` decides,
    /// edge-triggered, so ⌘R is never fought.
    /// Both measured on the dial (ruling R17), so the RTTY pane coming or
    /// going — the shown number changing meaning — never changes the zone.
    private func followCQFrequency() {
        guard let zone = cqMemory.zone(
            on: radio,
            toleranceHz: settings.tuningToleranceHz.hz(for: currentModeClass),
            leaveHz: settings.leaveRunDistanceHz.hz(for: currentModeClass)
        ) else {
            cqZone = nil
            return
        }
        if let mode = TuningPolicy.modeChange(
            from: cqZone, to: zone, mode: operatingMode.wrappedValue,
            leaveEnabled: settings.autoLeaveRun, returnEnabled: settings.autoReturnToRun
        ) {
            operatingMode.wrappedValue = mode
        }
        cqZone = zone
    }

    /// The call frame: searching, the nearest visible spot within the tuning
    /// tolerance — the list ⌘↑/⌘↓ step through, so a hidden worked station
    /// never ghosts. First the erase rule for a call the app filled earlier,
    /// then the frame for wherever the VFO is now.
    private func followSpots(vfoHz: Int) {
        guard settings.callFrameEnabled, operatingMode.wrappedValue == .searchPounce else {
            flow.updateCallFrame(nil)
            return
        }
        let vfoKHz = Double(vfoHz) / 1000
        let toleranceHz = settings.tuningToleranceHz.hz(for: currentModeClass)
        flow.tunedAway(toKHz: vfoKHz, toleranceKHz: Double(toleranceHz) / 1000, operatingContext)
        flow.updateCallFrame(SpotStore.nearest(
            in: visibleSpotsOnBand,
            toKHz: vfoKHz,
            withinHz: toleranceHz,
            workedCalls: workedCallsOnCurrentBandMode,
            workedCallCounties: workedCallCountiesOnCurrentBandMode
        ))
    }

    /// Recompute the frame from where the radio is now — after the option or
    /// the mode changes rather than the VFO.
    private func refreshCallFrame() {
        guard let hz = radio.radioState?.frequencyHz else {
            flow.updateCallFrame(nil)
            return
        }
        followSpots(vfoHz: hz)
    }

    private func operatingModeChanged() {
        if !RepeatCQPolicy.continues(in: operatingMode.wrappedValue) {
            interruptRepeat(.leftRun)
        }
        refreshCallFrame()
    }

    /// Space in the empty call field, with a ghost showing.
    private func takeCallFrame() {
        guard flow.takeCallFrame(operatingContext) else { return }
        focusedField = .call
    }


    // MARK: CW speed

    private func syncSpeedFromRadio() {
        guard let wpm = radio.radioReportedWPM, wpm != settings.wpm else { return }
        settings.wpm = wpm
    }

    private func adjustWPM(by delta: Int) {
        settings.wpm = min(50, max(8, settings.wpm + delta))
        radio.syncWPM(settings.wpm, settings: settings)
    }

    // MARK: Repeat CQ

    /// Repeat CQ is a mode (the toggle) with a loop running inside it (the
    /// task). Three things happen to it, and they are kept apart on purpose:
    ///
    /// - **arm** (the toggle on): the mode is on and nothing goes on the air.
    ///   F1, the CQ button, or ESM's Return start the loop.
    /// - **pause** (`pauseRepeat`, `interruptRepeat`): the loop stops, the
    ///   mode stays armed. Any keystroke but a shortcut does this — the
    ///   operator has started answering someone — and so do leaving Run, a
    ///   CW ⇄ phone change and a disconnect. F1 starts it again.
    /// - **restart** (`restartRepeat`): the CQ comes off the air and the loop
    ///   starts over from the top, at once.
    ///
    /// Only the toggle itself turns the mode off. N1MM's Alt+R behaves this
    /// way (`RepeatCQPolicy`); until 2026-08-15 a keystroke here disengaged,
    /// so every QSO cost a click on the toggle, and until 2026-08-16 the
    /// toggle keyed a CQ on the click and every interruption disarmed it.
    private func repeatCQChanged() {
        switch RepeatCQPolicy.onToggle(armed: repeatCQ) {
        case .armOnly:
            break
        case .cancelLoop:
            pauseRepeat()
        }
    }

    /// The loop is running when the task is; the mode is armed when the
    /// toggle is. Paused is armed and not running — which is also the state
    /// right after arming, before F1.
    private var repeatPaused: Bool { repeatCQ && repeatTask == nil }

    private func pauseRepeat() {
        repeatTask?.cancel()
        repeatTask = nil
    }

    /// Something other than the toggle took the loop down. The mode follows
    /// `RepeatCQPolicy` — it stays armed through all of them.
    private func interruptRepeat(_ interruption: RepeatCQPolicy.Interruption) {
        pauseRepeat()
        if !RepeatCQPolicy.staysArmed(through: interruption) { repeatCQ = false }
    }

    /// Whether the loop has a radio and a message path to run on: CW, phone
    /// with the voice path ready, or RTTY with its own path ready.
    private var canRunRepeatLoop: Bool {
        RepeatCQPolicy.loopCanRun(connected: radio.isConnected, modeClass: currentModeClass,
                                  phoneKeysReady: phoneKeysEnabled,
                                  isRTTY: currentRawMode.uppercased() == "RTTY",
                                  rttyReady: radio.rttyStatus.isReady)
    }

    /// F1 in Run while the mode is armed: the CQ comes off the air and the
    /// loop starts from the top, sending `transmission` first. When the loop
    /// cannot run — no radio, a phone path that is not ready — the CQ goes
    /// out once, as with the mode off, and the mode stays armed: never a
    /// silent disarm.
    private func restartRepeat(sending transmission: EntryFlow.Transmission) {
        pauseRepeat()
        radio.abortTransmission(settings: settings)
        guard canRunRepeatLoop, transmission != .silent else {
            transmit(transmission)
            return
        }
        // RTTY repeats only after the radio's own finish of each CQ
        // (`RTTYRepeatLoop`); any other end pauses the repeat as a keystroke
        // does — armed, F1 starts it again. A task already replaced or
        // cancelled pauses nothing, so it cannot stop its successor.
        if case .rtty = transmission {
            repeatTask = Task {
                let ending = await RTTYRepeatLoop.run(
                    radio: radio,
                    send: { transmit(flow.transmission(at: 0, context: operatingContext)) },
                    interval: { settings.repeatIntervalSeconds },
                    armed: { repeatCQ })
                if ending == .sendDidNotFinish, !Task.isCancelled { pauseRepeat() }
            }
            return
        }
        repeatTask = Task {
            while !Task.isCancelled && repeatCQ {
                // Re-resolve each pass: the CW macros expand against live entry
                // state, and the mapping may have been edited between repeats.
                let outgoing = flow.transmission(at: 0, context: operatingContext)
                // Nothing to send — the path withheld since the loop began:
                // pause, armed (F1 starts it again), rather than wait out the
                // interval and try again in silence; the row says why.
                guard outgoing != .silent else {
                    // A task already replaced or cancelled pauses nothing.
                    if !Task.isCancelled { pauseRepeat() }
                    return
                }
                transmit(outgoing)
                await waitForEndOfTransmission(outgoing)
                do {
                    try await Task.sleep(
                        nanoseconds: UInt64(settings.repeatIntervalSeconds * 1_000_000_000))
                } catch {
                    break
                }
            }
        }
    }

    /// How long to hold before the next repeat. CW is estimated from the text
    /// and the speed; voice is not estimated at all — the radio reports when a
    /// message stops, which is exactly what other loggers cannot do for a
    /// radio's own recorder, and why their repeat interval has to be hand-tuned.
    private func waitForEndOfTransmission(_ transmission: EntryFlow.Transmission) async {
        switch transmission {
        case .cw(let text):
            let onAir = radio.estimatedSendDuration(text, settings: settings)
            try? await Task.sleep(nanoseconds: UInt64(onAir * 1_000_000_000))
        case .voice, .recording:
            await waitForVoicePlaybackToFinish()
        case .rtty:
            // Not reached by the repeat loop, which runs RTTY through
            // `RTTYRepeatLoop`; kept so the switch stays exhaustive.
            await radio.waitUntilRTTYIdle()
        case .silent:
            break
        }
    }

    /// Wait for the radio to start, then finish, playing. Only the *start* half
    /// is bounded — 2 s, since `IC` is polled every 0.5 s and a short message
    /// can begin and end between polls, in which case this falls through to
    /// the repeat interval rather than wait for a start it already missed.
    ///
    /// The *finish* half has no deadline: it holds for as long as
    /// `radio.isVoicePlaying` keeps reading true, so a link that dies without
    /// the transport noticing would stall it. Accepted rather than closed
    /// because Esc, a disconnect, or a mode change all cancel the repeat task
    /// this runs under regardless of what the radio is reporting, and every
    /// iteration awaits 100 ms, so the wait sits at a light 10 Hz poll rather
    /// than busy-looping while it lasts.
    private func waitForVoicePlaybackToFinish() async {
        let startDeadline = Date().addingTimeInterval(2)
        while !radio.isVoicePlaying, Date() < startDeadline, !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
        guard radio.isVoicePlaying else { return }
        while radio.isVoicePlaying, !Task.isCancelled {
            try? await Task.sleep(nanoseconds: 100_000_000)
        }
    }

    // MARK: Message sets in the logs folder

    /// The logs folder is chosen (now, or before this launch): the
    /// message sets this Mac saved on its own follow it, once, the way the
    /// recordings do on `voiceStore.reload()`. Best effort — a failure leaves
    /// the local files for the next look and says so in the log; nothing on
    /// screen depends on it, since the sets are also in every log file.
    private func adoptMessageSetsIntoCloudFolder() {
        do {
            let moved = try MessageMemory.standard.adoptThisMacsSetsIfNeeded()
            if !moved.isEmpty {
                NSLog("MessageMemory: moved message sets to the logs folder: \(moved.joined(separator: ", "))")
            }
        } catch {
            NSLog("MessageMemory: could not move this Mac's message sets to the logs folder: \(error)")
        }
    }

    // MARK: Document naming + automatic first save

    /// Give unsaved logs a useful default name: "2026-07-25 ALQP KE5CW".
    private func applyDefaultDocumentName() {
        guard let window = hostWindow,
              let nsDocument = window.windowController?.document as? NSDocument else { return }
        document.knownFileURL = nsDocument.fileURL
        guard nsDocument.fileURL == nil else { return }
        let name = LogDocument.defaultDisplayName(
            partyID: document.log.partyID,
            callsign: document.log.station.callsign,
            activatedParks: document.log.myPotaRefs,
            potaProgram: flow.standaloneContest?.potaProgram == true,
            eventName: document.log.eventName
        )
        nsDocument.displayName = name
        window.title = name
    }

    /// Once Contest Setup completes, write the log straight into the logs
    /// folder (no save panel) so it exists on disk from the
    /// first minute. Later edits ride normal autosave-in-place; relaunching
    /// restores the window, so the operator picks up where they left off.
    private func autoSaveNewDocumentIfNeeded() {
        guard document.log.setupCompleted,
              let window = hostWindow,
              let nsDocument = window.windowController?.document as? NSDocument,
              nsDocument.fileURL == nil else { return }

        // Need a logs folder first; offer the chooser once. Declining leaves
        // the classic ⌘S flow, and says so.
        if !CloudMirror.isConfigured {
            guard CloudMirror.chooseFolder() else {
                copyNotice = "This log has no file yet — save it with ⌘S, or choose a logs folder (⇧⌘O)"
                return
            }
            adoptMessageSetsIntoCloudFolder()
        }

        let baseName = LogDocument.defaultDisplayName(
            partyID: document.log.partyID,
            callsign: document.log.station.callsign,
            activatedParks: document.log.myPotaRefs,
            potaProgram: flow.standaloneContest?.potaProgram == true,
            eventName: document.log.eventName
        )
        // A folder that has gone missing must not look like a saved log.
        let notSaved = "This log is not saved: the logs folder cannot be reached. Save it with ⌘S, or see ⇧⌘O"
        guard let url = CloudMirror.uniqueSaveURL(baseName: baseName) else {
            copyNotice = notSaved
            return
        }
        nsDocument.save(to: url, ofType: nsDocument.fileType ?? "QSO Party Log", for: .saveOperation) { error in
            if let error {
                NSLog("Auto-save failed: \(error)")
                Task { @MainActor in copyNotice = notSaved }
            } else {
                Task { @MainActor in
                    document.knownFileURL = url
                }
            }
        }
    }

    /// Write the document through to disk after every QSO change (log, edit,
    /// delete, undo) so a crash or power loss mid-contest never costs
    /// contacts. Drafts that don't have a file yet are skipped — the
    /// setup-completion auto-save gives them one.
    private func autoSaveAfterChange() {
        guard !document.isChangingFile, let window = hostWindow,
              let nsDocument = window.windowController?.document as? NSDocument,
              let url = nsDocument.fileURL else { return }
        nsDocument.save(to: url, ofType: nsDocument.fileType ?? "QSO Party Log", for: .saveOperation) { error in
            if let error {
                NSLog("Auto-save after QSO change failed: \(error)")
            }
        }
    }

    /// Keep what `LogLinker` just changed in this log. Its changes register
    /// no undo — ⌘Z here must only undo what was done here — so nothing has
    /// marked the document edited, and this window may not be the tab in
    /// front, where `.onChange(of: document.log.qsos)` is unproven. So the
    /// linker asks outright: write through to the file as every row change
    /// does, or, for a log with no file yet, mark it edited so closing it
    /// asks. Each outcome is logged — that line is the evidence a copy made
    /// into a background tab reached the disk.
    private func keepLinkedChange() {
        keepBackgroundChange(kind: "linked change", contact: "A contact copied into this log")
    }

    /// Keep a contact the WSJT-X link appended (`DigitalLink.Sink.keep`): the
    /// same path as a linked copy, for the same reason — the link logs into
    /// this window while it is a background tab or miniaturised, and its
    /// undo manager may not be there to mark the document edited.
    private func keepDigitalContact() {
        keepBackgroundChange(kind: "WSJT-X contact", contact: "A contact WSJT-X logged into this log")
        // Made and over with, so it is kept, but somebody has to claim it.
        if flow.needsOperator() {
            copyNotice = "WSJT-X logged a contact with nobody signed on. Sign on (⌃O), and set its Operator with Edit Contact"
        }
    }

    private func keepBackgroundChange(kind: String, contact: String) {
        let label = LogDocument.contestShortLabel(partyID: document.log.partyID)
        guard let window = hostWindow,
              let nsDocument = window.windowController?.document as? NSDocument else {
            // Nothing to mark and nothing to save through: say so here, in
            // this log's own strip, rather than let it look saved.
            Self.linkerLog.error("kept \(kind, privacy: .public) in \(label, privacy: .public): no document reachable")
            copyNotice = "\(contact) is not saved yet — save it with ⌘S"
            return
        }
        // Edited first, in every case: a save that fails, or never runs,
        // then leaves a log that knows it has unsaved rows and asks on
        // close. A save that succeeds clears it again.
        nsDocument.updateChangeCount(.changeDone)
        guard !document.isChangingFile else { return }
        guard let url = nsDocument.fileURL else {
            Self.linkerLog.notice("kept \(kind, privacy: .public) in \(label, privacy: .public): marked edited (no file yet)")
            return
        }
        nsDocument.save(to: url, ofType: nsDocument.fileType ?? "QSO Party Log", for: .saveOperation) { error in
            if let error {
                Self.linkerLog.error("kept \(kind, privacy: .public) in \(label, privacy: .public): save failed — \(error.localizedDescription, privacy: .public)")
                Task { @MainActor in
                    copyNotice = "\(contact) could not be saved — \(error.localizedDescription)"
                }
            } else {
                Self.linkerLog.notice("kept \(kind, privacy: .public) in \(label, privacy: .public): saved")
            }
        }
    }

    private func revalidate() {
        flow.revalidate(operatingContext)
    }

    /// The Log button and any Return that is not driven by ESM.
    private func logContact() {
        apply(flow.logContact(operatingContext, undoManager: undoManager))
    }

    // MARK: F-key handling (AppKit monitor — reliable across macOS versions)

    /// Every key the monitor rules on, and every media key it notices, goes to
    /// the unified log — `log show --predicate 'subsystem ==
    /// "org.b5n.QSOPartyLogger"' --last 10m` — so "the F-keys do nothing" can
    /// be read off the Mac that said it, key code and all.
    private static let keyLog = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "keys")

    private func installKeyMonitor() {
        guard keyMonitor == nil else { return }
        keyMonitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { event in
            // The monitor is app-wide, and every rule — which window owns the
            // keystroke, what it does, whether it is swallowed — lives in
            // `KeyMonitorGate` where it can be tested. This closure reads the
            // window state, asks, and dispatches, in that order: the loop stops
            // and the transmitter comes down *before* the key's own action, so
            // F2 during a repeating CQ replaces the CQ instead of stacking
            // behind it.
            let command = event.modifierFlags.contains(.command)
            let shift = event.modifierFlags.contains(.shift)
            let option = event.modifierFlags.contains(.option)
            let focus = KeyMonitorGate.focus(currentWindows())
            let response = KeyMonitorGate.response(
                keyCode: event.keyCode,
                command: command,
                shift: shift,
                option: option,
                focus: focus,
                repeatRunning: repeatTask != nil,
                decodeListLive: decodeListLive(),
                rttyPaneLive: rttyStore.status != .hidden,
                rttySending: radio.rttyIsSending
            )
            Self.keyLog.log("\(KeyDiagnostics.traceLine(keyCode: event.keyCode, command: command, shift: shift, option: option, focus: focus, response: response), privacy: .public)")
            if focus == .document {
                noteKeyDown(keyCode: event.keyCode, command: command, shift: shift,
                            option: option, action: response.action)
            }

            // A keystroke pauses the loop and leaves the mode armed — the
            // operator is answering someone; F1 will start it again.
            if response.stopsRepeat { pauseRepeat() }
            if response.abortsTransmission {
                radio.abortTransmission(settings: settings)
                // WSJT-X's transmission too: HaltTx, and the key if the app
                // holds it for WSJT-X — only while the link is up.
                DecodeListOwnership.shared.haltTransmitIfLinked()
            }
            // Esc, after the abort: a call picked in the RTTY pane is let go
            // and its held text appears (ruling R20).
            if response.releasesHeardSelection { rttyStore.releaseSelection(because: "Esc") }
            if let action = response.action { perform(action) }
            return response.consumesEvent ? nil : event
        }
        // Media keys are the system's; this only looks. An F row in
        // multimedia mode sends brightness where F1 should be, and the
        // operator deserves to be told rather than left pressing.
        mediaKeyMonitor = NSEvent.addLocalMonitorForEvents(matching: .systemDefined) { event in
            guard let key = KeyDiagnostics.mediaKey(subtype: Int(event.subtype.rawValue), data1: event.data1),
                  KeyMonitorGate.focus(currentWindows()) == .document
            else { return event }
            Self.keyLog.log("media key \(key.name, privacy: .public) \(key.isDown ? "down" : "up", privacy: .public)")
            if let notice = KeyDiagnostics.fRowNotice(for: key) {
                keyReadout.fRowNotice = notice
                keyReadout.lastKeyReadout = "\(key.name) — a media key, not a function key"
            }
            return event
        }
    }

    /// The legend's last-key line, and the F-row notice's lifecycle: a system
    /// key on an F position raises it, any real function key clears it.
    private func noteKeyDown(keyCode: UInt16, command: Bool, shift: Bool, option: Bool,
                             action: KeyMonitorGate.Action?) {
        keyReadout.lastKeyReadout = KeyDiagnostics.lastKeyReadout(keyCode: keyCode, command: command,
                                                                  shift: shift, option: option, action: action)
        if let notice = KeyDiagnostics.fRowNotice(forKeyCode: keyCode) {
            keyReadout.fRowNotice = notice
        } else if case .sendMessage = action {
            keyReadout.fRowNotice = nil
        } else if case .editMessage = action {
            // A real function key arrived, so the media-key notice is stale
            // whether it transmitted or opened the editor.
            keyReadout.fRowNotice = nil
        } else if action == .clearEntry {
            keyReadout.fRowNotice = nil
        }
    }

    /// The live window state the gate reasons about.
    private func currentWindows() -> KeyMonitorGate.Windows {
        let key = NSApp.keyWindow
        return KeyMonitorGate.Windows(
            host: hostWindow?.windowNumber,
            key: key?.windowNumber,
            keySheetParent: key?.sheetParent?.windowNumber,
            bandMap: bandMapPanel?.windowNumber,
            decodeList: decodeListPanel?.windowNumber,
            hostHasAttachedSheet: hostWindow?.attachedSheet != nil,
            modal: NSApp.modalWindow?.windowNumber
        )
    }

    private func perform(_ action: KeyMonitorGate.Action) {
        switch action {
        // ⌘= / ⌘- (plus keypad variants): CW speed ±1 WPM; with ⇧, ±2.
        case .adjustWPM(let delta): adjustWPM(by: delta)
        // ⌘↓/⌘↑: previous/next spot on the band. ⌘J: back to CQ.
        case .previousSpot: jumpToSpot(.down)
        case .nextSpot: jumpToSpot(.up)
        // ⌘G/⇧⌘G: the next needed multiplier on the air, on any band.
        case .nextSpottedMult: spottedMults.step(.up)
        case .previousSpottedMult: spottedMults.step(.down)
        case .jumpToCQFrequency: jumpToCQFrequency()
        case .toggleBandMap: toggleBandMap()
        case .toggleBandMapBolt: toggleBandMapBolt()
        // ⌥⌘L: linked copies between open logs, off or on.
        case .toggleContactCopying: settings.copyContactsToInStateLogs.toggle()
        case .sendMessage(let index): sendMessageAt(index)
        case .editMessage(let index): editMessageAt(index)
        case .clearEntry: clearEntry()
        // The gate hoists Esc into `Response.abortsTransmission` — which every
        // key does during a repeat — so this never arrives here. It keeps the
        // table exhaustive.
        case .abortTransmission: radio.abortTransmission(settings: settings)
        case .exportADIF: exportADIF()
        case .exportCabrillo: if cabrilloOffered { exportCabrillo() }
        case .exportPota: exportPota()
        // ⇧⌘← / ⇧⌘→: the VFO by 100 Hz.
        case .nudgeVFO(let hz): nudgeVFO(byHz: hz)
        // ⌘/: hints on every button, and the legend under the messages row.
        case .toggleShortcutHints: settings.showShortcutHints.toggle()
        // ⇧⌘L: the whole log to RUMlogNG again; a second press stops it.
        case .sendLogToRUMlog: sendWholeLogToRUMlog()
        // ⇧⌘F: the decode list; ⌥⌘F: the WSJT-X window forward.
        case .toggleDecodeList: toggleDecodeList()
        case .showDigitalProgram: DigitalLink.shared.showProgram()
        // ⇧⌘↑ / ⇧⌘↓ and ⇧⌘Return: the list driven from here — it never takes
        // the keyboard. The gate hands these over only while this window
        // holds the list and it is on screen (`decodeListLive`).
        case .moveDecodeSelection(let delta): DigitalLink.shared.moveSelection(by: delta)
        case .answerDecode: DigitalLink.shared.answerSelected()
        case .answerNeededDecode: DigitalLink.shared.answerNeeded()
        // The same chords while the RTTY pane shows: its calls heard.
        case .moveHeardSelection(let delta): rttyStore.moveSelection(by: delta)
        // The selection, else the heard ghost (ruling R21).
        case .takeHeardCall:
            switch flow.takeHeardKey(selected: rttyStore.selectedCall, operatingContext) {
            case .selected(let call): heardCallWasTaken(call)
            case .ghost: focusedField = .call
            case .nothing: break
            }
        // ⇧⌘T: the signal onto the markers.
        case .alignRTTY:
            if case .tuned = radio.alignRTTY(squelchOpen: rttyStore.isSquelchOpen, offsetHz: rttyStore.offsetHz,
                                             signals: rttyStore.signals, tones: rttyStore.tones) {
                rttyStore.passbandMoved()
            }
        // ⌥⌘↑ / ⌥⌘↓: the next RTTY signal found in the passband.
        case .jumpRTTYSignal(let step):
            if case .tuned = radio.jumpRTTY(step, signals: rttyStore.signals, tones: rttyStore.tones) {
                rttyStore.passbandMoved()
            }
        // ⇧⌘H: the receive audio on this Mac, or not.
        case .toggleRTTYMonitor: rttyStore.toggleMonitor()
        }
    }

    /// A call heard taken — ⇧⌘Return on the selection, or a click on a call
    /// in the pane: into the call field, the selection let go, the cursor in
    /// the call field.
    private func takeHeardCall(_ call: String, how: RTTYTakeHow) {
        flow.takeHeardCall(call, how: how, operatingContext)
        heardCallWasTaken(call)
    }

    /// After a call heard went into the row: the selection let go, the
    /// cursor in the call field.
    private func heardCallWasTaken(_ call: String) {
        rttyStore.releaseSelection(because: "\(call) taken")
        focusedField = .call
    }

    /// Whether this window holds the decode list and its panel is on screen —
    /// the only time the list's own chords drive it.
    private func decodeListLive() -> Bool {
        let ownership = DecodeListOwnership.shared
        return ownership.owner == decodeListWindowID && ownership.panelOnScreen
    }

    /// The radio when there is one; otherwise the band-map cursor, which is
    /// the only VFO the app has while disconnected. Either way the spot
    /// cursor follows, so ⌘↑/⌘↓ step from where the radio now is. The band
    /// plan is left alone: 100 Hz never crosses a mode boundary on purpose.
    private func nudgeVFO(byHz hz: Int) {
        if let target = radio.nudgeFrequency(byHz: hz) {
            spotCursorKHz = Double(target) / 1000
        } else if !radio.isConnected {
            let base = spotCursorKHz ?? Double(currentBand.defaultFreqKHz)
            spotCursorKHz = base + Double(hz) / 1000
        }
    }

    // MARK: Export

    /// The log's file as the window knows it right now — `knownFileURL` alone
    /// can lag a Save As.
    private var exportFileURL: URL? {
        (hostWindow?.windowController?.document as? NSDocument)?.fileURL
            ?? document.knownFileURL
    }

    private func exportADIF() {
        let text: String
        if let party {
            text = AdifExporter.export(log: document.log, party: party)
        } else if let contest = flow.standaloneContest {
            text = AdifExporter.export(log: document.log, contest: contest)
        } else { return }
        // Through .plainText the save panel would append ".txt" — .adi is not
        // an extension of any plain-text type. .adi (LogDocument.swift) is.
        presentExport(
            TextExportDocument(text: text),
            type: .adi,
            name: LogDocument.exportBaseName(fileURL: exportFileURL, log: document.log) + ".adi"
        )
    }

    private func exportCabrillo() {
        // The claim ships here, so a standing conflict re-surfaces even if
        // dismissed earlier. The export itself proceeds untouched — the
        // warning is advice, and the file is never rewritten. ADIF (⌘E)
        // carries no CATEGORY-ASSISTED claim and does not re-arm.
        spotWarningDismissed = SpottingPolicy.rearm(
            dismissed: spotWarningDismissed,
            conflict: spotClaimConflict
        )
        guard let text = CabrilloExporter.export(
            log: document.log, party: party, standalone: flow.standaloneContest, score: score
        ) else { return }
        presentExport(
            TextExportDocument(text: text),
            type: .plainText,
            name: LogDocument.exportBaseName(fileURL: exportFileURL, log: document.log) + ".log"
        )
    }

    /// One ADIF per own park, named CALL@PARK-YYYYMMDD.adi — "A separate log
    /// must be submitted for each park of the multi-park simultaneous
    /// activation" (docs/research/pota/SOURCES.md). The panel picks a folder
    /// once; Finder then shows what landed, which is the receipt.
    private func exportPota() {
        if let notice = AppIntegrity.check() {
            exportNotice = notice
            return
        }
        exportNotice = nil
        let parks = AdifExporter.ownParks(log: document.log)
        guard !parks.isEmpty else { return }
        let contest: ContestDefinition
        if let party { contest = PartyLowering.lowered(party) }
        else if let standalone = flow.standaloneContest { contest = standalone }
        else { return }

        let panel = NSOpenPanel()
        panel.canChooseFiles = false
        panel.canChooseDirectories = true
        panel.canCreateDirectories = true
        panel.prompt = "Export \(parks.count) File\(parks.count == 1 ? "" : "s")"
        panel.message = "One POTA submission file per park will be written here."
        guard panel.runModal() == .OK, let folder = panel.url else { return }

        var written: [URL] = []
        for park in parks {
            let text = AdifExporter.exportForPota(log: document.log, contest: contest, park: park)
            let date = AdifExporter.firstQSODate(log: document.log, park: park) ?? Date()
            let url = folder.appendingPathComponent(
                AdifExporter.potaFileName(callsign: document.log.station.callsign,
                                          park: park, date: date))
            do {
                try Data(text.utf8).write(to: url)
                written.append(url)
            } catch {
                exportNotice = "Could not write \(url.lastPathComponent): \(error.localizedDescription)"
                return
            }
        }
        NSWorkspace.shared.activateFileViewerSelecting(written)
    }

    /// Open the save panel for an export — or say why it cannot open.
    ///
    /// The panel is a sandbox service that validates its caller, so a copy of
    /// the app that was rebuilt while running is refused: AppKit logs "Unable
    /// to display save panel", SwiftUI leaves `isPresented` up, and every
    /// later ⌘E is a no-op (2026-08-15). So: ask `AppIntegrity` first and put
    /// the answer on screen instead of trying; and when the flag is still up
    /// from a presentation that never completed, drop it and raise it again
    /// next turn, so a retry actually presents.
    private func presentExport(_ export: TextExportDocument, type: UTType, name: String) {
        if let notice = AppIntegrity.check() {
            exportNotice = notice
            return
        }
        exportNotice = nil
        exportDoc = export
        exportType = type
        exportName = name
        guard isExporting else {
            isExporting = true
            return
        }
        isExporting = false
        Task { @MainActor in isExporting = true }
    }
}

/// Grabs the hosting NSWindow so the document's display name can be set.
struct WindowAccessor: NSViewRepresentable {
    let onWindow: (NSWindow) -> Void

    func makeNSView(context: Context) -> NSView {
        let view = NSView()
        DispatchQueue.main.async {
            if let window = view.window {
                onWindow(window)
            }
        }
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        DispatchQueue.main.async {
            if let window = view.window {
                onWindow(window)
            }
        }
    }
}

/// Plain-text FileDocument for save panels.
struct TextExportDocument: FileDocument {
    static var readableContentTypes: [UTType] { [.plainText] }
    static var writableContentTypes: [UTType] { [.plainText, .adi] }
    var text: String

    init(text: String) {
        self.text = text
    }

    init(configuration: ReadConfiguration) throws {
        guard let data = configuration.file.regularFileContents else {
            throw CocoaError(.fileReadCorruptFile)
        }
        text = String(decoding: data, as: UTF8.self)
    }

    func fileWrapper(configuration: WriteConfiguration) throws -> FileWrapper {
        FileWrapper(regularFileWithContents: Data(text.utf8))
    }
}

/// The ⇧⌘S toolbar button — its own view because its label follows the
/// operating mode and the typed call, and those reads must land here rather
/// than on the whole window's body (the keystroke fence, 2026-08-30). The
/// button says which one it is before it is pressed: a command that changes
/// meaning has to show it, or it is the same trap as two shortcuts a
/// modifier apart.
private struct SpotToolbarButton: View {
    let document: LogDocument
    let flow: EntryFlow
    /// Evaluated in this body, so whatever it reads registers here.
    let canSpot: (SpotNetworkAvailability.Target) -> Bool
    let action: () -> Void

    private var spotCommand: SpotCommand {
        SpotCommand.target(mode: document.log.operatingMode, entryCall: flow.entry.callNormalized)
    }

    private var canSpotNow: Bool {
        canSpot(spotCommand == .myself ? .myself : .station)
    }

    var body: some View {
        Button(action: action) {
            Label(spotCommand == .myself ? "Spot Myself" : "Spot Station",
                  systemImage: spotCommand == .myself
                      ? "dot.radiowaves.left.and.right" : "dot.radiowaves.right")
        }
        .keyboardShortcut("s", modifiers: [.command, .shift])
        .disabled(!canSpotNow)
        .help(help)
        .shortcutHint("⇧⌘S")
    }

    private var help: String {
        guard canSpotNow else {
            return "Nothing to spot to yet — connect a cluster node, pick a party with a "
                + "QSO Party Hub page, or set your park in Contest Setup; and set your callsign"
        }
        let what = switch spotCommand {
        case .myself: "Spot yourself (⇧⌘S)"
        case .station(let call): "Spot \(call) (⇧⌘S)"
        case .blankStation: "Spot a station (⇧⌘S) — type the call in the sheet"
        }
        return what + " — to the DX cluster, the QSO Party Hub and POTA, whichever apply, "
            + "confirmed before it sends. Or right-click any spot on the band map, or any "
            + "row in the log."
    }
}
