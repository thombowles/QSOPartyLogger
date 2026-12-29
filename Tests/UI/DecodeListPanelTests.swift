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

    // MARK: The needed line

    func testTheNeededLineNamesTheStationAndWhatItIsFor() {
        func caller(_ call: String, _ need: String?) -> DigitalLink.NeededCaller {
            .init(entryID: UUID(), call: call, need: need, snr: -7, timeMs: 67_935_000)
        }
        XCTAssertNil(DecodeListPanel.neededText([]))
        XCTAssertEqual(DecodeListPanel.neededText([caller("W1AW/5TX", "new state TX")]),
                       "NEEDED  W1AW/5TX  new state TX  -07 dB  1852:15")
        XCTAssertEqual(DecodeListPanel.neededText([caller("DL1AA", nil), caller("W1AW/0KS", "new state KS")]),
                       "NEEDED  DL1AA  new mult  -07 dB  1852:15  (+1 more)")
    }

    // MARK: Several WSJT-X

    func testWithSeveralEachWSJTXHasItsOwnHeaderAndContactLine() async {
        let h = DigitalLinkHarness()
        await h.linked()
        let peerB = UDPPeer(host: "127.0.0.1", port: 50_999)
        await h.datagram(WSJTXWire.status(id: "WSJT-X - SliceB", dialHz: 7_074_000), from: peerB)
        XCTAssertEqual(DecodeListPanel.headerLines(h.link.instances, phase: .linked, path: .throughApp), [
            "WSJT-X  FT8  14.074  20m  ·  Tx off  ·  radio through this app",
            "SliceB  FT8  7.074  40m  ·  Tx off",
        ])
        XCTAssertEqual(DecodeListPanel.contactLines(h.link.instances).map(\.text), ["No contact in progress"])
        await h.datagram(WSJTXWire.status(id: "WSJT-X - SliceB", dialHz: 7_074_000, dxCall: "K1ABC", txEnabled: true,
                                          transmitting: true, txMessage: "K1ABC KE5CW EM10"), from: peerB)
        XCTAssertEqual(DecodeListPanel.contactLines(h.link.instances).map(\.text),
                       ["SliceB: TRANSMITTING  ·  calling K1ABC  ·  K1ABC KE5CW EM10"])
        h.link.stop()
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
        XCTAssertFalse(panel.isReleasedWhenClosed)
    }

    /// The operator, 2026-12-07: "make the wsjtx window in qsoparty logger
    /// show in the front. currently it hides behind other windows". It floats
    /// over ordinary windows — the log window it sits beside and WSJT-X's —
    /// and stays up while another program is in front.
    func testThePanelStaysInFrontOfOrdinaryWindows() {
        let h = DigitalLinkHarness()
        let host = hostWindow()
        let panel = DecodeListPanel.make(link: h.link, near: host, frame: nil)
        addTeardownBlock { @MainActor in panel.close() }
        XCTAssertEqual(panel.level, .floating)
        XCTAssertGreaterThan(panel.level.rawValue, host.level.rawValue)
        XCTAssertFalse(panel.hidesOnDeactivate)
    }

    func testThePanelOpensWhereItWasLast() {
        let h = DigitalLinkHarness()
        let saved = NSRect(x: 400, y: 300, width: 600, height: 380)
        let panel = DecodeListPanel.make(link: h.link, near: hostWindow(), frame: saved)
        addTeardownBlock { @MainActor in panel.close() }
        XCTAssertEqual(panel.frame, saved)
    }

    // MARK: Who owns the list (`DecodeListOwnership`)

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
                                multiplierKeys: { [] }, worked: { _ in false }, undoManager: { nil }, keep: {})
    }

    /// A window's hooks, recording what the ownership asked of it.
    private final class WindowProbe {
        var prepared = 0
        var onScreen: [Bool] = []
        var shown = 0
        var front = false
        var title = "Log"
        var showList: () -> Void = {}
    }

    private func register(_ ownership: DecodeListOwnership, _ id: UUID, _ probe: WindowProbe) {
        ownership.windowOpened(id, hooks: .init(
            preparePanel: { probe.prepared += 1 },
            panelOnScreen: { probe.onScreen.append($0) },
            showList: { probe.shown += 1; probe.showList() },
            isFrontmost: { probe.front },
            title: { probe.title }
        ))
    }

    private func logged(_ h: DigitalLinkHarness, call: String, offset: TimeInterval = 0) async {
        await h.datagram(WSJTXWire.logged(call: call, timeOff: timeOff.addingTimeInterval(offset)))
    }

    func testShowingTheListStartsTheLinkAndLogsIntoThatWindow() async throws {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID()
        let probe = WindowProbe()
        let document = potaDocument()
        register(ownership, a, probe)
        ownership.take(a, config: .init(), sink: try sink(document))
        XCTAssertEqual(ownership.owner, a)
        XCTAssertEqual(h.link.phase, .listening)
        XCTAssertEqual(probe.prepared, 1)
        XCTAssertEqual(probe.onScreen.last, true)
        await h.datagram(WSJTXWire.heartbeat())
        await logged(h, call: "K1ABC")
        XCTAssertEqual(document.log.qsos.map(\.call), ["K1ABC"])
        h.link.stop()
    }

    /// Ruling A (as N1MM logs WSJT-X's contacts whether or not its decode
    /// list is showing): hiding the list takes the panel away, never the log.
    func testHidingTheListKeepsLoggingIntoTheOwnersLog() async throws {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID()
        let probe = WindowProbe()
        let document = potaDocument()
        register(ownership, a, probe)
        ownership.take(a, config: .init(), sink: try sink(document))
        await h.datagram(WSJTXWire.heartbeat())
        ownership.hideList(a)
        XCTAssertEqual(probe.onScreen.last, false)
        XCTAssertFalse(ownership.panelOnScreen)
        XCTAssertEqual(ownership.owner, a)
        XCTAssertTrue(ownership.linkInUse)
        await logged(h, call: "K1ABC")
        XCTAssertEqual(document.log.qsos.map(\.call), ["K1ABC"], "the contact is in the owning log")
        XCTAssertTrue(h.link.unlogged.isEmpty)
        h.link.stop()
    }

    /// The safety rule, under ruling C: the owning window going away stops
    /// the link — even with other log windows open — a key held for WSJT-X
    /// is let go at the radio, and nothing is appended anywhere afterwards.
    func testClosingTheOwningWindowStopsTheLink() async throws {
        let driver = DigitalLinkRadioTests.RecordingDriver()
        let radio = DigitalLinkRadioTests.connectedRadio(driver)
        addTeardownBlock { @MainActor in radio.disconnect() }
        let h = DigitalLinkHarness(radio: radio)
        h.programRunning = true
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID(), b = UUID()
        let document = potaDocument()
        register(ownership, a, WindowProbe())
        register(ownership, b, WindowProbe())
        ownership.take(a, config: .init(), sink: try sink(document))
        await h.datagram(WSJTXWire.heartbeat())
        h.tcp.connect()
        await h.settle()
        h.tcp.receive(Data("<command:5>CmdTX<parameters:0>".utf8))
        await h.settle()
        XCTAssertEqual(driver.transmits, [true], "the relay holds the key")

        ownership.windowClosed(a)
        XCTAssertEqual(driver.transmits, [true, false], "the unkey reached the radio")
        XCTAssertNil(ownership.owner)
        XCTAssertFalse(ownership.linkInUse)
        XCTAssertEqual(h.link.phase, .off, "another window is open, but the link stops")
        await logged(h, call: "K1ABC")
        XCTAssertTrue(document.log.qsos.isEmpty, "nothing reaches the closed window's log")
        XCTAssertTrue(h.link.unlogged.isEmpty, "a stopped link hears nothing at all")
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

    func testTheLastWindowOutStopsTheLink() {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID()
        register(ownership, a, WindowProbe())
        ownership.take(a, config: .init(), sink: nil)
        ownership.windowClosed(a)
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
        ownership.disconnect()   // Help › Disconnect WSJT-X with nothing linked
        ownership.windowClosed(a)
        ownership.haltTransmitIfLinked()
        ownership.setMode("FT8")
        ownership.configChanged(.init())
        ownership.applicationWillTerminate()
        XCTAssertEqual(built, 0)
    }

    /// ⇧⌘F from a second window moves ownership — the only way it moves.
    func testShowingTheListInAnotherWindowMovesItThere() async throws {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID(), b = UUID()
        let first = potaDocument(), second = potaDocument()
        let probeA = WindowProbe(), probeB = WindowProbe()
        register(ownership, a, probeA)
        register(ownership, b, probeB)
        ownership.take(a, config: .init(), sink: try sink(first))
        await h.datagram(WSJTXWire.heartbeat())
        ownership.take(b, config: .init(), sink: try sink(second))
        XCTAssertEqual(probeA.onScreen.last, false, "the first window's panel goes")
        XCTAssertEqual(probeB.onScreen.last, true)
        XCTAssertEqual(ownership.owner, b)
        await logged(h, call: "K1ABC")
        XCTAssertTrue(first.log.qsos.isEmpty)
        XCTAssertEqual(second.log.qsos.map(\.call), ["K1ABC"])
        h.link.stop()
    }

    /// Ruling B: the panel follows its window — a deselected tab or a
    /// miniaturised window takes it away, and it comes back with the window
    /// if it is wanted. Nothing is detached either way.
    func testThePanelFollowsItsWindowWithoutDetaching() async throws {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID(), b = UUID()
        let probeA = WindowProbe(), probeB = WindowProbe()
        let document = potaDocument()
        register(ownership, a, probeA)
        register(ownership, b, probeB)
        ownership.take(a, config: .init(), sink: try sink(document))
        await h.datagram(WSJTXWire.heartbeat())

        ownership.windowVisibilityChanged(a, showing: false)
        XCTAssertEqual(probeA.onScreen.last, false)
        XCTAssertFalse(ownership.panelOnScreen)
        await logged(h, call: "K1ABC")
        XCTAssertEqual(document.log.qsos.count, 1, "a deselected tab still logs")

        ownership.windowVisibilityChanged(b, showing: true)
        XCTAssertTrue(probeB.onScreen.isEmpty, "another window's tab never shows the list")

        ownership.windowVisibilityChanged(a, showing: true)
        XCTAssertEqual(probeA.onScreen.last, true)

        ownership.hideList(a)
        ownership.windowVisibilityChanged(a, showing: false)
        ownership.windowVisibilityChanged(a, showing: true)
        XCTAssertEqual(probeA.onScreen.last, false, "a list hidden by ⇧⌘F stays hidden")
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

    // MARK: Setup

    /// With no list held, Setup from the menu puts up the frontmost window's
    /// panel — and starts nothing.
    func testSetupAskedForWithNoListPutsUpThePanelAndStartsNothing() {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID(), b = UUID()
        let probeA = WindowProbe(), probeB = WindowProbe()
        probeB.front = true
        register(ownership, a, probeA)
        register(ownership, b, probeB)
        ownership.requestSetup()
        XCTAssertEqual(probeA.prepared, 0)
        XCTAssertEqual(probeB.prepared, 1)
        XCTAssertEqual(probeB.onScreen.last, true)
        XCTAssertEqual(probeB.shown, 0, "the list is not taken")
        XCTAssertEqual(h.link.phase, .off)
        XCTAssertEqual(h.launches, 0)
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
        XCTAssertEqual(ownership.owner, a)
        XCTAssertEqual(probeB.prepared, 0)
        XCTAssertTrue(ownership.setupPending)
        h.link.stop()
    }

    /// After Disconnect, Setup opens on the panel with the link still off,
    /// so a port can be changed before Connect: no start, no launch.
    func testSetupAfterDisconnectStartsAndLaunchesNothing() throws {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID()
        let probe = WindowProbe()
        let document = potaDocument()
        probe.showList = { [unowned ownership, unowned self] in
            ownership.take(a, config: .init(), sink: try? self.sink(document))
        }
        register(ownership, a, probe)
        ownership.take(a, config: .init(), sink: try sink(document))
        XCTAssertEqual(h.launches, 1)
        ownership.stopLink()
        ownership.requestSetup()
        XCTAssertEqual(h.launches, 1, "the injected launch is not called again")
        XCTAssertEqual(h.link.phase, .off)
        XCTAssertEqual(h.udpPorts, [2237], "nothing listens anew")
        XCTAssertEqual(probe.shown, 0)
        XCTAssertTrue(ownership.setupPending)
    }

    /// With no log window, nothing is left pending to pop Setup open unasked
    /// on a panel that appears later.
    func testSetupAskedForWithNoWindowLeavesNothingPending() {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        ownership.requestSetup()
        XCTAssertFalse(ownership.setupPending)
        let a = UUID()
        register(ownership, a, WindowProbe())
        ownership.take(a, config: .init(), sink: nil)
        XCTAssertFalse(ownership.setupPending, "a panel appearing later does not open Setup")
        h.link.stop()
    }

    /// Disconnect lets go of WSJT-X and keeps the panel; Connect takes the
    /// list again in the window that holds it, which starts the link anew.
    func testDisconnectStopsTheLinkAndConnectTakesTheListAgain() throws {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID(), b = UUID()
        let probeA = WindowProbe(), probeB = WindowProbe()
        probeB.front = true
        register(ownership, a, probeA)
        register(ownership, b, probeB)
        ownership.take(a, config: .init(), sink: try sink(potaDocument()))
        ownership.stopLink()
        XCTAssertEqual(h.link.phase, .off)
        XCTAssertEqual(ownership.owner, a, "the panel stays, offering Connect")
        XCTAssertFalse(ownership.linkInUse)
        ownership.connect()
        XCTAssertEqual(probeA.shown, 1)
        XCTAssertEqual(probeB.shown, 0)
    }

    /// Ruling R14: Disconnect hides the list as it lets go, so ⇧⌘F stays a
    /// plain toggle — after a Disconnect one ⇧⌘F shows the list and connects.
    func testDisconnectHidesTheListAndOneShiftCommandFConnectsAgain() throws {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID()
        let probe = WindowProbe()
        let document = potaDocument()
        probe.showList = { [unowned ownership, unowned self] in
            ownership.take(a, config: .init(), sink: try? self.sink(document))
        }
        register(ownership, a, probe)
        ownership.toggleList(a)
        XCTAssertEqual(probe.shown, 1, "⇧⌘F shows the list")
        XCTAssertEqual(h.link.phase, .listening)
        XCTAssertTrue(ownership.panelOnScreen)

        ownership.disconnect()
        XCTAssertEqual(h.link.phase, .off)
        XCTAssertFalse(ownership.linkInUse)
        XCTAssertFalse(ownership.panelOnScreen, "Disconnect hides the list")
        XCTAssertEqual(probe.onScreen.last, false)
        XCTAssertEqual(ownership.owner, a, "the window keeps the list for Setup and Connect")

        ownership.toggleList(a)
        XCTAssertEqual(probe.shown, 2, "one ⇧⌘F after Disconnect shows the list")
        XCTAssertEqual(h.link.phase, .listening, "and connects")
        XCTAssertTrue(ownership.panelOnScreen)

        ownership.toggleList(a)
        XCTAssertFalse(ownership.panelOnScreen, "⇧⌘F hides it again")
        XCTAssertTrue(ownership.linkInUse, "hiding never stops the link")
        h.link.stop()
    }

    // MARK: What the panel says about its log

    func testTheLoggingLineNamesTheLog() {
        XCTAssertEqual(DecodeListOwnership.loggingLine(title: "KSQP 2026", contestName: "Kansas QSO Party",
                                                       linked: true),
                       "Logging to KSQP 2026 — Kansas QSO Party")
        XCTAssertEqual(DecodeListOwnership.loggingLine(title: "POTA", contestName: "POTA", linked: true),
                       "Logging to POTA")
        XCTAssertEqual(DecodeListOwnership.loggingLine(title: "", contestName: "", linked: true),
                       "Logging to this window's log")
        XCTAssertEqual(DecodeListOwnership.loggingLine(title: "KSQP 2026", contestName: "Kansas QSO Party",
                                                       linked: false),
                       "Not linked — WSJT-X's contacts are not being logged here")
    }

    func testTheLoggingLineReadsTheOwnersWindow() throws {
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { h.link })
        let a = UUID()
        let probe = WindowProbe()
        probe.title = "Parks 2026-12-06"
        register(ownership, a, probe)
        ownership.take(a, config: .init(), sink: try sink(potaDocument()))
        XCTAssertEqual(ownership.loggingLine, "Logging to Parks 2026-12-06 — Parks on the Air (POTA)")
        h.link.stop()
    }

    func testNotLoggedContactsArePinnedNewestFirst() {
        let items = ["A1A", "B2B", "C3C", "D4D", "E5E"].map {
            DigitalLink.Unlogged(id: UUID(), call: $0, reason: DigitalLink.noLogReason)
        }
        let pinned = DecodeListOwnership.pinnedUnlogged(items, limit: 3)
        XCTAssertEqual(pinned.shown.map(\.call), ["E5E", "D4D", "C3C"])
        XCTAssertEqual(pinned.more, 2)
        let few = DecodeListOwnership.pinnedUnlogged(Array(items.prefix(2)), limit: 3)
        XCTAssertEqual(few.shown.map(\.call), ["B2B", "A1A"])
        XCTAssertEqual(few.more, 0)
    }

    // MARK: The sink's contest, lowered once

    func testAPartyIsLoweredOncePerPartyNotOncePerProbe() throws {
        let ksqp = try XCTUnwrap(PartyCatalog.party(id: "ksqp"))
        var lowerings = 0
        var party: PartyDefinition? = ksqp
        let contest = DecodeListOwnership.contestSource(
            party: { party }, standalone: { nil },
            lower: { lowerings += 1; return PartyLowering.lowered($0) })
        for _ in 0..<60 { _ = contest() }
        XCTAssertEqual(lowerings, 1)
        XCTAssertEqual(contest()?.id, PartyLowering.lowered(ksqp).id)
        party = nil
        XCTAssertNil(contest())
    }

    func testAStandaloneContestIsUsedAsItIs() throws {
        let pota = try XCTUnwrap(ContestCatalog.contest(id: "pota"))
        var lowerings = 0
        let contest = DecodeListOwnership.contestSource(
            party: { nil }, standalone: { pota }, lower: { lowerings += 1; return PartyLowering.lowered($0) })
        XCTAssertEqual(contest()?.id, "pota")
        XCTAssertEqual(lowerings, 0)
    }

    // MARK: Remembered

    private func scratchDefaults() throws -> UserDefaults {
        let suiteName = "org.b5n.QSOPartyLogger.tests.decodeList"
        UserDefaults().removePersistentDomain(forName: suiteName)
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suiteName) }
        return try XCTUnwrap(UserDefaults(suiteName: suiteName))
    }

    /// Where the list was is remembered; whether it was up is not (ruling R12).
    func testOnlyWhereTheListWasIsRemembered() throws {
        let scratch = try scratchDefaults()
        let first = AppSettings(defaults: scratch)
        XCTAssertNil(first.decodeListFrame)
        first.decodeListFrame = CGRect(x: 1320, y: 300, width: 600, height: 380)
        let next = AppSettings(defaults: scratch)
        XCTAssertEqual(next.decodeListFrame, CGRect(x: 1320, y: 300, width: 600, height: 380))
        XCTAssertNil(scratch.object(forKey: "decodeListShown"), "nothing records whether the list was up")
    }

    /// A profile saved by the build that remembered `decodeListShown` still
    /// loads, frame and all; the old key is simply never read.
    func testAProfileStillCarryingTheOldShownKeyDecodes() throws {
        let scratch = try scratchDefaults()
        let saved = AppSettings(defaults: scratch)
        saved.decodeListFrame = CGRect(x: 40, y: 60, width: 600, height: 380)
        saved.digitalLinkUDPPort = 2238
        scratch.set(true, forKey: "decodeListShown")
        let loaded = AppSettings(defaults: scratch)
        XCTAssertEqual(loaded.decodeListFrame, CGRect(x: 40, y: 60, width: 600, height: 380))
        XCTAssertEqual(loaded.digitalLinkUDPPort, 2238)
    }

    /// Ruling R12: a log window opening — even over a profile that says the
    /// list was up — never starts the link, never binds a listener and never
    /// launches WSJT-X. Only ⇧⌘F or Connect does. (The view's own appearance
    /// path cannot be hosted here without real sockets; what it calls on the
    /// ownership is all of this.)
    func testAWindowOpeningNeverStartsTheLink() throws {
        let scratch = try scratchDefaults()
        scratch.set(true, forKey: "decodeListShown")
        _ = AppSettings(defaults: scratch)
        var built = 0
        let h = DigitalLinkHarness()
        let ownership = DecodeListOwnership(link: { built += 1; return h.link })
        let a = UUID(), b = UUID()
        let probe = WindowProbe()
        probe.front = true
        register(ownership, a, probe)
        ownership.windowVisibilityChanged(a, showing: true)
        register(ownership, b, WindowProbe())
        ownership.windowVisibilityChanged(b, showing: true)
        XCTAssertEqual(built, 0, "no link is even built")
        XCTAssertEqual(h.udpPorts, [], "no UDP listener")
        XCTAssertEqual(h.tcpPorts, [], "no radio-link listener")
        XCTAssertEqual(h.launches, 0, "WSJT-X is not launched")
        XCTAssertEqual(h.link.phase, .off)
        XCTAssertEqual(probe.shown, 0)
        XCTAssertNil(ownership.owner)
    }

    // MARK: The Setup pane's port fields

    /// A port field's text: blank, non-numeric and out of range are all
    /// refused, so each shows its inline error; a port, padded or not, is one.
    func testAPortFieldRefusesTextThatIsNotAPort() {
        XCTAssertEqual(DigitalLinkPane.port(fromText: "2237"), 2237)
        XCTAssertEqual(DigitalLinkPane.port(fromText: " 52002 "), 52002)
        XCTAssertEqual(DigitalLinkPane.port(fromText: "65535"), 65535)
        for text in ["22a37", "abc", "", " ", "0", "65536", "-1", "2237.5"] {
            XCTAssertNil(DigitalLinkPane.port(fromText: text), "“\(text)” is not a port")
        }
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
