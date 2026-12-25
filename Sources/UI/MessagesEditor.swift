import SwiftUI

/// Editor for the document's F-key messages — separate Run and S&P sets, on
/// CW (text the app keys), phone (eight voice memories: recordings made here
/// on the Mac, or the radio's own) and RTTY (text) — stored in the log file so
/// every contest keeps its own macros. The recordings themselves live per
/// party on disk (`VoiceStore`), and save as they are made.
struct MessagesEditor: View {
    let document: LogDocument
    @Bindable var settings: AppSettings
    @Environment(\.dismiss) private var dismiss
    /// The document window's undo manager, passed in by the presenter — never
    /// read from this sheet's own environment. A macOS sheet's
    /// `@Environment(\.undoManager)` is not the document window's, so an undo
    /// registered against it never reaches the document's change count:
    /// Save "took" on screen, the document never learned it was dirty, and
    /// closing the log threw the edit away (2026-08-29, the KSQP CQ message
    /// reverting to the default).
    let undoManager: UndoManager?

    @State private var editMode: OperatingMode = .run
    @State private var editClass: ModeClass
    /// The connected radio's voice-memory situation, for the status line and
    /// for greying memories this radio cannot play.
    let voiceStatus: VoiceKeyerStatus
    /// Which message bank the radio is currently in, or nil on a radio with no
    /// banks. Reported rather than corrected — see `voiceStatusText`.
    let voiceBank: Int?
    /// The active party's recordings and the recorder.
    let voiceStore: VoiceStore
    /// The connection, for the phone tab's path status and play-to-radio.
    let radio: RadioController
    /// Play memory N to the radio, exactly as an F-key would.
    let onPlayToRadio: (Int) -> Void
    /// The edits so far. A value, so Restore Defaults and the warning banner
    /// are testable — see `MessagesDraftTests`.
    @State private var draft = MessagesDraft()
    /// Resolved once on appear — `document.party` re-reads the bundle and the
    /// user parties folder on every call, which a view body must not do.
    @State private var party: PartyDefinition?

    /// The F-key slot this sheet was opened for (0-based), when it was opened
    /// from one — right-click on a message button, or ⌥F1–⌥F8. Nil when the
    /// whole set was asked for, from the toolbar or ⇧⌘V.
    private let initialSlot: Int?
    /// Which CW field holds the caret. Set once on appear when the sheet was
    /// opened for a particular key, so revising F6 does not start by hunting
    /// for F6.
    @FocusState private var focusedSlot: Int?

    init(document: LogDocument, settings: AppSettings, voiceStatus: VoiceKeyerStatus, voiceBank: Int?,
         voiceStore: VoiceStore, radio: RadioController, undoManager: UndoManager?,
         onPlayToRadio: @escaping (Int) -> Void,
         initialClass: ModeClass = .cw, initialSlot: Int? = nil, measuring draft: MessagesDraft? = nil) {
        self.document = document
        self.settings = settings
        self.voiceStatus = voiceStatus
        self.voiceBank = voiceBank
        self.voiceStore = voiceStore
        self.radio = radio
        self.undoManager = undoManager
        self.onPlayToRadio = onPlayToRadio
        self.initialSlot = initialSlot
        _editClass = State(initialValue: initialClass)
        // A test's draft, for measuring the sheet with given text in it
        // (`RTTYMessagesPaneTests`): `onAppear` never runs under
        // `sizeThatFits`. Never `document.log` here — an init runs inside the
        // presenter's body, and reading the log there would tie the whole log
        // window's body to every change in it.
        if let draft { _draft = State(initialValue: draft) }
    }

    /// The caption under the title — the one place an operator can discover
    /// what they may type into an F-key. A named constant, and derived from
    /// `MacroToken.allCases` rather than written out, because the hand-written
    /// version omitted `{SERIAL}` for as long as that macro existed and
    /// nothing could see it: a `Text` literal inside a view body is not
    /// reachable from a test.
    static let macroHelp =
        "Stored in this log file, and remembered for this party in your logs folder — a new "
        + "log for it, on any Mac that has the folder, starts from the set you saved last. "
        + "Macros: \(MacroToken.helpList) — prosigns: ( KN + AR = BT * SK"

