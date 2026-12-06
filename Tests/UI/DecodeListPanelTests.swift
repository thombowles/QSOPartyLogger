import AppKit
import XCTest
@testable import QSOPartyLogger

/// The decode list panel (design 2026-12-06, "What the operator sees"): what
/// its header and rows say, that it never takes the keyboard, and who owns it —
/// which log window the link logs into, and that a window going away takes
/// its log out of the link's reach.
///
/// Nothing here opens a socket or starts a program: the link is
/// `DigitalLinkHarness`'s, with every listener and the launch faked.
@MainActor
final class DecodeListPanelTests: XCTestCase {

    private let timeOff = Date(timeIntervalSince1970: 1_796_582_535)

    private func status(transmitting: Bool = false, txEnabled: Bool = false, dxCall: String = "",
                        txMessage: String = "") -> WSJTXStatus {
        WSJTXStatus(id: "WSJT-X", dialFrequencyHz: 14_074_000, mode: "FT8", dxCall: dxCall,
                    report: "", txMode: "FT8", txEnabled: txEnabled, transmitting: transmitting,
                    decoding: false, rxDF: 1500, txDF: 1500, deCall: "KE5CW", deGrid: "EM10",
                    dxGrid: "", txWatchdog: false, subMode: "", fastMode: false,
                    specialOperationMode: 0, frequencyTolerance: 0, trPeriod: 15,
                    configurationName: "Default", txMessage: txMessage)
    }

    private func entry(timeMs: UInt32, snr: Int32, message: String = "CQ K1ABC FN42") -> DecodeEntry {
        let decode = WSJTXDecode(id: "WSJT-X", isNew: true, timeMs: timeMs, snr: snr, deltaTime: 0.1,
                                 deltaFrequency: 1250, mode: "~", message: message,
                                 lowConfidence: false, offAir: false)
        let caller = DecodeList.caller(in: message)
        return DecodeEntry(id: UUID(), decode: decode, call: caller?.call ?? "", grid: caller?.grid,
                           status: .unworked)
    }

    // MARK: The header

    func testTheHeaderOfALinkThatIsOff() {
        XCTAssertEqual(DecodeListPanel.headerText(status: nil, phase: .off, path: .ownConnection),
                       "WSJT-X — not linked")
    }

    func testTheHeaderOnItsOwnConnection() {
        XCTAssertEqual(
            DecodeListPanel.headerText(status: status(), phase: .linked, path: .ownConnection),
            "WSJT-X  FT8  14.074  ·  Tx off  ·  DX —  ·  WSJT-X is using its own radio connection"
        )
    }

    func testTheHeaderWhileTransmitting() {
        let text = DecodeListPanel.headerText(status: status(transmitting: true, txEnabled: true, dxCall: "K1ABC"),
                                              phase: .linked, path: .throughApp)
        XCTAssertTrue(text.contains("Tx ON"), text)
        XCTAssertTrue(text.contains("DX K1ABC"), text)
        XCTAssertFalse(text.contains("its own radio connection"), text)
    }

    func testTheHeaderOfALostLink() {
        XCTAssertEqual(DecodeListPanel.headerText(status: status(), phase: .lost, path: .ownConnection),
                       "WSJT-X — no heartbeat for 45 s")
    }

    // MARK: A row

    func testARowOnTheMinute() {
        let row = DecodeListPanel.row(entry(timeMs: 67_920_000, snr: -7))
        XCTAssertEqual(row.utc, "1852")
        XCTAssertEqual(row.db, "-07")
        XCTAssertEqual(row.df, "1250")
        XCTAssertEqual(row.call, "K1ABC")
        XCTAssertEqual(row.grid, "FN42")
        XCTAssertEqual(row.message, "CQ K1ABC FN42")
    }

    func testARowOffTheMinuteCarriesItsSeconds() {
        XCTAssertEqual(DecodeListPanel.row(entry(timeMs: 67_935_000, snr: 2)).utc, "1852:15")
        XCTAssertEqual(DecodeListPanel.row(entry(timeMs: 67_950_000, snr: 2)).utc, "1852:30")
        XCTAssertEqual(DecodeListPanel.row(entry(timeMs: 67_965_000, snr: 2)).utc, "1852:45")
        XCTAssertEqual(DecodeListPanel.row(entry(timeMs: 67_935_000, snr: 2)).db, "+02")
    }

