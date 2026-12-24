import SwiftUI

/// The key-diagnostics readout — its own observable object so a keystroke
/// invalidates the notice strip alone. As `MainView` `@State` it invalidated
/// the whole window on every keyDown, log table and sidebar included.
@MainActor
@Observable
final class KeyReadout {
    /// The last key the monitor ruled on, for the shortcut-hints legend.
    var lastKeyReadout: String?
    /// The line under the messages row when the F row arrives as media keys —
    /// `KeyDiagnostics.fRowNotice`. Cleared by the next real function key.
    var fRowNotice: String?
}

/// Everything under the radio bar that follows the operator's typing: the
/// entry row, the super check strip, the messages row, the notice strip and
/// the worked-before table. Its own view so a keystroke invalidates exactly
/// this cluster — `MainView.body` reads no `EntryState` at all, and the log
/// table and sidebar re-render per contact, never per character.
///
/// `context` is a closure on purpose: it is evaluated inside this body, so
/// the radio/settings reads it makes register here rather than on the window.
struct EntrySection: View {
    let document: LogDocument
    let flow: EntryFlow
    @Bindable var settings: AppSettings
    let radio: RadioController
    let callbookClient: CallbookClient
    let potaParkClient: PotaParkClient
    var bandMapModel: BandMapModel?
    let keyReadout: KeyReadout
    let context: () -> EntryFlow.Context
    @FocusState.Binding var focus: EntryBar.Field?
    /// Reported up so the log table can give back exactly what this table
    /// takes — the window's frame reads a plain `@State`, so it re-renders
    /// only when the height actually changes, not per keystroke.
    @Binding var workedBeforeHeight: CGFloat
    @Binding var exportNotice: String?
    /// What `LogLinker` did with the contact just logged here — copied into
    /// the in-state log, or not and why — and which way ⌥⌘L just went.
    @Binding var copyNotice: String?
    @Binding var repeatCQ: Bool
    let repeatPaused: Bool
    let cqFrequencyHz: Int?
    let onLog: () -> Void
    let onTakeCallFrame: () -> Void
    let onSendMessage: (Int) -> Void
    let onEditMessage: (Int) -> Void
    let onJumpToCQ: () -> Void

    private var entry: EntryState { flow.entry }
    private var party: PartyDefinition? { flow.party }

    var body: some View {
        let context = context()
        let contacts = workedBefore
        let archiveLine = workedBeforeArchiveLine(contacts: contacts)
        let tableHeight = WorkedBeforeTable.height(
            contacts: contacts.count, hasArchiveLine: archiveLine != nil
        )
        VStack(spacing: 0) {
            EntryBar(entry: entry, party: party, layout: entryLayout,
                     parkCaption: parkCaption,
                     callbookCaption: callbookCaption,
                     callFrameColor: callFrameColor, onTakeCallFrame: onTakeCallFrame,
                     form: flow.contestForm, reading: flow.contestReading,
                     creditNotice: flow.creditNotice, setupNotice: flow.setupNotice,
                     onLeaveField: operatorLeft,
                     onLog: onLog, focus: $focus)
                .padding(.horizontal, 12)
                .padding(.vertical, 8)
                .onChange(of: entry.exchange) { flow.revalidate(self.context()) }
                .onChange(of: entry.call) {
                    flow.callChanged(self.context())
                    callbookClient.noteCallChanged(entry.call)
                }
                // The park may pin the state down — typed, prefilled, or
                // pounced, the offer recomputes with it.
                .onChange(of: entry.theirParkTyped) { flow.theirParkEdited(self.context()) }
                .onChange(of: callbookClient.record) {
                    flow.callbookRecord = callbookClient.record
                }
                // The member element can decide the NEW MULT badge (a party
                // may count the worked station itself), so it revalidates
                // like the exchange rather than only gating the log.
                .onChange(of: entry.memberRcvd) { flow.revalidate(self.context()) }
                // Where the exchange has no location (MST) the number and
                // the name are the whole of it, so they decide the status.
                // And in a contest that is its own exchange spec the number,
                // the report and every element field are — `contestEdits`.
                .onChange(of: entry.serialRcvd) {
                    if party?.exchangeIncludesLocation == false || flow.contestForm != nil {
                        flow.revalidate(self.context())
                    }
                }
                .onChange(of: entry.nameRcvd) {
                    if party?.exchangeIncludesLocation == false { flow.revalidate(self.context()) }
                }
                .onChange(of: contestEdits) { flow.revalidate(self.context()) }

            superCheckStrip

            MessagesRow(
                operatingMode: operatingMode,
                keys: messageKeys(context),
                onSend: onSendMessage,
                onEdit: onEditMessage,
                enabled: radio.isConnected
                    && (context.modeClass == .cw
                        || (context.modeClass == .phone && phoneKeysEnabled(context))
                        || (context.modeClass == .digital && flow.digitalKeysNotice(context: context) == nil)),
                pendingIndex: flow.pendingMessageIndex(context),
                repeatEnabled: $repeatCQ,
                repeatPaused: repeatPaused,
                repeatInterval: $settings.repeatIntervalSeconds,
                esmEnabled: $settings.esmEnabled,
                cqFrequencyLabel: cqFrequencyHz.map { String(format: "%.1f", Double($0) / 1000) },
                onJumpToCQ: onJumpToCQ
            )

            noticeStrip(context)

            if tableHeight > 0 {
                WorkedBeforeTable(
                    call: entry.callNormalized,
                    contacts: contacts,
                    archiveLine: archiveLine,
                    currentBand: context.band,
                    currentModeClass: context.modeClass
                )
            }
        }
        .onChange(of: tableHeight, initial: true) { workedBeforeHeight = tableHeight }
    }