    /// The RTTY tab's caption. The same macros as CW; no prosigns, which
    /// RTTY has no way to send.
    static let rttyHelp =
        "Stored in this log file, and remembered for this contest like the CW set. Until you edit them "
        + "these are the contest's defaults for your side. Lower case goes out as upper case. "
        + "Macros: \(MacroToken.helpList)"

    /// The cut-number toggle's tooltip. A `String` constant rather than an
    /// interpolated literal at the call site so it resolves to `help`'s
    /// `StringProtocol` overload: interpolating a `MacroToken` straight into a
    /// `LocalizedStringKey` compiles, renders the same, and is deprecated.
    static let cutNumbersHelp =
        "Replaces 0→T and 9→N in the \(MacroToken.rst) and \(MacroToken.serial) "
        + "macros when keying CW. Callsigns and county codes are never altered."

    /// Radio-neutral, per Article 10 — no manufacturer, no model.
    ///
    /// A `static func` rather than a literal in the view body so the wording is
    /// reachable from `VoiceStatusTextTests`, which asserts that no string an
    /// operator can see names a manufacturer. `nonisolated` because it touches
    /// no view state — without it, the `View` conformance infers `@MainActor`
    /// and every synchronous test call warns under Swift 6 strict concurrency,
    /// the same reason `LogDocument`'s pure static helpers are `nonisolated`.
    nonisolated static func voiceStatusText(_ status: VoiceKeyerStatus, bank: Int?) -> String {
        switch status {
        case .unsupported:
            return "This radio reports no voice memories of its own."
        case .notInstalled:
            return "This radio's voice recorder option isn't installed, so it has no "
                + "memories to play."
        case .available(let count):
            var text = "The radio has \(count) voice \(count == 1 ? "memory" : "memories") of its own. "
                + "Record those from its front panel; the app plays them when the source is set "
                + "to the radio's memories."
            if let bank {
                // The app leaves the bank where the last play put it, so the
                // radio's own M-buttons may not address what their labels say.
                //
                // Which memories that bank holds is the radio's business, not
                // ours: naming them here would hard-code one model's layout in
                // the app layer (Article 10).
                text += " The radio is currently in bank \(bank); its front-panel "
                    + "message buttons play that bank."
            }
            return text
        }
    }

    /// Whose set is on screen, while an operator is signed on.
    nonisolated static func whoseText(_ owner: String, hasOwn: Bool) -> String {
        hasOwn ? "These are \(owner)'s own. The station's messages are kept apart from them."
            : "\(owner) has not changed these, so they are the station's. Save a change and it is "
                + "\(owner)'s alone; the station's stay as they are."
    }