    func testARowWithNoGridLeavesItBlank() {
        XCTAssertEqual(DecodeListPanel.row(entry(timeMs: 0, snr: 0, message: "CQ K1ABC")).grid, "")
    }

    /// The shading's period: FT4's 7.5 s cannot be said in WSJT-X's whole
    /// seconds, so the mode decides where it can.
    func testThePeriodShadingFollowsTheMode() {
        var s = status()
        XCTAssertEqual(DecodeListPanel.periodMs(status: s), 15_000)
        s.mode = "FT4"
        XCTAssertEqual(DecodeListPanel.periodMs(status: s), 7_500)
        s.mode = "MSK144"
        s.trPeriod = 30
        XCTAssertEqual(DecodeListPanel.periodMs(status: s), 30_000)
        XCTAssertEqual(DecodeListPanel.periodMs(status: nil), 15_000)
    }

    // MARK: The panel never takes the keyboard

    private func hostWindow() -> NSWindow {
        let host = NSWindow(contentRect: NSRect(x: 100, y: 100, width: 900, height: 600),
                            styleMask: [.titled, .closable, .resizable], backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        addTeardownBlock { @MainActor in host.close() }
        return host
    }

    func testThePanelNeverTakesTheKeyboardOrTheMainWindow() {
        let h = DigitalLinkHarness()
        let panel = DecodeListPanel.make(link: h.link, near: hostWindow(), frame: nil)
        addTeardownBlock { @MainActor in panel.close() }
        XCTAssertTrue(panel.becomesKeyOnlyIfNeeded)
        XCTAssertFalse(panel.canBecomeMain)
        XCTAssertEqual(panel.level, .normal)
        XCTAssertFalse(panel.hidesOnDeactivate)
        XCTAssertFalse(panel.isReleasedWhenClosed)
    }

    func testThePanelOpensWhereItWasLast() {
        let h = DigitalLinkHarness()
        let saved = NSRect(x: 400, y: 300, width: 600, height: 380)
        let panel = DecodeListPanel.make(link: h.link, near: hostWindow(), frame: saved)
        addTeardownBlock { @MainActor in panel.close() }
        XCTAssertEqual(panel.frame, saved)
    }

    // MARK: Who owns the list

    private func potaDocument() -> LogDocument {
        let document = LogDocument()
        var log = ContestLog(partyID: "pota")
        log.station.callsign = "KE5CW"
        document.log = log
        return document
    }

    private func sink(_ document: LogDocument) throws -> DigitalLink.Sink {
        let pota = try XCTUnwrap(ContestCatalog.contest(id: "pota"))
        return DigitalLink.Sink(document: document, contest: { pota }, contestName: { pota.name },
                                multiplierKeys: { [] }, worked: { _ in false }, undoManager: { nil })
    }

    /// A window's hooks, recording what the ownership asked of it.
    private final class WindowProbe {
        var hidden = 0
        var shown = 0
        var front = false
    }

    private func register(_ ownership: DecodeListOwnership, _ id: UUID, _ probe: WindowProbe) {
        ownership.windowOpened(id, hooks: .init(
            hidePanel: { probe.hidden += 1 },
            showPanel: { probe.shown += 1 },
            isFrontmost: { probe.front }
        ))
    }

    private func logged(_ h: DigitalLinkHarness, call: String, offset: TimeInterval = 0) async {
        await h.datagram(WSJTXWire.logged(call: call, timeOff: timeOff.addingTimeInterval(offset)))
    }

    func testShowingTheListStartsTheLinkAndLogsIntoThatWindow() async throws {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID()
        let document = potaDocument()
        register(ownership, a, WindowProbe())
        ownership.take(a, config: .init(), sink: try sink(document))
        XCTAssertEqual(ownership.owner, a)
        XCTAssertEqual(h.link.phase, .listening)
        await h.datagram(WSJTXWire.heartbeat())
        await logged(h, call: "K1ABC")
        XCTAssertEqual(document.log.qsos.map(\.call), ["K1ABC"])
        h.link.stop()
    }

    /// The safety rule: the sink holds the document strongly, so the window
    /// that owns the list going away must take its log out of the link —
    /// or a contact would be appended to a closed document.
    func testClosingTheOwningWindowTakesItsLogOutOfTheLink() async throws {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID(), b = UUID()
        let document = potaDocument()
        register(ownership, a, WindowProbe())
        register(ownership, b, WindowProbe())
        ownership.take(a, config: .init(), sink: try sink(document))
        await h.datagram(WSJTXWire.heartbeat())

        ownership.windowClosed(a)
        XCTAssertNil(ownership.owner)
        XCTAssertEqual(h.link.phase, .linked, "another window is still open: the link keeps listening")
        await logged(h, call: "K1ABC")
        XCTAssertTrue(document.log.qsos.isEmpty, "nothing reaches the closed window's log")
        XCTAssertEqual(h.link.unlogged.map(\.reason), [DigitalLink.noLogReason])
        h.link.stop()
    }

    func testClosingAnotherWindowLeavesTheOwnerLogging() async throws {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID(), b = UUID()
        let document = potaDocument()
        register(ownership, a, WindowProbe())
        register(ownership, b, WindowProbe())
        ownership.take(a, config: .init(), sink: try sink(document))
        await h.datagram(WSJTXWire.heartbeat())
        ownership.windowClosed(b)
        XCTAssertEqual(ownership.owner, a)
        await logged(h, call: "K1ABC")
        XCTAssertEqual(document.log.qsos.count, 1)
        h.link.stop()
    }

    func testHidingTheListTakesTheLogOutOfTheLink() async throws {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID()
        let document = potaDocument()
        register(ownership, a, WindowProbe())
        ownership.take(a, config: .init(), sink: try sink(document))
        await h.datagram(WSJTXWire.heartbeat())
        ownership.letGo(a)
        XCTAssertNil(ownership.owner)
        await logged(h, call: "K1ABC")
        XCTAssertTrue(document.log.qsos.isEmpty)
        XCTAssertEqual(h.link.unlogged.count, 1)
        h.link.stop()
    }

    func testTheLastWindowOutStopsTheLink() {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID(), b = UUID()
        register(ownership, a, WindowProbe())
        register(ownership, b, WindowProbe())
        ownership.take(a, config: .init(), sink: nil)
        ownership.windowClosed(a)
        XCTAssertEqual(h.link.phase, .listening)
        ownership.windowClosed(b)
        XCTAssertEqual(h.link.phase, .off)
        XCTAssertFalse(ownership.linkInUse)
    }

    /// A link nobody started is not built, let alone stopped, by a window closing.
    func testAWindowClosingNeverBuildsALinkNobodyStarted() {
        var built = 0
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { built += 1; return h.link })
        let a = UUID()
        register(ownership, a, WindowProbe())
        ownership.windowClosed(a)
        ownership.haltTransmitIfLinked()
        ownership.setMode("FT8")
        ownership.configChanged(.init())
        XCTAssertEqual(built, 0)
    }