    // MARK: Tabbing through an offered field

    /// The element id behind an entry field, for a heard offer accepted by
    /// tabbing through it: an element field's own id, the received report's
    /// and number's by the form. Nil for every other field, and with no form.
    static func elementID(leaving field: EntryBar.Field, form: ContestEntryForm?) -> String? {
        guard let form else { return nil }
        switch field {
        case .element(let id): return id
        case .rstRcvd: return form.rst?.id
        case .serialRcvd: return form.serial?.id
        default: return nil
        }
    }

    /// The hook: a key of the operator's moved the focus out of `field`.
    /// Reads nothing in `body` — the row re-renders for nothing new.
    private func operatorLeft(_ field: EntryBar.Field) {
        guard let id = Self.elementID(leaving: field, form: flow.contestForm) else { return }
        flow.operatorLeftField(id)
    }

    // MARK: The entry row's captions

    /// The entry row's shape for this log — party flags, or the contest's
    /// exchange spec for a v2-only contest (POTA).
    private var entryLayout: EntryLayout {
        EntryLayout(party: party, contest: flow.standaloneContest, form: flow.contestForm,
                    isActivation: !document.log.myPotaRefs.isEmpty)
    }

    /// Everything, beyond the call and the received number, that changes
    /// what a contest's form reads the row as: the element fields, the
    /// received report, and the side this log is entered on (Contest Setup
    /// may change it under a half-typed row). Nil — and so never changing —
    /// for every party and for POTA, whose rows revalidate as they always did.
    private var contestEdits: ContestEdits? {
        guard flow.contestForm != nil else { return nil }
        return ContestEdits(elements: entry.elementValues, rstRcvd: entry.rstRcvd,
                            side: document.log.sideID)
    }

    private struct ContestEdits: Equatable {
        var elements: [String: String]
        var rstRcvd: String
        var side: String
    }

    /// The quiet line under the park field: the refs as parsed, each with its
    /// name when the offline directory knows it. Silent while empty or
    /// unparseable — the red refuse-to-log label owns that case. A park with
    /// an `@subdivision` looks up by its base reference.
    private var parkCaption: String? {
        let typed = entry.theirParkTyped.trimmingCharacters(in: .whitespaces)
        guard !typed.isEmpty else { return nil }
        guard case .success(let parks) = PotaRef.parseList(PotaRef.expandShorthand(typed)), !parks.isEmpty else { return nil }
        let directory = potaParkClient.directory
        let parts = parks.map { ref -> String in
            let base = ref.split(separator: "@", maxSplits: 1).first.map(String.init) ?? ref
            if let name = directory?.park(reference: base)?.name { return "\(ref) · \(name)" }
            return ref
        }
        return parts.joined(separator: "  ·  ")
    }

    /// The callbook's quiet line for the call in the field — only while the
    /// published record is for exactly that call, so a half-edited call
    /// never wears the last station's name.
    private var callbookCaption: String? {
        guard let known = callbookClient.record,
              !entry.call.isEmpty,
              known.call == entry.callNormalized else { return nil }
        guard let line = CallbookCaption.line(
            for: known, stationGrid: document.log.station.gridLocator) else { return nil }
        return "\(line) — \(known.source.label)"
    }

    /// The ghost call's colour — the band map's colour for that spot.
    private var callFrameColor: Color {
        entry.callFrame.flatMap { bandMapModel?.status(for: $0) }?.color ?? .secondary
    }

    // MARK: Messages row

    /// The document owns the mode so it survives a reopen. Writes go straight
    /// to `log` without registering undo — ⌘Z belongs to log edits (see the
    /// same binding note in `MainView`).
    private var operatingMode: Binding<OperatingMode> {
        Binding(
            get: { document.log.operatingMode },
            set: { document.log.operatingMode = $0 }
        )
    }

    /// What the messages row draws for F1–F8 right now.
    private func messageKeys(_ context: EntryFlow.Context) -> [MessagesRow.MessageKey] {
        (0..<8).map { index in
            switch flow.transmission(at: index, context: context) {
            case .cw(let text), .rtty(let text):
                MessagesRow.MessageKey(caption: text, isActive: true)
            case .voice(_, let caption), .recording(_, _, let caption):
                MessagesRow.MessageKey(caption: caption, isActive: true)
            case .silent:
                MessagesRow.MessageKey(caption: context.modeClass == .phone ? "—" : "",
                                       isActive: false)
            }
        }
    }

