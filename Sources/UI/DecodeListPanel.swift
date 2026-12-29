import AppKit
import SwiftUI

/// The decode list: FT8 and FT4 through WSJT-X (design 2026-12-06, "What the
/// operator sees"). Stations WSJT-X has decoded calling CQ, newest period on
/// top, coloured by what the open log would make of the contact — answered
/// with ⇧⌘Return from the log window, which keeps the keyboard throughout.
///
/// A panel beside the log window, built like the band map's: an `NSPanel`
/// that becomes key only if it must, its frame remembered — but floating, so
/// it stays in front of the log window and of WSJT-X's own (the operator,
/// 2026-12-07: "currently it hides behind other windows"). Everything it
/// shows is `DigitalLink`'s state, read as given — the panel never words a
/// note of its own over the link's.
enum DecodeListPanel {

    static let title = "Decode List — WSJT-X"
    static let defaultSize = NSSize(width: 560, height: 380)

    // MARK: What the header says

    /// The one line naming WSJT-X's state: its mode, dial, Tx, DX call and
    /// which radio arrangement is in force — or why there is none.
    nonisolated static func headerText(status: WSJTXStatus?, phase: DigitalLink.Phase,
                                       path: DigitalLink.RadioPath) -> String {
        switch phase {
        case .off, .failed: return "WSJT-X — not linked"
        case .listening: return "WSJT-X — listening, nothing heard yet"
        case .lost: return "WSJT-X — no heartbeat for \(Int(DigitalLink.silenceLimit)) s"
        case .linked: break
        }
        var parts: [String] = []
        if let status {
            parts.append("WSJT-X  \(status.mode)  \(mhz(status.dialFrequencyHz))")
            if status.transmitting {
                let message = status.txMessage.trimmingCharacters(in: .whitespaces).prefix(40)
                parts.append(message.isEmpty ? "Tx ON" : "Tx ON  \(message)")
            } else {
                parts.append(status.txEnabled ? "Tx enabled" : "Tx off")
            }
            let dx = status.dxCall.trimmingCharacters(in: .whitespaces).prefix(13)
            parts.append("DX \(dx.isEmpty ? "—" : String(dx))")
        } else {
            parts.append("WSJT-X")
        }
        parts.append(path == .ownConnection
                     ? "WSJT-X is using its own radio connection"
                     : "WSJT-X is using this app as its radio")
        return parts.joined(separator: "  ·  ")
    }

    /// The header when several WSJT-X are linked: one line each, named, with
    /// its band. Only the first can be using this app as its radio.
    nonisolated static func headerLines(_ instances: [DigitalLink.Instance], phase: DigitalLink.Phase,
                                        path: DigitalLink.RadioPath) -> [String] {
        guard instances.count > 1 else {
            return [headerText(status: instances.first?.status, phase: phase, path: path)]
        }
        return instances.enumerated().map { index, instance in
            if instance.isLost { return "\(instance.name) — no heartbeat for \(Int(DigitalLink.silenceLimit)) s" }
            guard let status = instance.status else { return "\(instance.name)  ·  nothing reported yet" }
            var parts = ["\(instance.name)  \(status.mode)  \(mhz(status.dialFrequencyHz))"]
            if let band = instance.band { parts[0] += "  \(band.rawValue)" }
            parts.append(status.transmitting ? "Tx ON" : status.txEnabled ? "Tx enabled" : "Tx off")
            let dx = status.dxCall.trimmingCharacters(in: .whitespaces).prefix(13)
            if !dx.isEmpty { parts.append("DX \(dx)") }
            if index == 0, path == .throughApp { parts.append("radio through this app") }
            return parts.joined(separator: "  ·  ")
        }
    }

    /// The contact line of each WSJT-X that has something to say. With
    /// several, each is named and the idle ones are left out — unless all are.
    nonisolated static func contactLines(_ instances: [DigitalLink.Instance]) -> [DigitalProgress.Line] {
        let lines = instances.filter { !$0.isLost }.compactMap { instance in
            DigitalProgress.line(status: instance.status, heard: instance.addressedToMe, logged: instance.loggedNote)
                .map { (name: instance.name, line: $0) }
        }
        guard instances.count > 1 else { return lines.map(\.line) }
        let busy = lines.filter { $0.line.tone != .idle }
        guard !busy.isEmpty else { return lines.isEmpty ? [] : [.init(text: "No contact in progress", tone: .idle)] }
        return busy.map { .init(text: "\($0.name): \($0.line.text)", tone: $0.line.tone) }
    }

