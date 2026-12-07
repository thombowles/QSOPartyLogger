import AppKit
import Foundation
import Observation
import os

/// Which log window the one WSJT-X link logs into, whether that window's
/// decode list is on screen, and when the link is let go (design 2026-12-06,
/// fix round 1 of the decode list).
///
/// The rules, all enforced here:
///
/// - **A window takes the list** (⇧⌘F, or Connect): the link starts and
///   logs into that window's document; a window that had it hides its panel.
///   That is the only way ownership moves.
/// - **Hiding the list never stops logging.** ⇧⌘F and the panel's close
///   button only take the panel off screen; contacts keep going into the
///   owning window's log, as N1MM logs WSJT-X's contacts whether or not its
///   decode list window is showing.
/// - **The panel is on screen exactly when it is wanted and its owning window
///   is showing** — a deselected tab or a miniaturised window takes it away,
///   as the band map goes with its window. No list is ever on screen over a
///   window that does not own it.
/// - **The owning window going away stops the link.** A link with no log
///   behind it must not keep running unseen, and must never append to a
///   closed document (`DigitalLink.Sink` holds the document weakly, so it
///   cannot keep one alive either). So every way a log window goes away
///   (window, tab, document) calls `windowClosed`, which for the owner is
///   `stopLink`. The last window out, Disconnect and app quit stop it too;
///   app quit also brings the link's radio down (`applicationWillTerminate`).
/// - **The link starts only when the operator asks** — ⇧⌘F or Connect, never
///   a window opening (ruling R12). Opening Setup never starts it either, so
///   a port can be changed first. Disconnect hides the list as it lets go
///   (ruling R14), so ⇧⌘F stays a plain show/hide toggle.
///
/// One for the app, like the link. Built by the first log window to appear;
/// it touches neither `AppSettings.shared` nor `DigitalLink.shared` until a
/// window actually takes the list.
@MainActor
@Observable
final class DecodeListOwnership {

    static let shared = DecodeListOwnership()

    /// What the ownership may ask of a log window.
    struct Hooks {
        /// Build this window's panel if it has none. Starts nothing.
        let preparePanel: @MainActor () -> Void
        /// This window's panel on screen, or off it.
        let panelOnScreen: @MainActor (Bool) -> Void
        /// ⇧⌘F's show path in this window — builds its sink and calls `take`.
        let showList: @MainActor () -> Void
        /// Whether this is the log window the operator is in.
        let isFrontmost: @MainActor () -> Bool
        /// The window's title — the log's name as the operator sees it.
        let title: @MainActor () -> String
    }

    @ObservationIgnored private let link: @MainActor () -> DigitalLink
    @ObservationIgnored private var windows: [UUID: Hooks] = [:]
    /// Whether each window is showing (its tab selected, not miniaturised).
    @ObservationIgnored private var showing: [UUID: Bool] = [:]
    /// Opening order, so "the frontmost, else the newest" is deterministic.
    @ObservationIgnored private var order: [UUID] = []
    @ObservationIgnored private var contestName: (() -> String)?
    @ObservationIgnored private var terminationObserver: (any NSObjectProtocol)?

    /// The window that holds the list: its log is the link's while the link
    /// runs. Kept across Disconnect, so its panel can still offer Connect.
    private(set) var owner: UUID?
    /// Whether this app run started the link and has not stopped it.
    private(set) var linkInUse = false
    /// Whether the operator wants the list up (⇧⌘F, the close button).
    private(set) var listWanted = false
    /// Setup asked for from the menu, waiting for the owner's panel to open it.
    private(set) var setupPending = false

    init(link: @escaping @MainActor () -> DigitalLink = { DigitalLink.shared }) {
        self.link = link
    }

    // MARK: Windows

    func windowOpened(_ id: UUID, hooks: Hooks) {
        if windows[id] == nil { order.append(id) }
        windows[id] = hooks
        if showing[id] == nil { showing[id] = true }
    }