    /// Whether the phone F-keys can do anything at all: the radio's recorder
    /// is ready, or the recordings path is.
    private func phoneKeysEnabled(_ context: EntryFlow.Context) -> Bool {
        switch context.phoneSource {
        case .radioMemories: radio.voiceStatus.isReady
        case .recordings(let ready): ready
        }
    }

    // MARK: Notice strip

    /// Under the messages row: the shortcut legend while hints are on (⌘/),
    /// the F-row notice when the keyboard sent a media key where an F-key was
    /// expected, why silent phone keys are silent, and an export that could
    /// not run. Inline, dismissable, never a modal.
    @ViewBuilder
    private func noticeStrip(_ context: EntryFlow.Context) -> some View {
        if settings.showShortcutHints {
            VStack(alignment: .leading, spacing: 2) {
                Text(ShortcutLegend.line)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Text(ShortcutLegend.lastKeyLine(keyReadout.lastKeyReadout))
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .help("What the logger last received from the keyboard, and what it did with it — "
                          + "press an F-key here to check the F row reaches the app")
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 4)
        }
        if let notice = keyReadout.fRowNotice {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Label(notice, systemImage: "exclamationmark.triangle.fill")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    keyReadout.fRowNotice = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Dismiss keyboard notice")
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 4)
        }
        // Silent phone keys say why, right where the dashes are — the same
        // gates that silence `transmission(at:)`, so this can only name a
        // blocker that is really blocking. No dismiss button: it reflects
        // live state and clears itself the moment the state is fixed.
        if let notice = flow.phoneKeysNotice(context: context, voiceStatus: radio.voiceStatus) {
            Label(notice, systemImage: "speaker.slash.fill")
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.bottom, 4)
        }
        // Somebody else's voice is never sent without saying so.
        if let notice = flow.borrowedVoiceNotice(context: context) {
            Label(notice, systemImage: "person.wave.2")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.bottom, 4)
        }
        // The same for a digital mode: why RTTY keys are inert, or that FT8,
        // FT4 and PSK31 send nothing from here — never a fall back to CW.
        if let notice = flow.digitalKeysNotice(context: context) {
            Label(notice, systemImage: "keyboard.badge.ellipsis")
                .font(.caption)
                .foregroundStyle(.orange)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.bottom, 4)
        }
        // An export that could not run says so here — the same inline place,
        // never a modal (Tom's rule), and never silence.
        if let notice = exportNotice {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Label(notice, systemImage: "square.and.arrow.up.trianglebadge.exclamationmark")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    exportNotice = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Dismiss export notice")
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 4)
        }
        // An update waiting for the app to quit. Quiet grey, no button, and
        // gone while operating (`UpdatePolicy.isOperating`).
        if let notice = AppUpdater.shared.notice {
            Label(notice, systemImage: "arrow.down.circle")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .padding(.horizontal, 14)
                .padding(.bottom, 4)
        }
        // What became of the contact in the other open logs — "Also logged
        // in TQP as WA", or why it was not copied. Quiet grey: it is news,
        // not a fault. The next contact's line replaces it.
        if let notice = copyNotice {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Label(notice, systemImage: "arrow.turn.down.right")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Button {
                    copyNotice = nil
                } label: {
                    Image(systemName: "xmark.circle.fill")
                }
                .buttonStyle(.plain)
                .foregroundStyle(.secondary)
                .accessibilityLabel("Dismiss copy notice")
            }
            .padding(.horizontal, 14)
            .padding(.bottom, 4)
        }
    }

    // MARK: Super check

    /// Reserved height while the feature is live (option on, and a database
    /// or the party's call history loaded), so the strip filling and emptying
    /// under a 35 WPM exchange never reflows the window. Absent entirely
    /// otherwise.
    @ViewBuilder
    private var superCheckStrip: some View {
        if settings.superCheckEnabled, flow.superCheckLive {
            SuperCheckRow(matches: flow.superCheckMatches, typedCall: entry.callNormalized)
                .padding(.horizontal, 14)
        }
    }

    // MARK: Worked before

    /// Every prior contact with the call in the entry field — the history
    /// table's contents, and the reason it is on screen at all.
    private var workedBefore: [DupeChecker.WorkedContact] {
        DupeChecker.workedContacts(call: entry.callNormalized, log: document.log.qsos)
    }

    /// "KSQP 2025 — JOH" when previous contests know the station and this one
    /// does not — or, failing that, what the party's call history file says
    /// he sends. It is where a pre-filled exchange came from, which is why it
    /// belongs on screen rather than only in the field.
    private func workedBeforeArchiveLine(contacts: [DupeChecker.WorkedContact]) -> String? {
        guard contacts.isEmpty, !entry.callNormalized.isEmpty else { return nil }
        if let seen = flow.archiveIndex.entries(for: entry.callNormalized).first {
            return seen.provenanceLine
        }
        guard let (contestID, parsed) = flow.callHistoryIndex,
              contestID == flow.callHistoryFeed?.id,
              let known = parsed.entry(for: entry.callNormalized),
              !known.isEmpty
        else { return nil }
        let bits = [known.name, known.locations.first, known.userText]
            .compactMap { $0 }
            .filter { !$0.isEmpty }
        return "Call history — \(bits.joined(separator: " · "))"
    }
}