    /// 14 074 000 → "14.074", in the C locale whatever the Mac's.
    nonisolated static func mhz(_ hz: UInt64) -> String {
        String(format: "%.3f", Double(hz) / 1_000_000)
    }

    // MARK: The contact line

    /// The contact line's colour — a repeat of what its words already say.
    static func color(_ tone: DigitalProgress.Tone) -> Color {
        switch tone {
        case .idle: .secondary
        case .receiving: .primary
        case .transmitting: .red
        case .logged: .green
        case .warning: .orange
        }
    }

    // MARK: A row

    /// One decode as the list prints it: `1852` on the minute, `1852:15` off
    /// it; the report signed and two digits wide.
    nonisolated static func row(_ entry: DecodeEntry)
        -> (utc: String, db: String, df: String, call: String, grid: String, message: String) {
        let utc = DigitalProgress.utc(entry.decode.timeMs)
        return (utc, String(format: "%+03d", Int(entry.decode.snr)), "\(entry.decode.deltaFrequency)",
                entry.call, entry.grid ?? "", entry.decode.message)
    }

    /// The needed station put forward, and how many more wait behind it:
    /// "NEEDED  W1AW/5TX  new state TX  -12 dB  1852:15  (+1 more)".
    nonisolated static func neededText(_ needed: [DigitalLink.NeededCaller]) -> String? {
        guard let first = needed.first else { return nil }
        var parts = ["NEEDED", first.call, first.need ?? "new mult"]
        if let band = first.band { parts.append(band.rawValue) }
        parts += [String(format: "%+03d dB", Int(first.snr)),
                     DigitalProgress.utc(first.timeMs)]
        if needed.count > 1 { parts.append("(+\(needed.count - 1) more)") }
        return parts.joined(separator: "  ")
    }

    /// The T/R period alternate rows are shaded by. FT4's 7.5 s cannot be
    /// said in WSJT-X's whole seconds, so FT8 and FT4 are known by name.
    nonisolated static func periodMs(status: WSJTXStatus?) -> UInt32 {
        switch status?.mode.uppercased() {
        case "FT8": return 15_000
        case "FT4": return 7_500
        default:
            guard let seconds = status?.trPeriod, (1...3600).contains(seconds) else { return 15_000 }
            return seconds * 1000
        }
    }

    // MARK: The dupe test the colours use

    /// The decode list's grey: the entry row's own DUPE test
    /// (`EntryState.isDupe`) — the probe's key under the contest's dupe rule
    /// against the log's — with the log's keys built once per log change
    /// rather than once per decode.
    static func dupeTest(document: LogDocument,
                         contest: @escaping () -> ContestDefinition?) -> (QSO) -> Bool {
        final class Memo {
            var generation = -1
            var contestID = ""
            var keys: Set<DupeChecker.RuleKey> = []
        }
        let memo = Memo()
        // Weak, as `DigitalLink.Sink` holds the document: the window owns it.
        return { [weak document] probe in
            guard let document, let contest = contest() else { return false }
            if memo.generation != document.generation || memo.contestID != contest.id {
                memo.keys = Set(document.log.qsos.map { DupeChecker.key($0, rule: contest.dupe) })
                memo.generation = document.generation
                memo.contestID = contest.id
            }
            return EntryState.isDupe(probe, rule: contest.dupe, logged: memo.keys)
        }
    }

    // MARK: The panel

    /// Whether a log window is showing: on screen, not miniaturised, and —
    /// in a tab group — the selected tab (asked directly, as the band map
    /// bolt does, since a deselected tab can still report itself visible).
    @MainActor
    static func isShowing(_ window: NSWindow) -> Bool {
        guard window.isVisible, !window.isMiniaturized else { return false }
        guard let group = window.tabGroup, group.windows.count > 1 else { return true }
        return group.selectedWindow === window
    }

