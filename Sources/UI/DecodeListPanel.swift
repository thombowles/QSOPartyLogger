import AppKit
import SwiftUI

/// The decode list: FT8 and FT4 through WSJT-X (design 2026-12-06, "What the
/// operator sees"). Stations WSJT-X has decoded calling CQ, newest period on
/// top, coloured by what the open log would make of the contact — answered
/// with ⇧⌘Return from the log window, which keeps the keyboard throughout.
///
/// A panel beside the log window, built like the band map's: an `NSPanel`
/// that becomes key only if it must, at the log window's level, its frame and
/// shown-state remembered. Everything it shows is `DigitalLink`'s state, read
/// as given — the panel never words a note of its own over the link's.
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

    /// 14 074 000 → "14.074", in the C locale whatever the Mac's.
    nonisolated static func mhz(_ hz: UInt64) -> String {
        String(format: "%.3f", Double(hz) / 1_000_000)
    }

    // MARK: A row

    /// One decode as the list prints it: `1852` on the minute, `1852:15` off
    /// it; the report signed and two digits wide.
    nonisolated static func row(_ entry: DecodeEntry)
        -> (utc: String, db: String, df: String, call: String, grid: String, message: String) {
        let seconds = Int(entry.decode.timeMs / 1000) % 86_400
        var utc = String(format: "%02d%02d", seconds / 3600, (seconds / 60) % 60)
        if seconds % 60 != 0 { utc += String(format: ":%02d", seconds % 60) }
        return (utc, String(format: "%+03d", Int(entry.decode.snr)), "\(entry.decode.deltaFrequency)",
                entry.call, entry.grid ?? "", entry.decode.message)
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
        return { probe in
            guard let contest = contest() else { return false }
            if memo.generation != document.generation || memo.contestID != contest.id {
                memo.keys = Set(document.log.qsos.map { DupeChecker.key($0, rule: contest.dupe) })
                memo.generation = document.generation
                memo.contestID = contest.id
            }
            return EntryState.isDupe(probe, rule: contest.dupe, logged: memo.keys)
        }
    }

    // MARK: The panel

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
        // Read while WSJT-X's window is in front — so it outlives the app's
        // own deactivation, at the log window's level, like the band map.
        panel.hidesOnDeactivate = false
        panel.level = .normal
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

/// The panel's frame remembered on every move and resize, and its close
/// button reported — not fired by `invalidate()` and a programmatic close,
/// which is the window going away.
@MainActor
final class DecodeListPanelTracker {
    private var observers: [any NSObjectProtocol] = []