    /// The window's tab was selected or deselected, or it was miniaturised or
    /// restored. Its panel follows; nothing is detached.
    func windowVisibilityChanged(_ id: UUID, showing isShowing: Bool) {
        guard windows[id] != nil else { return }
        showing[id] = isShowing
        if owner == id {
            Self.log("owner window \(Self.short(id)) is \(isShowing ? "showing" : "not showing"); the list follows")
            applyPanel()
        }
    }

    func windowClosed(_ id: UUID) {
        if owner == id {
            Self.log("owner window \(Self.short(id)) closed")
            stopLink(because: "owner window closed")
            owner = nil
            contestName = nil
        }
        windows[id] = nil
        showing[id] = nil
        order.removeAll { $0 == id }
        if windows.isEmpty { stopLink(because: "last log window closed") }
    }

    private nonisolated static func short(_ id: UUID) -> String { String(id.uuidString.prefix(8)) }

    private nonisolated static func log(_ message: String) {
        DigitalLink.digitalLog.notice("\(message, privacy: .public)")
    }

    // MARK: The list

    /// ⇧⌘F in this window, or Connect: the link starts and logs here.
    func take(_ id: UUID, config: DigitalLink.Config, sink: DigitalLink.Sink?) {
        if let previous = owner, previous != id {
            windows[previous]?.panelOnScreen(false)
            Self.log("list moved from window \(Self.short(previous)) to window \(Self.short(id))")
        } else if owner == nil {
            Self.log("list taken by window \(Self.short(id))")
        }
        owner = id
        contestName = sink?.contestName
        listWanted = true
        windows[id]?.preparePanel()
        let link = link()
        link.start(config)
        linkInUse = true
        link.attach(sink)
        applyPanel()
        observeTermination()
        Self.log("list shown in window \(Self.short(id)); contacts log there")
    }

    /// ⇧⌘F in a window: in the window whose list is on screen it hides the
    /// list — the logging stays; in any other case it shows the list there
    /// (the window's `showList`, which takes it and starts the link) — after
    /// a Disconnect too, which hid the list (ruling R14).
    func toggleList(_ id: UUID) {
        if owner == id, panelOnScreen {
            hideList(id)
        } else {
            windows[id]?.showList()
        }
    }

    /// ⇧⌘F or the close button in the owning window: the panel goes, the
    /// logging stays.
    func hideList(_ id: UUID) {
        guard owner == id else { return }
        listWanted = false
        applyPanel()
        Self.log("list hidden in window \(Self.short(id)); logging continues")
    }

    /// Whether the owner's panel should be on screen right now.
    var panelOnScreen: Bool {
        guard let owner else { return false }
        return listWanted && (showing[owner] ?? true)
    }

    private func applyPanel() {
        guard let owner else { return }
        windows[owner]?.panelOnScreen(panelOnScreen)
    }

    // MARK: The link

    /// Let go of WSJT-X: no log attached, listeners closed, the key released,
    /// its configuration put back (`DigitalLink.stop`). The panel is left as
    /// it is; the operator's Disconnect (`disconnect`) also hides it.
    /// `reason` is for the log only.
    func stopLink(because reason: String = "not given") {
        guard linkInUse else { return }
        let link = link()
        link.attach(nil)
        link.stop(because: reason)
        linkInUse = false
    }

    /// Disconnect — the Setup pane's button, or Help › Disconnect WSJT-X: the
    /// link let go and the list hidden with it (ruling R14), so the next ⇧⌘F
    /// shows the list and connects again. The window keeps the list, so Setup
    /// and Connect still open on it. Harmless with nothing linked.
    func disconnect() {
        Self.log("disconnect asked")
        stopLink(because: "disconnect")
        listWanted = false
        applyPanel()
    }

    /// The Setup pane's Connect: the list taken again in the window that
    /// holds it, else the one in front.
    func connect() {
        guard let target = owner ?? frontmost() else { return }
        windows[target]?.showList()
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
        Self.log("settings changed while linked; link told the new settings")
    }

    // MARK: Setup