    /// "Showing it from another tab moves it there."
    func testShowingTheListInAnotherWindowMovesItThere() async throws {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID(), b = UUID()
        let first = potaDocument(), second = potaDocument()
        let probeA = WindowProbe()
        register(ownership, a, probeA)
        register(ownership, b, WindowProbe())
        ownership.take(a, config: .init(), sink: try sink(first))
        await h.datagram(WSJTXWire.heartbeat())
        ownership.take(b, config: .init(), sink: try sink(second))
        XCTAssertEqual(probeA.hidden, 1, "the first window's panel goes")
        XCTAssertEqual(ownership.owner, b)
        await logged(h, call: "K1ABC")
        XCTAssertTrue(first.log.qsos.isEmpty)
        XCTAssertEqual(second.log.qsos.map(\.call), ["K1ABC"])
        h.link.stop()
    }

    func testEscHaltsWSJTXOnlyWhileLinked() async {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID()
        register(ownership, a, WindowProbe())
        ownership.take(a, config: .init(), sink: nil)
        ownership.haltTransmitIfLinked()
        XCTAssertFalse(h.sentTypes().contains(8), "nothing heard yet: nowhere to send HaltTx")
        await h.datagram(WSJTXWire.heartbeat())
        ownership.haltTransmitIfLinked()
        XCTAssertTrue(h.sentTypes().contains(8), "HaltTx")
        h.link.stop()
    }