    @MainActor
    static func make(link: DigitalLink, near host: NSWindow, frame saved: NSRect?) -> NSPanel {
        let panel = NSPanel(
            contentRect: NSRect(origin: .zero, size: defaultSize),
            styleMask: [.titled, .closable, .resizable, .utilityWindow],
            backing: .buffered,
            defer: false
        )
        panel.title = title
        panel.isReleasedWhenClosed = false
        // The cursor stays in the entry row: the list is driven by chords
        // from the log window, and a double-click answers without taking
        // the keyboard (design: "The panel never takes the keyboard").
        panel.becomesKeyOnlyIfNeeded = true
        // Read while WSJT-X's window is in front, and while typing in the log
        // window it sits over: it outlives the app's own deactivation and
        // floats above ordinary windows, this app's and other programs'.
        // It still goes with its log window (a deselected tab, a minimised
        // window: `DecodeListOwnership`), and ⇧⌘F puts it away.
        panel.hidesOnDeactivate = false
        panel.level = .floating
        panel.contentMinSize = NSSize(width: 420, height: 200)
        panel.contentView = NSHostingView(rootView: DecodeListView(link: link))
        let screen = (host.screen ?? NSScreen.main)?.visibleFrame
            ?? NSRect(x: 0, y: 0, width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        panel.setFrame(
            BandMapPanel.initialFrame(saved: saved, host: host.frame, screen: screen, size: defaultSize),
            display: false
        )
        return panel
    }
}

/// The panel's frame remembered on every move and resize, its close button
/// reported — not fired by `invalidate()` and a programmatic close, which is
/// the window going away — and whether its log window is showing, so the
/// list goes with a deselected tab or a miniaturised window, as the band map
/// does (`DecodeListOwnership.windowVisibilityChanged`).
@MainActor
final class DecodeListPanelTracker {
    private var observers: [any NSObjectProtocol] = []

    init(panel: NSPanel, host: NSWindow,
         onFrameChanged: @escaping @MainActor (NSRect) -> Void,
         onClosedByOperator: @escaping @MainActor () -> Void,
         onHostShowingChanged: @escaping @MainActor (Bool) -> Void) {
        let visibility: [Notification.Name] = [
            NSWindow.didBecomeMainNotification, NSWindow.didResignMainNotification,
            NSWindow.didMiniaturizeNotification, NSWindow.didDeminiaturizeNotification,
            NSWindow.didChangeOcclusionStateNotification,
        ]
        for name in visibility {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: host, queue: nil) {
                [weak host] _ in
                MainActor.assumeIsolated {
                    guard let host else { return }
                    onHostShowingChanged(DecodeListPanel.isShowing(host))
                }
            })
        }
        for name in [NSWindow.didMoveNotification, NSWindow.didResizeNotification] {
            observers.append(NotificationCenter.default.addObserver(forName: name, object: panel, queue: nil) {
                [weak panel] _ in
                MainActor.assumeIsolated {
                    guard let panel else { return }
                    onFrameChanged(panel.frame)
                }
            })
        }
        observers.append(NotificationCenter.default.addObserver(
            forName: NSWindow.willCloseNotification, object: panel, queue: nil
        ) { _ in
            MainActor.assumeIsolated { onClosedByOperator() }
        })
    }

    func invalidate() {
        for observer in observers { NotificationCenter.default.removeObserver(observer) }
        observers.removeAll()
    }
}

// MARK: - The list

struct DecodeListView: View {
    let link: DigitalLink
    @State private var ownership = DecodeListOwnership.shared
    @State private var showSetup = false

    private static let utcWidth: CGFloat = 62
    private static let dbWidth: CGFloat = 34
    private static let dfWidth: CGFloat = 42
    private static let callWidth: CGFloat = 92
    private static let gridWidth: CGFloat = 44
    private static let bandWidth: CGFloat = 40