    /// Help › WSJT-X Link Setup…: open Setup on the list. With no list held,
    /// the frontmost log window's panel is put up for it — without starting
    /// the link, so a port can be changed before Connect. With no log window
    /// at all, nothing is left pending.
    func requestSetup() {
        if owner == nil {
            guard let target = frontmost() else { return }
            owner = target
            windows[target]?.preparePanel()
        }
        listWanted = true
        applyPanel()
        setupPending = true
    }

    /// The panel has opened Setup.
    func setupShown() {
        setupPending = false
    }

    // MARK: What the panel says about its log

    /// "Logging to KSQP 2026 — Kansas QSO Party", from the owner's window
    /// title and contest; or that nothing is being logged.
    var loggingLine: String {
        let title = owner.flatMap { windows[$0]?.title() }
        return Self.loggingLine(title: title, contestName: contestName?(), linked: linkInUse)
    }

    nonisolated static func loggingLine(title: String?, contestName: String?, linked: Bool) -> String {
        guard linked else { return "Not linked — WSJT-X's contacts are not being logged here" }
        let title = (title ?? "").trimmingCharacters(in: .whitespaces)
        let contest = (contestName ?? "").trimmingCharacters(in: .whitespaces)
        let name = title.isEmpty ? "this window's log" : title
        guard !contest.isEmpty, contest != title else { return "Logging to \(name)" }
        return "Logging to \(name) — \(contest)"
    }

    /// The not-logged contacts as pinned above the list: newest first, at most
    /// `limit`, and how many more there are.
    nonisolated static func pinnedUnlogged(_ items: [DigitalLink.Unlogged], limit: Int)
        -> (shown: [DigitalLink.Unlogged], more: Int) {
        let newestFirst = Array(items.reversed())
        let shown = Array(newestFirst.prefix(max(0, limit)))
        return (shown, newestFirst.count - shown.count)
    }

    // MARK: The sink's contest, lowered once

    /// The sink's contest: a standalone contest as it is, a party lowered once
    /// per party id rather than once per probe — the colours ask for it for
    /// every decode on every log change.
    static func contestSource(
        party: @escaping () -> PartyDefinition?,
        standalone: @escaping () -> ContestDefinition?,
        lower: @escaping (PartyDefinition) -> ContestDefinition = { PartyLowering.lowered($0) }
    ) -> () -> ContestDefinition? {
        final class Memo {
            var partyID: String?
            var contest: ContestDefinition?
        }
        let memo = Memo()
        return {
            if let contest = standalone() { return contest }
            guard let party = party() else { return nil }
            if memo.partyID != party.id {
                memo.contest = lower(party)
                memo.partyID = party.id
            }
            return memo.contest
        }
    }

    // MARK: Helpers

    private func frontmost() -> UUID? {
        order.first { windows[$0]?.isFrontmost() == true } ?? order.last
    }

    /// App quit is a let-go too (`applicationWillTerminate`).
    private func observeTermination() {
        guard terminationObserver == nil else { return }
        terminationObserver = NotificationCenter.default.addObserver(
            forName: NSApplication.willTerminateNotification, object: nil, queue: nil
        ) { [weak self] _ in
            MainActor.assumeIsolated { self?.applicationWillTerminate() }
        }
    }

    /// App quit: WSJT-X is switched back and, if this app launched it, closed;
    /// and — when this run used the link — the link's radio is brought down
    /// here, before the process exits. The unkey `stopLink` sends is a queued
    /// write on the radio's transport; `RadioController.disconnect` closes
    /// that transport, and the close runs behind what is queued
    /// (`SerialPort.close` is on the same serial queue as its writes), so the
    /// unkey has been written to the port rather than dying with the process.
    /// Not proven: that the bytes leave the Mac — the port is non-blocking,
    /// and closing one discards output the kernel still holds. See the spec's
    /// "As built" and the bench list. The radio is the one the link
    /// holds, never a fresh lookup: with nothing linked, nothing is built and
    /// no setting is read.
    func applicationWillTerminate() {
        let wasInUse = linkInUse
        Self.log("applicationWillTerminate: link \(wasInUse ? "in use; letting go and disconnecting the radio" : "not in use")")
        stopLink(because: "app quit")
        guard wasInUse else { return }
        link().radio.disconnect()
    }
}