    init(panel: NSPanel, onFrameChanged: @escaping @MainActor (NSRect) -> Void,
         onClosedByOperator: @escaping @MainActor () -> Void) {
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

/// Which log window the one decode list belongs to, and so where WSJT-X's
/// contacts are logged (design: "The log window that shows the panel is the
/// one contacts are logged to; showing it from another tab moves it there").
///
/// **The ownership rule, enforced here.** `DigitalLink.Sink` holds its
/// window's `LogDocument` strongly, so the link must never keep a sink for a
/// window whose list is not showing:
///
/// - `take` — a window shows the list: the link starts (idempotent) and
///   logs into that window; a window that had it hides its panel.
/// - `letGo` — the owner hides its list (⇧⌘F, the panel's close button):
///   `attach(nil)`.
/// - `windowClosed` — every log window going away (window close, tab close,
///   document close) calls it: `letGo` first, and the last window out stops
///   the link.
/// - `stopLink` — the Setup pane's Disconnect, the last window, app quit.
///
/// One for the app, like the link. Built by the first log window to appear;
/// it touches neither `AppSettings.shared` nor `DigitalLink.shared` until a
/// window actually shows the list.
@MainActor
@Observable
final class DecodeListOwnership {

    static let shared = DecodeListOwnership()

    /// What the ownership may ask of a log window.
    struct Hooks {
        /// Another window took the list: take this window's panel off screen.
        let hidePanel: @MainActor () -> Void
        /// Show the list in this window (⇧⌘F's show path), which takes it.
        let showPanel: @MainActor () -> Void
        /// Whether this is the log window the operator is in.
        let isFrontmost: @MainActor () -> Bool
    }

    @ObservationIgnored private let link: @MainActor () -> DigitalLink
    @ObservationIgnored private var windows: [UUID: Hooks] = [:]
    /// Opening order, so "the frontmost, else the newest" is deterministic.
    @ObservationIgnored private var order: [UUID] = []
    @ObservationIgnored private var lastOwner: UUID?
    @ObservationIgnored private var terminationObserver: (any NSObjectProtocol)?

    /// The window whose log the link writes to; nil when none.
    private(set) var owner: UUID?
    /// Whether this app run started the link and has not stopped it.
    private(set) var linkInUse = false
    /// Setup asked for from the menu, waiting for the owner's panel to open it.
    private(set) var setupPending = false

    init(link: @escaping @MainActor () -> DigitalLink = { DigitalLink.shared }) {
        self.link = link
    }

    func windowOpened(_ id: UUID, hooks: Hooks) {
        if windows[id] == nil { order.append(id) }
        windows[id] = hooks
    }

    func take(_ id: UUID, config: DigitalLink.Config, sink: DigitalLink.Sink?) {
        if let previous = owner, previous != id {
            owner = nil
            windows[previous]?.hidePanel()
        }
        owner = id
        lastOwner = id
        let link = link()
        link.start(config)
        linkInUse = true
        link.attach(sink)
        observeTermination()
    }

    func letGo(_ id: UUID) {
        guard owner == id else { return }
        owner = nil
        if linkInUse { link().attach(nil) }
    }

    func windowClosed(_ id: UUID) {
        letGo(id)
        windows[id] = nil
        order.removeAll { $0 == id }
        if lastOwner == id { lastOwner = nil }
        if windows.isEmpty { stopLink() }
    }

    /// Let go of WSJT-X: no log attached, listeners closed, the key released,
    /// its configuration put back (`DigitalLink.stop`).
    func stopLink() {
        owner = nil
        guard linkInUse else { return }
        let link = link()
        link.attach(nil)
        link.stop()
        linkInUse = false
    }

    /// The Setup pane's Connect: the list shown again in the window that
    /// last had it, else the one in front.
    func connect() {
        guard let target = lastOwner ?? frontmost() else { return }
        windows[target]?.showPanel()
    }

    /// Esc, wherever the key gate takes the transmitter down: WSJT-X's own
    /// transmission too (`HaltTx`, and the key if the app holds it).
    func haltTransmitIfLinked() {
        guard linkInUse else { return }
        let link = link()
        if link.phase == .linked { link.haltTransmit() }
    }

    /// A typed `FT8` / `FT4` that the log accepted switches WSJT-X too.
    func setMode(_ rawMode: String) {
        guard linkInUse else { return }
        link().setMode(rawMode)
    }

    /// The Setup pane's settings changed: a running link restarts with them.
    func configChanged(_ config: DigitalLink.Config) {
        guard linkInUse else { return }
        link().start(config)
    }

    /// Help › WSJT-X Link Setup…: open Setup on the list, showing the list
    /// in the frontmost log window first when none is showing.
    func requestSetup() {
        if owner == nil, let target = frontmost() {
            windows[target]?.showPanel()
        }
        setupPending = true
    }

    /// The panel has opened Setup.
    func setupShown() {
        setupPending = false
    }

    private func frontmost() -> UUID? {
        order.first { windows[$0]?.isFrontmost() == true } ?? order.last
    }

    /// App quit is a let-go too: WSJT-X is switched back and, if this app
    /// launched it, closed.
    private func observeTermination() {
        guard terminationObserver == nil else { return }
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.stopLink() }
        }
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

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            header
            notes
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
        let text = DecodeListPanel.headerText(status: link.status, phase: link.phase, path: link.radioPath)
        return HStack(spacing: 6) {
            Text(text)
                .font(.callout.monospaced())
                .lineLimit(1)
                .truncationMode(.tail)
                .help(text)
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

    /// The link's own words, as given: why it failed, what the open log will
    /// make of an FT8 contact, why a radio request was not carried out.
    @ViewBuilder private var notes: some View {
        if case .failed(let why) = link.phase {
            noteLine(why)
        }
        if let notice = link.notice {
            noteLine(notice)
        }
        if let note = link.radioNote {
            noteLine(note)
        }
        if !link.ignoredInstances.isEmpty {
            noteLine("Another WSJT-X is sending to this port; only the first one heard is linked")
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
            Text("Call").frame(width: Self.callWidth, alignment: .leading)
            Text("Grid").frame(width: Self.gridWidth, alignment: .leading)
            Text("Message")
        }
        .font(.caption.monospaced())
        .foregroundStyle(.secondary)
    }

    private var list: some View {
        let period = DecodeListPanel.periodMs(status: link.status)
        return ScrollViewReader { proxy in
            ScrollView {
                LazyVStack(alignment: .leading, spacing: 0) {
                    ForEach(link.list.entries) { entry in
                        rowView(entry, shaded: link.list.isAlternatePeriod(entry, periodMs: period))
                            .id(entry.id)
                    }
                    if link.list.entries.isEmpty, link.phase == .linked {
                        Text("No one calling CQ yet")
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .padding(.vertical, 4)
                    }
                    if !link.unlogged.isEmpty {
                        unloggedRows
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
            Text(row.call).frame(width: Self.callWidth, alignment: .leading)
            Text(row.grid).frame(width: Self.gridWidth, alignment: .leading)
            Text(row.message).lineLimit(1)
            Spacer(minLength: 4)
            switch entry.status {
            case .worked: Text("worked").foregroundStyle(.secondary)
            case .neededMultiplier: Text("new mult")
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

    private var unloggedRows: some View {
        VStack(alignment: .leading, spacing: 2) {
            Divider().padding(.vertical, 2)
            Text("Logged by WSJT-X, not in a log here")
                .font(.caption)
                .foregroundStyle(.secondary)
            ForEach(link.unlogged) { item in
                Text("\(item.call) — \(item.reason)")
                    .font(.caption.monospaced())
                    .foregroundStyle(.orange)
                    .help(item.reason)
            }
        }
    }
}