    func testAConfigChangeRestartsALinkInUse() {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID()
        register(ownership, a, WindowProbe())
        ownership.take(a, config: .init(), sink: nil)
        ownership.configChanged(.init(udpPort: 2238, radioPort: 52002, configuration: ""))
        XCTAssertEqual(h.udpPorts, [2237, 2238])
        h.link.stop()
    }

    /// Setup from the menu: the owner's panel opens it; with no owner, the
    /// frontmost log window shows the list first.
    func testSetupAskedForWithNoListShowsTheFrontWindowsListFirst() {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID(), b = UUID()
        let probeA = WindowProbe(), probeB = WindowProbe()
        probeB.front = true
        register(ownership, a, probeA)
        register(ownership, b, probeB)
        XCTAssertFalse(ownership.setupPending)
        ownership.requestSetup()
        XCTAssertEqual(probeA.shown, 0)
        XCTAssertEqual(probeB.shown, 1)
        XCTAssertTrue(ownership.setupPending, "the panel opens Setup when it appears")
        ownership.setupShown()
        XCTAssertFalse(ownership.setupPending)
    }

    func testSetupAskedForWithAListOpensItThere() {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID(), b = UUID()
        let probeA = WindowProbe(), probeB = WindowProbe()
        probeB.front = true
        register(ownership, a, probeA)
        register(ownership, b, probeB)
        ownership.take(a, config: .init(), sink: nil)
        ownership.requestSetup()
        XCTAssertEqual(probeA.shown, 0)
        XCTAssertEqual(probeB.shown, 0)
        XCTAssertTrue(ownership.setupPending)
        h.link.stop()
    }

    /// The Setup pane's Disconnect lets go of WSJT-X; Connect shows the list
    /// again in the window that last had it, which starts the link anew.
    func testDisconnectStopsTheLinkAndConnectShowsTheListAgain() async throws {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID(), b = UUID()
        let document = potaDocument()
        let probeA = WindowProbe(), probeB = WindowProbe()
        probeB.front = true
        register(ownership, a, probeA)
        register(ownership, b, probeB)
        ownership.take(a, config: .init(), sink: try sink(document))
        ownership.stopLink()
        XCTAssertEqual(h.link.phase, .off)
        XCTAssertNil(ownership.owner)
        XCTAssertFalse(ownership.linkInUse)
        ownership.connect()
        XCTAssertEqual(probeA.shown, 1, "the window that last had the list")
        XCTAssertEqual(probeB.shown, 0)
    }

    // MARK: Remembered

    func testWhetherTheListWasUpAndWhereAreRemembered() throws {
        let suiteName = "org.b5n.QSOPartyLogger.tests.decodeList"
        UserDefaults().removePersistentDomain(forName: suiteName)
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suiteName) }
        let scratch = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        let first = AppSettings(defaults: scratch)
        XCTAssertFalse(first.decodeListShown)
        XCTAssertNil(first.decodeListFrame)
        first.decodeListShown = true
        first.decodeListFrame = CGRect(x: 1320, y: 300, width: 600, height: 380)
        let next = AppSettings(defaults: scratch)
        XCTAssertTrue(next.decodeListShown)
        XCTAssertEqual(next.decodeListFrame, CGRect(x: 1320, y: 300, width: 600, height: 380))
    }

    // MARK: The dupe test the colours use

    /// The same test `EntryState.revalidate(contest:)` applies: the probe's
    /// key under the contest's own dupe rule, against the log's — refreshed
    /// when the log changes.
    func testTheWorkedTestIsTheEntryRowsDupeRule() throws {
        let document = potaDocument()
        let pota = try XCTUnwrap(ContestCatalog.contest(id: "pota"))
        let worked = DecodeListPanel.dupeTest(document: document, contest: { pota })
        let probe = QSO(timestampUTC: timeOff, call: "K1ABC", band: .m20, modeClass: .digital,
                        rawMode: "FT8", sent: [:], rcvd: [:])
        XCTAssertFalse(worked(probe))
        document.append(qsos: [probe], undoManager: nil)
        XCTAssertTrue(worked(probe))
        var other = probe
        other.band = .m40
        XCTAssertFalse(worked(other))
        XCTAssertEqual(
            worked(probe),
            EntryState.isDupe(probe, rule: pota.dupe,
                              logged: Set(document.log.qsos.map { DupeChecker.key($0, rule: pota.dupe) }))
        )
    }
}