    /// The title's line limit: one line only beside the modem picker, which
    /// shows only on the RTTY tab of a radio with both modems. Every other
    /// tab keeps the whole title, as before the picker existed.
    nonisolated static func titleLineLimit(_ tab: ModeClass, modemPickerShows: Bool) -> Int? {
        tab == .digital && modemPickerShows ? 1 : nil
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            // On a radio with its own modem and this app's too, the choice of
            // modem sits on the title's row on the RTTY tab: a row of its own
            // would push the tab past the editor's floor
            // (`RTTYMessagesPaneTests`). Only there is the title cut to a line.
            let modemPicker = editClass == .digital && radio.rttyOffersBothModems
            HStack(alignment: .firstTextBaseline, spacing: 12) {
                Text((document.messagesOwner.map { "\($0)'s messages" } ?? "Messages")
                     + " — \(party?.name ?? document.log.partyID)")
                    .font(.title3.weight(.semibold))
                    .lineLimit(Self.titleLineLimit(editClass, modemPickerShows: modemPicker))
                    .truncationMode(.tail)
                if modemPicker {
                    Spacer(minLength: 0)
                    RTTYModemRow(settings: settings, radio: radio)
                }
            }
            if let owner = document.messagesOwner {
                let hasOwn = document.log.operatorMessages[owner] != nil
                HStack(spacing: 12) {
                    Label(Self.whoseText(owner, hasOwn: hasOwn), systemImage: "person.wave.2.fill")
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer(minLength: 0)
                    if hasOwn {
                        Button("Use the Station's") {
                            draft = MessagesDraft(document.log.messages, rttyDefaults: document.defaultRTTYMessages)
                        }
                        .controlSize(.small)
                        .keyboardShortcut("r", modifiers: [.command, .option])
                        .help("Put the station's messages back in place of \(owner)'s, on Save (⌥⌘R)")
                        .shortcutHint("⌥⌘R")
                    }
                }
                .frame(height: 20)
            }
            if editClass == .cw {
                Text(Self.macroHelp)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            } else if editClass == .digital {
                Text(Self.rttyHelp)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            // On the RTTY tab of a sound-card radio, the output device and PTT
            // it shares with Phone sit on this row, and its input device on
            // the next: rows of their own would push the tab past the
            // editor's floor (`RTTYMessagesPaneTests`).
            HStack(spacing: 16) {
                Picker("", selection: $editClass) {
                    Text("CW").tag(ModeClass.cw)
                    Text("Phone").tag(ModeClass.phone)
                    Text("RTTY").tag(ModeClass.digital)
                }
                .pickerStyle(.segmented)
                .help("CW messages are text the app keys. Phone messages are recordings made here, "
                      + "or the radio's own voice memories. RTTY messages are text (⇧⌘V opens Phone, ⇧⌘Y RTTY).")
                if editClass == .digital, radio.rttyHearsThroughASoundCard {
                    RTTYAudioOutRow(settings: settings, radio: radio)
                }
            }

            HStack(spacing: 16) {
                Picker("", selection: $editMode) {
                    ForEach(OperatingMode.allCases, id: \.self) { mode in
                        Text(mode == .run ? "Run (CQ)" : "Search & Pounce").tag(mode)
                    }
                }
                .pickerStyle(.segmented)
                if editClass == .digital, radio.rttyHearsThroughASoundCard {
                    RTTYAudioInRow(settings: settings, radio: radio)
                }
            }

            if editClass == .cw {
                Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
                    ForEach(0..<MessagesDraft.slotCount, id: \.self) { index in
                        GridRow {
                            Text("F\(index + 1)")
                                .font(.callout.weight(.bold))
                                .frame(width: 30, alignment: .trailing)
                            TextField("", text: binding(index))
                                .font(.body.monospaced())
                                .frame(width: 360)
                                .focused($focusedSlot, equals: index)
                        }
                    }
                }
            } else if editClass == .digital {
                RTTYMessagesPane(draft: $draft, editMode: editMode,
                                 modemRefuses: radio.rttyUsesRadioModem
                                     ? { radio.rttyModemUnsendable(in: $0) ?? [] } : nil)
            } else {
                // The recorder rows, the source and device controls, and the
                // F-key mapping — one place for everything about phone keys.
                // `voiceMemoryPickerCaption`, not `draft.edited.…`: the latter
                // rebuilds the whole MessageSets once per row per memory, 64
                // times a render.
                VoiceMessagesPane(
                    store: voiceStore, settings: settings, radio: radio,
                    voiceStatus: voiceStatus, editMode: editMode,
                    name: nameBinding, mapping: memoryBinding,
                    pickerCaption: voiceMemoryPickerCaption, onPlayToRadio: onPlayToRadio
                )

                if voiceStatus != .unsupported {
                    Text(Self.voiceStatusText(voiceStatus, bank: voiceBank))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            if editClass == .cw, let party, let mismatch = draft.mismatch(with: party) {
                HStack(spacing: 8) {
                    Image(systemName: "exclamationmark.triangle.fill")
                        .foregroundStyle(.orange)
                    Text("\(mismatch.warning(partyName: party.name)) Restore Defaults (⇧⌘R) fixes it.")
                        .font(.caption)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .padding(8)
                .background(Color.orange.opacity(0.12), in: RoundedRectangle(cornerRadius: 6))
            }

            if editClass == .cw {
                VStack(alignment: .leading, spacing: 4) {
                    Toggle("Send cut numbers (599 → 5NN, 40 → 4T)", isOn: $settings.cwCutNumbers)
                        .help(Self.cutNumbersHelp)
                    Toggle("Also cut 1 → A (199 → ANN)", isOn: $settings.cwCutNumberOne)
                        .help("Less universal than 0→T and 9→N — leave off if stations ask for repeats.")
                        .disabled(!settings.cwCutNumbers)
                        .padding(.leading, 20)
                }
            }

            HStack {
                Button("Restore Defaults", action: applyPartyDefaults)
                    // ⇧⌘R, not ⇧⌘D: the Contest Dashboard window claims ⇧⌘D
                    // as a `Window` scene shortcut, which lives in the Window
                    // menu and stays active whichever window is key — it would
                    // shadow this button entirely.
                    .keyboardShortcut("r", modifiers: [.command, .shift])
                    .help("Replace all messages — CW, phone and RTTY, Run and S&P — with "
                          + "\(party?.name ?? "this party")'s defaults (⇧⌘R)")
                    .shortcutHint("⇧⌘R")
                if editClass == .digital {
                    // On this row, not under the fields: the tab keeps the
                    // CW tab's floor with every field noted.
                    RTTYSendControls(settings: settings, radio: radio,
                                     myCall: document.log.station.callsign)
                }
                Spacer()
                Button("Cancel") { dismiss() }
                    .keyboardShortcut(.cancelAction)
                    .shortcutHint("Esc")
                Button("Save") {
                    document.updateMessages(draft.edited, undoManager: undoManager)
                    dismiss()
                }
                .keyboardShortcut(.defaultAction)
                .shortcutHint("⏎")
            }
        }
        .padding(20)
        // Floored so the warning banner appears and disappears inside space the
        // sheet already occupies, instead of resizing the modal mid-keystroke.
        // `.topLeading` is load-bearing: the default `.center` would split the
        // banner's height evenly above and below, moving the eight F-key fields
        // 21.5 pt each time the verdict flips — under the operator's own caret.
        // The line that says whose they are is over and above that floor.
        .frame(minWidth: 900, minHeight: document.messagesOwner == nil ? 560 : 592, alignment: .topLeading)
        .onAppear {
            party = document.party
            draft = MessagesDraft(document.messages, rttyDefaults: document.defaultRTTYMessages)
            // Opened for one key: put the caret in it. Only on the CW side —
            // on the Phone tab a slot is a picker, and stealing focus into a
            // picker would swallow the ⌘1–⌘8 the recorder rows use.
            if let initialSlot, editClass == .cw { focusedSlot = initialSlot }
        }
    }

    private func applyPartyDefaults() {
        draft.restoreDefaults(for: party)
    }

    private func binding(_ index: Int) -> Binding<String> {
        Binding(
            get: { draft[editMode, index] },
            set: { draft[editMode, index] = $0 }
        )
    }

    private func nameBinding(_ memoryIndex: Int) -> Binding<String> {
        Binding(
            get: { draft.voiceMemoryNames[memoryIndex] },
            set: { draft.setVoiceMemoryName($0, at: memoryIndex) }
        )
    }

    private func memoryBinding(_ index: Int) -> Binding<Int?> {
        Binding(
            get: { draft[voice: editMode, index] },
            set: { draft[voice: editMode, index] = $0 }
        )
    }

    /// The F-key picker's label for one memory option — the recorded name,
    /// marked when this radio does not go that high. Never hides the option:
    /// a mapping built for an 8-memory radio must stay visible and intact
    /// while a smaller one (or none) is plugged in, matching the memory-name
    /// fields above, which stay editable rather than disappearing. With no
    /// radio connected (`memoryCount == 0`) every option is offered unmarked,
    /// since there is nothing yet to say it doesn't fit.
    private func voiceMemoryPickerCaption(_ memory: Int) -> String {
        let caption = draft.voiceMemoryCaption(memory)
        guard voiceStatus.memoryCount > 0, memory > voiceStatus.memoryCount else { return caption }
        return "\(caption) — not on this radio"
    }
}