    /// The band column shows only when there is more than one to tell apart.
    private var showsBand: Bool { link.instances.count > 1 }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            contactLine
            neededLine
            // Which log WSJT-X's contacts go to — a line of its own, under the
            // header, so the destination is never a guess.
            Text(ownership.loggingLine)
                .font(.caption)
                .foregroundStyle(.secondary)
                .lineLimit(1)
                .truncationMode(.middle)
                .help(ownership.loggingLine)
            notes
            pinnedUnlogged
            Divider()
            columnTitles
            list
        }
        .padding(8)
        .frame(minWidth: 420, minHeight: 200, alignment: .topLeading)
        .onAppear { openSetupIfAsked() }
        .onChange(of: ownership.setupPending) { openSetupIfAsked() }
    }

    private func openSetupIfAsked() {
        guard ownership.setupPending else { return }
        ownership.setupShown()
        showSetup = true
    }

    private var header: some View {
        let lines = DecodeListPanel.headerLines(link.instances, phase: link.phase, path: link.radioPath)
        return HStack(alignment: .top, spacing: 6) {
            VStack(alignment: .leading, spacing: 1) {
                ForEach(Array(lines.enumerated()), id: \.offset) { _, text in
                    Text(text)
                        .font(.callout.monospaced())
                        .lineLimit(1)
                        .truncationMode(.tail)
                        .help(text)
                }
            }
            Spacer(minLength: 4)
            Button {
                showSetup.toggle()
            } label: {
                Image(systemName: "gearshape")
            }
            .buttonStyle(.borderless)
            .help("WSJT-X link setup — also Help › WSJT-X Link Setup…")
            .popover(isPresented: $showSetup, arrowEdge: .bottom) {
                DigitalLinkPane(link: link, ownership: ownership)
            }
        }
    }

    /// Where the contact WSJT-X is making stands (`DigitalProgress`): who is
    /// being worked, what is being or was last sent, what they last sent
    /// back, and that it was logged. Said in words; the colour only repeats
    /// it.
    @ViewBuilder private var contactLine: some View {
        if link.phase == .linked {
            ForEach(Array(DecodeListPanel.contactLines(link.instances).enumerated()), id: \.offset) { _, line in
                Text(line.text)
                    .font(.callout.monospaced().weight(.semibold))
                    .foregroundStyle(DecodeListPanel.color(line.tone))
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .help(line.text)
                    .accessibilityLabel("Contact: \(line.text)")
            }
        }
    }

    /// A station the log needs is calling CQ: who, what for, and the one
    /// press that answers. Nothing is sent until it is pressed.
    @ViewBuilder private var neededLine: some View {
        if let text = DecodeListPanel.neededText(link.needed) {
            HStack(spacing: 6) {
                Text(text)
                    .font(.callout.monospaced().weight(.semibold))
                    .foregroundStyle(SpotStatus.neededMultiplier.color)
                    .lineLimit(1)
                    .truncationMode(.tail)
                Spacer(minLength: 4)
                Button("Answer ⌥⌘↩") { link.answerNeeded() }
                    .controlSize(.small)
                    // One click even while WSJT-X is the program in front.
                    .allowsWindowActivationEvents(true)
                    .help("WSJT-X answers this CQ, dropping any contact in progress. "
                          + "⌥⌘Return from the log window does the same")
            }
            .help(link.needed.map { "\($0.call) — \($0.need ?? "new mult")\($0.band.map { ", \($0.rawValue)" } ?? "")" }.joined(separator: "\n"))
        }
    }

    /// The link's own words, as given: why it failed, what the open log will
    /// make of an FT8 contact, why a radio request was not carried out.
    @ViewBuilder private var notes: some View {
        if case .failed(let why) = link.phase {
            noteLine(why)
        }
        if let notice = link.notice {
            noteLine(notice)
        }
        let sharing = link.sharingNote
        if let sharing {
            noteLine(sharing)
        }
        if let note = link.radioNote, note != sharing {
            noteLine(note)
        }
        if let failed = link.startNote {
            noteLine(failed)
        }
        if let missing = link.unheardNote {
            noteLine(missing)
        }
        if !link.ignoredInstances.isEmpty {
            noteLine("More than \(DigitalLink.instanceLimit) WSJT-X are sending to this port; the rest are ignored")
                .help(link.ignoredInstances.sorted().joined(separator: ", "))
        }
    }

    private func noteLine(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.orange)
            .lineLimit(2)
            .help(text)
    }

    private var columnTitles: some View {
        HStack(spacing: 6) {
            Text("UTC").frame(width: Self.utcWidth, alignment: .leading)
            Text("dB").frame(width: Self.dbWidth, alignment: .trailing)
            Text("DF").frame(width: Self.dfWidth, alignment: .trailing)
            if showsBand { Text("Band").frame(width: Self.bandWidth, alignment: .leading) }
            Text("Call").frame(width: Self.callWidth, alignment: .leading)
            Text("Grid").frame(width: Self.gridWidth, alignment: .leading)
            Text("Message")
        }
        .font(.caption.monospaced())
        .foregroundStyle(.secondary)
    }

    private var list: some View {
        // Each WSJT-X's own: one may be on FT4 while another is on FT8.
        let periods = Dictionary(link.instances.map { ($0.id, DecodeListPanel.periodMs(status: $0.status)) },
                                 uniquingKeysWith: { first, _ in first })
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(link.list.entries) { entry in
                        rowView(entry, shaded: link.list.isAlternatePeriod(entry, periodMs: periods[entry.source] ?? 15_000))
                            .id(entry.id)
                    }
                    if link.list.entries.isEmpty, link.phase == .linked {
                        Text("No one calling CQ yet")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 4)
                    }
                }
            }
            .onChange(of: link.list.selectedID) { _, id in
                guard let id else { return }
                proxy.scrollTo(id)
            }
        }
    }

    private func rowView(_ entry: DecodeEntry, shaded: Bool) -> some View {
        let row = DecodeListPanel.row(entry)
        let selected = entry.id == link.list.selectedID
        return HStack(spacing: 6) {
            Text(row.utc).frame(width: Self.utcWidth, alignment: .leading)
            Text(row.db).frame(width: Self.dbWidth, alignment: .trailing)
            Text(row.df).frame(width: Self.dfWidth, alignment: .trailing)
            if showsBand { Text(entry.band?.rawValue ?? "").frame(width: Self.bandWidth, alignment: .leading) }
            Text(row.call).frame(width: Self.callWidth, alignment: .leading)
            Text(row.grid).frame(width: Self.gridWidth, alignment: .leading)
            Text(row.message).lineLimit(1)
            Spacer(minLength: 4)
            switch entry.status {
            case .worked: Text("worked").foregroundStyle(.secondary)
            case .neededMultiplier: Text(entry.need ?? "new mult")
            case .unworked: EmptyView()
            }
        }
        .font(.callout.monospaced())
        .foregroundStyle(entry.status.color)
        .padding(.vertical, 1)
        .padding(.horizontal, 2)
        .background(
            selected ? Color.accentColor.opacity(0.28)
                : (shaded ? Color.primary.opacity(0.06) : Color.clear)
        )
        .contentShape(Rectangle())
        // A double-click answers, like ⇧⌘Return — without taking the keyboard.
        .onTapGesture(count: 2) { link.answer(entry.id) }
        .help("Double-click or ⇧⌘Return to answer \(row.call)")
    }

    /// Contacts WSJT-X logged that are in no log here: pinned above the list,
    /// outside its scroll, newest first — never scrolled away. Only the call
    /// and the reason are kept; the full contact is in WSJT-X's own log.
    @ViewBuilder private var pinnedUnlogged: some View {
        if !link.unlogged.isEmpty {
            let pinned = DecodeListOwnership.pinnedUnlogged(link.unlogged, limit: Self.unloggedShown)
            VStack(alignment: .leading, spacing: 1) {
                Text("Logged by WSJT-X, not in a log here — the full contact is in WSJT-X's log")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                ForEach(pinned.shown) { item in
                    Text("\(item.call) — \(item.reason)")
                        .font(.caption.monospaced())
                        .foregroundStyle(.orange)
                        .lineLimit(1)
                        .help(item.reason)
                }
                if pinned.more > 0 {
                    Text("and \(pinned.more) more")
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .help(link.unlogged.reversed().dropFirst(Self.unloggedShown)
                            .map { "\($0.call) — \($0.reason)" }.joined(separator: "\n"))
                }
            }
        }
    }

    private static let unloggedShown = 3
}
