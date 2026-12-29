import XCTest
@testable import QSOPartyLogger

/// WSJT-X's datagrams as it sends them, built field by field in the header's
/// order (`docs/research/wsjtx/NetworkMessage.hpp`), so a test can play the
/// program's side of the UDP link without a socket (Article 5).
enum WSJTXWire {
    static let peer = UDPPeer(host: "127.0.0.1", port: 50_123)

    private static func header(_ type: UInt32, id: String) -> QtDataStreamWriter {
        var w = QtDataStreamWriter()
        w.uint32(WSJTXMessage.magic)
        w.uint32(3)
        w.uint32(type)
        w.utf8(id)
        return w
    }

    static func heartbeat(id: String = "WSJT-X", maxSchema: UInt32 = 3) -> Data {
        var w = header(0, id: id)
        w.uint32(maxSchema)
        w.utf8("2.7.0")
        w.utf8("")
        return w.data
    }

    static func status(id: String = "WSJT-X", dialHz: UInt64 = 14_074_000, mode: String = "FT8",
                       configuration: String = "Default", fastMode: Bool = false, trPeriod: UInt32 = 15,
                       dxCall: String = "", txEnabled: Bool = false, transmitting: Bool = false,
                       txMessage: String = "") -> Data {
        var w = header(1, id: id)
        w.uint64(dialHz)
        w.utf8(mode)
        w.utf8(dxCall)
        w.utf8("")          // report
        w.utf8(mode)        // Tx mode
        w.bool(txEnabled)
        w.bool(transmitting)
        w.bool(true)        // decoding
        w.uint32(1500)      // Rx DF
        w.uint32(1500)      // Tx DF
        w.utf8("KE5CW")
        w.utf8("EM10")
        w.utf8("")          // DX grid
        w.bool(false)       // Tx watchdog
        w.utf8("")          // submode
        w.bool(fastMode)
        w.uint8(0)          // special operation mode
        w.uint32(.max)      // frequency tolerance
        w.uint32(trPeriod)
        w.utf8(configuration)
        w.utf8(txMessage)
        return w.data
    }

    static func decode(_ d: WSJTXDecode) -> Data {
        var w = header(2, id: d.id)
        w.bool(d.isNew)
        w.timeMs(d.timeMs)
        w.int32(d.snr)
        w.double(d.deltaTime)
        w.uint32(d.deltaFrequency)
        w.utf8(d.mode)
        w.utf8(d.message)
        w.bool(d.lowConfidence)
        w.bool(d.offAir)
        return w.data
    }

    static func decodeValue(_ message: String, id: String = "WSJT-X", timeMs: UInt32 = 66_135_000) -> WSJTXDecode {
        WSJTXDecode(id: id, isNew: true, timeMs: timeMs, snr: -7, deltaTime: 0.2, deltaFrequency: 1250,
                    mode: "~", message: message, lowConfidence: false, offAir: false)
    }

    static func clear(id: String = "WSJT-X") -> Data { header(3, id: id).data }
    static func close(id: String = "WSJT-X") -> Data { header(6, id: id).data }

    private static func dateTime(_ w: inout QtDataStreamWriter, _ date: Date) {
        let seconds = date.timeIntervalSince1970
        let days = (seconds / 86_400).rounded(.down)
        w.uint64(UInt64(bitPattern: Int64(days) + 2_440_588))
        w.uint32(UInt32(((seconds - days * 86_400) * 1000).rounded()))
        w.uint8(1)
    }

    static func logged(id: String = "WSJT-X", call: String = "K1ABC", grid: String = "FN42",
                       hz: UInt64 = 14_075_250, mode: String = "FT8", timeOff: Date) -> Data {
        var w = header(5, id: id)
        dateTime(&w, timeOff)
        w.utf8(call)
        w.utf8(grid)
        w.uint64(hz)
        w.utf8(mode)
        w.utf8("-07")
        w.utf8("-12")
        w.utf8("100")
        w.utf8("")
        w.utf8("")
        dateTime(&w, timeOff.addingTimeInterval(-60))
        w.utf8("")
        w.utf8("KE5CW")
        w.utf8("EM10")
        w.utf8("")
        w.utf8("")
        w.utf8("")
        return w.data
    }
}

/// Everything a link under test talks to, faked: listeners that open no
/// socket, a program that is never launched or activated, a clock and a
/// watchdog timer the test drives by hand.
@MainActor
final class DigitalLinkHarness {
    let link: DigitalLink
    let radio: RadioController
    private(set) var udps: [FakeUDPListener] = []
    private(set) var tcps: [FakeTCPServer] = []
    private(set) var udpPorts: [UInt16] = []
    private(set) var tcpPorts: [UInt16] = []
    var udpError: Error?
    var tcpError: Error?
    var programRunning = false
    /// How many WSJT-X run; from `programRunning` unless a test says.
    var programCount: Int?
    private(set) var launches = 0
    private(set) var plainLaunches = 0
    /// Rig names asked for, in order; none can be until a test says so.
    private(set) var namedLaunches: [String] = []
    var canLaunchNamed = false
    private(set) var activations = 0
    private(set) var rings = 0
    private(set) var timersStarted = 0
    private(set) var timersCancelled = 0
    var clock = Date(timeIntervalSince1970: 1_796_582_535)

    var udp: FakeUDPListener { udps[udps.count - 1] }
    var tcp: FakeTCPServer { tcps[tcps.count - 1] }

    init(radio: RadioController = RadioController()) {
        self.radio = radio
        link = DigitalLink(radio: radio)
        link.makeUDP = { [unowned self] port in
            if let udpError { throw udpError }
            let fake = FakeUDPListener()
            udps.append(fake)
            udpPorts.append(port)
            return fake
        }
        link.makeTCP = { [unowned self] port in
            if let tcpError { throw tcpError }
            let fake = FakeTCPServer()
            tcps.append(fake)
            tcpPorts.append(port)
            return fake
        }
        link.runningPrograms = { [unowned self] in programCount ?? (programRunning ? 1 : 0) }
        link.launchProgram = { [unowned self] in launches += 1 }
        link.launchPlainProgram = { [unowned self] in plainLaunches += 1 }
        link.launchNamedProgram = { [unowned self] in namedLaunches.append($0) }
        link.canLaunchNamed = { [unowned self] in canLaunchNamed }
        link.activateProgram = { [unowned self] in activations += 1 }
        link.now = { [unowned self] in clock }
        link.ring = { [unowned self] in rings += 1 }
        link.startTimer = { [unowned self] _, _ in
            timersStarted += 1
            return { [unowned self] in timersCancelled += 1 }
        }
    }

    /// Lets the listeners' main-actor hops run.
    func settle() async {
        for _ in 0..<20 { await Task.yield() }
    }

    func datagram(_ data: Data, from peer: UDPPeer = WSJTXWire.peer) async {
        udp.receive(data, from: peer)
        await settle()
    }

    /// Started, and WSJT-X's first heartbeat and status in.
    func linked(_ config: DigitalLink.Config = .init(), dialHz: UInt64 = 14_074_000,
                mode: String = "FT8", configuration: String = "Default") async {
        link.start(config)
        await datagram(WSJTXWire.heartbeat())
        await datagram(WSJTXWire.status(dialHz: dialHz, mode: mode, configuration: configuration))
    }

    /// The UDP datagrams sent so far, parsed back by type number.
    func sentTypes(on listener: FakeUDPListener? = nil) -> [UInt32] {
        (listener ?? udp).sent.compactMap { data, _ in
            var r = QtDataStreamReader(data)
            _ = try? r.uint32()
            _ = try? r.uint32()
            return try? r.uint32()
        }
    }
}

/// The UDP side of the link: liveness, the one instance it listens to, the
/// configuration it switches and switches back, the decode list and its
/// colours, the commands it sends, and the contacts it logs.
@MainActor
final class DigitalLinkTests: XCTestCase {

    private let timeOff = Date(timeIntervalSince1970: 1_796_582_535)

    private func potaDocument() -> LogDocument {
        let document = LogDocument()
        var log = ContestLog(partyID: "pota")
        log.station.callsign = "KE5CW"
        document.log = log
        return document
    }

    /// The link holds a window's document weakly, so a test that never
    /// names its document keeps one here, as the window would.
    private var heldDocuments: [LogDocument] = []

    private func heldPotaDocument() -> LogDocument {
        let document = potaDocument()
        heldDocuments.append(document)
        return document
    }

    private func sink(_ document: LogDocument, contest: ContestDefinition?, name: String = "Parks on the Air (POTA)",
                      worked: @escaping (QSO) -> Bool = { _ in false },
                      undoManager: UndoManager? = nil, keep: @escaping () -> Void = {}) -> DigitalLink.Sink {
        DigitalLink.Sink(document: document, contest: { contest }, contestName: { name },
                         multiplierKeys: { [] }, worked: worked, undoManager: { undoManager }, keep: keep)
    }

    private var pota: ContestDefinition {
        get throws { try XCTUnwrap(ContestCatalog.contest(id: "pota")) }
    }

    // MARK: Starting

    func testStartListensAndLaunchesWhenNotRunning() {
        let h = DigitalLinkHarness()
        h.link.start(.init())
        XCTAssertEqual(h.udpPorts, [2237])
        XCTAssertEqual(h.tcpPorts, [52002])
        XCTAssertEqual(h.link.phase, .listening)
        XCTAssertEqual(h.launches, 1)
        XCTAssertEqual(h.timersStarted, 1)
        XCTAssertEqual(h.link.radioPath, .ownConnection)
        h.link.stop()
    }

    func testStartDoesNotLaunchAProgramAlreadyRunning() {
        let h = DigitalLinkHarness()
        h.programRunning = true
        h.link.start(.init())
        XCTAssertEqual(h.link.phase, .listening)
        XCTAssertEqual(h.launches, 0)
        h.link.stop()
    }

    func testPortInUseFailsWithTheSettingNamed() {
        let h = DigitalLinkHarness()
        h.udpError = ListenError.portInUse(2237)
        h.link.start(.init())
        guard case .failed(let text) = h.link.phase else { return XCTFail("\(h.link.phase)") }
        XCTAssertTrue(text.contains("2237"), text)
        XCTAssertTrue(text.contains("UDP port"), text)
        XCTAssertEqual(h.launches, 0, "nothing is launched to talk to a port the app does not hold")
        XCTAssertTrue(h.tcps.isEmpty)
        XCTAssertEqual(h.timersStarted, 0)
    }

    func testRadioPortInUseLeavesTheUDPLinkUpAndSaysSo() {
        let h = DigitalLinkHarness()
        h.tcpError = ListenError.portInUse(52002)
        h.link.start(.init())
        XCTAssertEqual(h.link.phase, .listening)
        let note = h.link.radioNote ?? ""
        XCTAssertTrue(note.contains("52002"), note)
        XCTAssertTrue(note.contains("radio-link port"), note)
        h.link.stop()
    }

    func testStartTwiceIsHarmlessAndAChangedConfigRestarts() {
        let h = DigitalLinkHarness()
        h.link.start(.init())
        h.link.start(.init())
        XCTAssertEqual(h.udps.count, 1)
        XCTAssertEqual(h.launches, 1)
        h.link.start(.init(udpPort: 2238))
        XCTAssertEqual(h.udpPorts, [2237, 2238])
        XCTAssertTrue(h.udps[0].isClosed, "the old listener is closed before the new one opens")
        XCTAssertTrue(h.tcps[0].isClosed)
        XCTAssertEqual(h.launches, 1, "a restart launches nothing")
        XCTAssertEqual(h.link.phase, .listening)
        h.link.stop()
        XCTAssertTrue(h.udps[1].isClosed)
        XCTAssertTrue(h.tcps[1].isClosed)
        XCTAssertEqual(h.timersCancelled, h.timersStarted)
    }

    func testStopBeforeStartAndStopTwiceAreHarmless() {
        let h = DigitalLinkHarness()
        h.link.stop()
        XCTAssertEqual(h.link.phase, .off)
        h.link.start(.init())
        h.link.stop()
        h.link.stop()
        XCTAssertEqual(h.link.phase, .off)
        XCTAssertTrue(h.udp.isClosed)
        XCTAssertTrue(h.tcp.isClosed)
        XCTAssertEqual(h.timersCancelled, 1)
    }

    // MARK: Liveness

    func testHeartbeatLinks() async {
        let h = DigitalLinkHarness()
        h.link.start(.init())
        await h.datagram(WSJTXWire.heartbeat())
        XCTAssertEqual(h.link.phase, .linked)
        h.link.stop()
    }

    func testFortyFiveSecondsOfSilenceIsLost() async {
        let h = DigitalLinkHarness()
        h.link.start(.init())
        await h.datagram(WSJTXWire.heartbeat())
        h.clock = h.clock.addingTimeInterval(44)
        h.link.tick()
        XCTAssertEqual(h.link.phase, .linked)
        h.clock = h.clock.addingTimeInterval(2)
        h.link.tick()
        XCTAssertEqual(h.link.phase, .lost)
        await h.datagram(WSJTXWire.heartbeat())
        XCTAssertEqual(h.link.phase, .linked)
        h.link.stop()
    }

    // MARK: Several WSJT-X, one per slice

    private static let sliceB = "WSJT-X - SliceB"
    private let peerB = UDPPeer(host: "127.0.0.1", port: 50_999)

    /// A second WSJT-X heard, on its own slice.
    private func addSliceB(_ h: DigitalLinkHarness, dialHz: UInt64 = 7_074_000, txEnabled: Bool = false) async {
        await h.datagram(WSJTXWire.heartbeat(id: Self.sliceB), from: peerB)
        await h.datagram(WSJTXWire.status(id: Self.sliceB, dialHz: dialHz, txEnabled: txEnabled), from: peerB)
    }

    private func hearB(_ h: DigitalLinkHarness, _ message: String, timeMs: UInt32 = 66_135_000) async {
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue(message, id: Self.sliceB, timeMs: timeMs)), from: peerB)
    }

    private func type(_ data: Data) -> UInt32? {
        var r = QtDataStreamReader(data)
        _ = try? r.uint32()
        _ = try? r.uint32()
        return try? r.uint32()
    }

    func testDecodesOfEveryWSJTXAreListedTogetherWithTheirBand() async {
        let h = DigitalLinkHarness()
        await h.linked()
        await addSliceB(h)
        XCTAssertEqual(h.link.instances.map(\.name), ["WSJT-X", "SliceB"])
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("CQ K1ABC FN42")))
        await hearB(h, "CQ W9XYZ EN52")
        await hearB(h, "CQ K1ABC FN42")
        XCTAssertEqual(h.link.list.entries.map(\.call), ["K1ABC", "W9XYZ", "K1ABC"],
                       "the same station on two bands is two rows")
        XCTAssertEqual(h.link.list.entries.map(\.band), [.m20, .m40, .m40])
        // One clearing its window takes only its own.
        await h.datagram(WSJTXWire.clear(id: Self.sliceB), from: peerB)
        XCTAssertEqual(h.link.list.entries.map(\.source), ["WSJT-X"])
        h.link.stop()
    }

    func testEachDecodeIsJudgedOnItsOwnWSJTXsBand() async throws {
        let h = DigitalLinkHarness()
        h.link.attach(sink(heldPotaDocument(), contest: try pota, worked: { $0.band == .m40 }))
        await h.linked()
        await addSliceB(h)
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("CQ K1ABC FN42")))
        await hearB(h, "CQ K1ABC FN42")
        XCTAssertEqual(h.link.list.entries.map(\.status), [.unworked, .worked])
        let sentTo = h.udp.sent.filter { type($0.0) == 13 }.map(\.1)
        XCTAssertEqual(sentTo, [WSJTXWire.peer, peerB], "each is coloured in the WSJT-X that heard it")
        h.link.stop()
    }

    /// The answer goes to the one that heard it, after the other is stopped.
    func testAnsweringStopsTheOtherWSJTXFirst() async throws {
        let h = DigitalLinkHarness()
        await h.linked()
        await addSliceB(h)
        await hearB(h, "CQ W9XYZ EN52")
        h.link.answer(try XCTUnwrap(h.link.list.entries.first?.id))
        XCTAssertEqual(h.udp.sent.map(\.0), [
            WSJTXCommand.haltTx(id: "WSJT-X", autoTxOnly: false).encoded(schema: 3),
            WSJTXCommand.reply(to: WSJTXWire.decodeValue("CQ W9XYZ EN52", id: Self.sliceB), modifiers: 0)
                .encoded(schema: 3),
        ])
        XCTAssertEqual(h.udp.sent.map(\.1), [WSJTXWire.peer, peerB])
        h.link.stop()
    }

    func testHaltStopsEveryWSJTX() async {
        let h = DigitalLinkHarness()
        await h.linked()
        await addSliceB(h)
        h.link.haltTransmit()
        XCTAssertEqual(h.sentTypes(), [8, 8])
        XCTAssertEqual(h.udp.sent.map(\.1), [WSJTXWire.peer, peerB])
        h.link.stop()
    }

    func testThePlainWSJTXIsFirstWhicheverIsHeardFirst() async {
        let h = DigitalLinkHarness()
        h.link.start(.init(configuration: "QSOPartyLogger"))
        await addSliceB(h)
        XCTAssertEqual(h.link.status?.id, Self.sliceB)
        XCTAssertEqual(h.sentTypes(), [], "one with a rig name keeps its own configuration")
        await h.datagram(WSJTXWire.status())
        XCTAssertEqual(h.link.instances.map(\.id), ["WSJT-X", Self.sliceB])
        XCTAssertEqual(h.sentTypes(), [14])
        let listener = h.udp
        h.link.stop()
        XCTAssertEqual(listener.sent.filter { type($0.0) == 6 }.map(\.1), [WSJTXWire.peer],
                       "only the one this app launched is closed")
    }

    func testOneWSJTXGoingLeavesTheOtherLinked() async {
        let h = DigitalLinkHarness()
        await h.linked()
        await addSliceB(h)
        await hearB(h, "CQ W9XYZ EN52")
        await h.datagram(WSJTXWire.close(id: Self.sliceB), from: peerB)
        XCTAssertEqual(h.link.phase, .linked)
        XCTAssertEqual(h.link.instances.map(\.id), ["WSJT-X"])
        XCTAssertTrue(h.link.list.entries.isEmpty)

        await addSliceB(h)
        h.clock = h.clock.addingTimeInterval(30)
        await h.datagram(WSJTXWire.heartbeat())
        h.clock = h.clock.addingTimeInterval(20)
        h.link.tick()
        XCTAssertEqual(h.link.phase, .linked)
        XCTAssertEqual(h.link.instances.map(\.isLost), [false, true])
        h.clock = h.clock.addingTimeInterval(30)
        h.link.tick()
        XCTAssertEqual(h.link.phase, .lost, "lost once every one is")
        h.link.stop()
    }

    func testAContactIsLoggedFromAnyWSJTX() async throws {
        let h = DigitalLinkHarness()
        let document = potaDocument()
        h.link.attach(sink(document, contest: try pota))
        await h.linked()
        await addSliceB(h)
        await h.datagram(WSJTXWire.logged(id: Self.sliceB, hz: 7_075_250, timeOff: timeOff), from: peerB)
        XCTAssertEqual(document.log.qsos.map(\.band), [.m40])
        XCTAssertNil(h.link.instances.first?.loggedNote)
        XCTAssertEqual(h.link.instances.last?.loggedNote?.call, "K1ABC")
        h.link.stop()
    }

    func testTxEnabledInTwoIsSaid() async {
        let h = DigitalLinkHarness()
        await h.linked()
        await addSliceB(h, txEnabled: true)
        XCTAssertNil(h.link.sharingNote)
        await h.datagram(WSJTXWire.status(txEnabled: true))
        XCTAssertEqual(h.link.sharingNote, DigitalLink.twoEnabledNote)
        h.link.stop()
    }

    func testPastTheLimitAWSJTXIsIgnoredAndNamed() async {
        let h = DigitalLinkHarness()
        await h.linked()
        for n in 1...DigitalLink.instanceLimit {
            await h.datagram(WSJTXWire.heartbeat(id: "WSJT-X - \(n)"), from: peerB)
        }
        XCTAssertEqual(h.link.instances.count, DigitalLink.instanceLimit)
        XCTAssertEqual(h.link.ignoredInstances, ["WSJT-X - \(DigitalLink.instanceLimit)"])
        h.link.stop()
    }

    func testANeededStationOnTheSecondSliceIsPutForwardAndAnsweredThere() async throws {
        let h = try await hunting()
        await addSliceB(h)
        await hearB(h, "CQ W1AW/5TX")
        XCTAssertEqual(h.link.needed.map(\.band), [.m40])
        XCTAssertEqual(h.rings, 1)
        h.link.answerNeeded()
        XCTAssertEqual(h.udp.sent.last?.1, peerB)
        // Being called on 40 m, it is not put forward on 20 m as well.
        await h.datagram(WSJTXWire.status(id: Self.sliceB, dialHz: 7_074_000, dxCall: "W1AW/5TX", txEnabled: true),
                         from: peerB)
        await hear(h, "CQ W1AW/5TX")
        XCTAssertEqual(h.link.needed, [])
        h.link.stop()
    }

    // MARK: Configuration

    func testSwitchesConfigurationOnceAndRemembersTheOld() async {
        let h = DigitalLinkHarness()
        h.programRunning = true
        await h.linked(.init(configuration: "QSOPartyLogger"), configuration: "Default")
        await h.datagram(WSJTXWire.status(configuration: "Default"))
        let expected = WSJTXCommand.switchConfiguration(id: "WSJT-X", name: "QSOPartyLogger").encoded(schema: 3)
        XCTAssertEqual(h.udp.sent.filter { $0.0 == expected }.count, 1)
        XCTAssertEqual(h.udp.sent.first?.1, WSJTXWire.peer)
        h.link.stop()

        let already = DigitalLinkHarness()
        already.programRunning = true
        await already.linked(.init(configuration: "QSOPartyLogger"), configuration: "QSOPartyLogger")
        XCTAssertEqual(already.sentTypes(), [])
        already.link.stop()
        XCTAssertEqual(already.sentTypes(on: already.udps[0]), [], "nothing to switch back")
    }

    func testBlankConfigurationSwitchesNothing() async {
        let h = DigitalLinkHarness()
        h.programRunning = true
        await h.linked(.init(configuration: "  "), configuration: "Default")
        XCTAssertEqual(h.sentTypes(), [])
        h.link.stop()
        XCTAssertEqual(h.sentTypes(on: h.udps[0]), [])
    }

    func testStopSwitchesBackAndClosesOnlyWhatItLaunched() async {
        // It was running already: switched back, left open.
        let found = DigitalLinkHarness()
        found.programRunning = true
        await found.linked(.init(configuration: "QSOPartyLogger"), configuration: "Default")
        let listener = found.udp
        found.link.stop()
        XCTAssertEqual(listener.sent.map(\.0), [
            WSJTXCommand.switchConfiguration(id: "WSJT-X", name: "QSOPartyLogger").encoded(schema: 3),
            WSJTXCommand.switchConfiguration(id: "WSJT-X", name: "Default").encoded(schema: 3),
        ])

        // This app launched it: switched back, then closed.
        let launched = DigitalLinkHarness()
        launched.programRunning = false
        await launched.linked(.init(configuration: "QSOPartyLogger"), configuration: "Default")
        let launchedListener = launched.udp
        launched.link.stop()
        XCTAssertEqual(launched.launches, 1)
        XCTAssertEqual(launchedListener.sent.map(\.0), [
            WSJTXCommand.switchConfiguration(id: "WSJT-X", name: "QSOPartyLogger").encoded(schema: 3),
            WSJTXCommand.switchConfiguration(id: "WSJT-X", name: "Default").encoded(schema: 3),
            WSJTXCommand.close(id: "WSJT-X").encoded(schema: 3),
        ])
        XCTAssertTrue(launchedListener.isClosed)
    }

    // MARK: The decode list

    /// A launch that failed launched nothing: the listeners stay open, a
    /// WSJT-X the operator then starts by hand links, and letting go switches
    /// nothing off that this app did not start — no `Close`.
    func testAFailedLaunchNeverClosesAWSJTXStartedByHand() async {
        let h = DigitalLinkHarness()
        h.programRunning = false
        h.link.launchProgram = { [unowned h] in h.link.programLaunchFailed("WSJT-X is not installed") }
        h.link.start(.init())
        XCTAssertEqual(h.link.phase, .failed("WSJT-X is not installed"))
        XCTAssertFalse(h.udp.isClosed, "the listeners stay open for a WSJT-X started by hand")
        XCTAssertFalse(h.tcp.isClosed)
        await h.datagram(WSJTXWire.heartbeat())
        XCTAssertEqual(h.link.phase, .linked)
        let listener = h.udp
        h.link.stop()
        XCTAssertFalse(listener.sent.map(\.0).contains(WSJTXCommand.close(id: "WSJT-X").encoded(schema: 3)),
                       "Close goes only to a WSJT-X this app launched")
    }

    func testDecodesFillTheListAndClearEmptiesIt() async {
        let h = DigitalLinkHarness()
        await h.linked()
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("CQ K1ABC FN42")))
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("W1AW K1ABC -10")))
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("CQ POTA W9XYZ EN52")))
        XCTAssertEqual(h.link.list.entries.map(\.call), ["K1ABC", "W9XYZ"])
        await h.datagram(WSJTXWire.clear())
        XCTAssertTrue(h.link.list.entries.isEmpty)
        h.link.stop()
    }

    func testDecodeStatusComesFromTheSink() async throws {
        let h = DigitalLinkHarness()
        let document = potaDocument()
        var worked = false
        h.link.attach(sink(document, contest: try pota, worked: { _ in worked }))
        await h.linked()
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("CQ K1ABC FN42")))
        XCTAssertEqual(h.link.list.entries.first?.status, .unworked)
        worked = true
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("CQ W9XYZ EN52")))
        XCTAssertEqual(h.link.list.entries.first { $0.call == "W9XYZ" }?.status, .worked)
        h.link.stop()
    }

    func testDecodeBandIsWSJTXsDialNotTheRadios() async throws {
        let driver = DigitalLinkRadioTests.RecordingDriver()
        let radio = DigitalLinkRadioTests.connectedRadio(driver)
        defer { radio.disconnect() }
        radio.driverDidReportState(RadioState(frequencyHz: 14_074_000, rawMode: "RTTY", isTransmitting: false))
        let h = DigitalLinkHarness(radio: radio)
        var probe: QSO?
        h.link.attach(sink(heldPotaDocument(),contest: try pota, worked: { probe = $0; return false }))
        await h.linked(dialHz: 7_074_000)
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("CQ K1ABC FN42")))
        XCTAssertEqual(probe?.band, .m40)
        XCTAssertEqual(probe?.rawMode, "FT8")
        XCTAssertEqual(probe?.call, "K1ABC")
        h.link.stop()
    }

    func testALogChangeRecoloursTheList() async throws {
        let h = DigitalLinkHarness()
        let document = potaDocument()
        h.link.attach(sink(document, contest: try pota, worked: { probe in
            document.log.qsos.contains { $0.call == probe.call && $0.band == probe.band }
        }))
        await h.linked()
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("CQ K1ABC FN42")))
        XCTAssertEqual(h.link.list.entries.first?.status, .unworked)
        document.append(qsos: [QSO(call: "K1ABC", band: .m20, modeClass: .digital, rawMode: "FT8",
                                   sent: [:], rcvd: [:])], undoManager: nil)
        await h.settle()
        XCTAssertEqual(h.link.list.entries.first?.status, .worked)
        h.link.stop()
    }

    // MARK: Needed stations calling now

    private func eventDocument() -> LogDocument {
        let document = LogDocument()
        var log = ContestLog(partyID: "specialevent")
        log.station.callsign = "KE5CW"
        log.w1awStatesElsewhere = ["IL"]
        document.log = log
        heldDocuments.append(document)
        return document
    }

    private func hunting(_ document: LogDocument? = nil) async throws -> DigitalLinkHarness {
        let h = DigitalLinkHarness()
        let contest = try XCTUnwrap(ContestCatalog.contest(id: "specialevent"))
        h.link.attach(sink(document ?? eventDocument(), contest: contest, name: "Special Event Station"))
        await h.linked()
        return h
    }

    private func hear(_ h: DigitalLinkHarness, _ message: String, timeMs: UInt32 = 66_135_000,
                      change: (inout WSJTXDecode) -> Void = { _ in }) async {
        var decode = WSJTXWire.decodeValue(message, timeMs: timeMs)
        change(&decode)
        await h.datagram(WSJTXWire.decode(decode))
    }

    /// Heard, rung for and shown — and nothing sent until the operator's own
    /// press, which answers that CQ exactly.
    func testANeededStateCallingCQRingsAndWaitsForThePress() async throws {
        let h = try await hunting()
        await hear(h, "CQ K1ABC FN42")
        XCTAssertEqual(h.rings, 0)
        await hear(h, "CQ W1AW/5TX")
        XCTAssertEqual(h.link.needed.map(\.call), ["W1AW/5TX"])
        XCTAssertEqual(h.link.needed.first?.need, "new state TX")
        XCTAssertEqual(h.rings, 1)
        XCTAssertFalse(h.sentTypes().contains(4), "no Reply without a press")

        h.link.answerNeeded()
        XCTAssertEqual(h.sentTypes().filter { $0 == 4 }.count, 1)
        XCTAssertEqual(h.udp.sent.last?.0, WSJTXCommand.reply(to: WSJTXWire.decodeValue("CQ W1AW/5TX"), modifiers: 0)
            .encoded(schema: 3))
        h.link.stop()
    }

    func testAWorkedStateNeitherRingsNorIsPutForward() async throws {
        let h = try await hunting()
        await hear(h, "CQ W1AW/9IL")
        XCTAssertEqual(h.link.needed, [])
        XCTAssertEqual(h.rings, 0)
        h.link.answerNeeded()
        XCTAssertFalse(h.sentTypes().contains(4))
        h.link.stop()
    }

    func testAStationRingsOnceWhileItKeepsCallingAndAgainAfterGoingQuiet() async throws {
        let h = try await hunting()
        await hear(h, "CQ W1AW/5TX")
        h.clock = h.clock.addingTimeInterval(90)
        await hear(h, "CQ W1AW/5TX", timeMs: 66_225_000)
        XCTAssertEqual(h.rings, 1)
        h.clock = h.clock.addingTimeInterval(DigitalLink.callerFreshness)
        await h.datagram(WSJTXWire.heartbeat())
        h.link.tick()
        XCTAssertEqual(h.link.needed.count, 1)
        h.clock = h.clock.addingTimeInterval(1)
        h.link.tick()
        XCTAssertEqual(h.link.needed, [], "no longer calling")
        await hear(h, "CQ W1AW/5TX", timeMs: 66_360_000)
        XCTAssertEqual(h.rings, 2)
        h.link.stop()
    }

    /// The first heard keeps its place, so a later caller cannot slide in
    /// under the press; the newest CQ is the one answered.
    func testTheFirstHeardStaysFirst() async throws {
        let h = try await hunting()
        await hear(h, "CQ W1AW/5TX")
        h.clock = h.clock.addingTimeInterval(15)
        await hear(h, "CQ W1AW/0KS", timeMs: 66_150_000)
        h.clock = h.clock.addingTimeInterval(15)
        await hear(h, "CQ W1AW/5TX", timeMs: 66_165_000)
        XCTAssertEqual(h.link.needed.map(\.call), ["W1AW/5TX", "W1AW/0KS"])
        XCTAssertEqual(h.rings, 2)
        h.link.answerNeeded()
        XCTAssertEqual(h.udp.sent.last?.0,
                       WSJTXCommand.reply(to: WSJTXWire.decodeValue("CQ W1AW/5TX", timeMs: 66_165_000), modifiers: 0)
                           .encoded(schema: 3))
        h.link.stop()
    }

    func testAStationBeingCalledIsNotPutForward() async throws {
        let h = try await hunting()
        await hear(h, "CQ W1AW/5TX")
        await h.datagram(WSJTXWire.status(dxCall: "W1AW/5TX", txEnabled: true))
        XCTAssertEqual(h.link.needed, [])
        await hear(h, "CQ W1AW/5TX", timeMs: 66_165_000)
        XCTAssertEqual(h.rings, 1)
        await h.datagram(WSJTXWire.status(dxCall: "W1AW/5TX", txEnabled: false))
        XCTAssertEqual(h.link.needed.map(\.call), ["W1AW/5TX"], "given up on, and still calling")
        h.link.stop()
    }

    func testABandChangeAndALogEntryEachTakeItAway() async throws {
        let document = eventDocument()
        let h = try await hunting(document)
        await hear(h, "CQ W1AW/5TX")
        await h.datagram(WSJTXWire.status(dialHz: 7_074_000))
        XCTAssertEqual(h.link.needed, [], "heard on 20 m, and WSJT-X is on 40 m now")
        await h.datagram(WSJTXWire.status())
        XCTAssertEqual(h.link.needed.count, 1)
        document.append(qsos: [QSO(timestampUTC: h.clock, call: "W1AW/5TX", band: .m20, modeClass: .digital,
                                   rawMode: "FT8", sent: [:], rcvd: [:])], undoManager: nil)
        await h.settle()
        XCTAssertEqual(h.link.needed, [])
        h.link.stop()
    }

    func testReplayedPlayedBackAndDoubtfulDecodesDoNotRing() async throws {
        let h = try await hunting()
        await hear(h, "CQ W1AW/5TX") { $0.isNew = false }
        await hear(h, "CQ W1AW/5OK") { $0.offAir = true }
        await hear(h, "CQ W1AW/5AR") { $0.lowConfidence = true }
        XCTAssertEqual(h.link.needed, [])
        XCTAssertEqual(h.rings, 0)
        h.link.stop()
    }

    // MARK: Commands out

    func testAnswerSendsAReplyEchoingTheDecode() async throws {
        let h = DigitalLinkHarness()
        await h.linked()
        let decode = WSJTXWire.decodeValue("CQ K1ABC FN42")
        await h.datagram(WSJTXWire.decode(decode))
        h.link.moveSelection(by: 1)
        h.link.answerSelected()
        let reply = WSJTXCommand.reply(to: decode, modifiers: 0).encoded(schema: 3)
        XCTAssertEqual(h.udp.sent.last?.0, reply)
        XCTAssertEqual(h.udp.sent.last?.1, WSJTXWire.peer)
        // A double-click answers by id, the same way.
        h.link.answer(try XCTUnwrap(h.link.list.entries.first?.id))
        XCTAssertEqual(h.udp.sent.map(\.0), [reply, reply])
        h.link.stop()
    }

    func testAnswerWithNothingSelectedSendsNothing() async {
        let h = DigitalLinkHarness()
        await h.linked()
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("CQ K1ABC FN42")))
        h.link.answerSelected()
        h.link.answer(UUID())
        XCTAssertEqual(h.sentTypes(), [])
        h.link.stop()
    }

    func testSchemaFollowsTheHeartbeat() async {
        let h = DigitalLinkHarness()
        h.link.start(.init())
        await h.datagram(WSJTXWire.heartbeat(maxSchema: 2))
        h.link.haltTransmit()
        XCTAssertEqual(h.udp.sent.last?.0, WSJTXCommand.haltTx(id: "WSJT-X", autoTxOnly: false).encoded(schema: 2))
        h.link.stop()
    }

    func testHaltSendsHaltTx() async {
        let h = DigitalLinkHarness()
        await h.linked()
        h.link.haltTransmit()
        XCTAssertEqual(h.udp.sent.map(\.0), [WSJTXCommand.haltTx(id: "WSJT-X", autoTxOnly: false).encoded(schema: 3)])
        h.link.stop()
    }

    func testSetModeSendsConfigureOnlyForFT8AndFT4() async throws {
        let h = DigitalLinkHarness()
        await h.linked()
        let status = try XCTUnwrap(h.link.status)
        h.link.setMode("CW")
        h.link.setMode("RTTY")
        XCTAssertEqual(h.sentTypes(), [])
        h.link.setMode("FT4")
        h.link.setMode("ft8")
        XCTAssertEqual(h.udp.sent.map(\.0), [
            WSJTXCommand.configureMode(id: "WSJT-X", mode: "FT4", keeping: status).encoded(schema: 3),
            WSJTXCommand.configureMode(id: "WSJT-X", mode: "FT8", keeping: status).encoded(schema: 3),
        ])
        h.link.stop()
    }

    func testNothingIsSentBeforeWSJTXHasSpoken() {
        let h = DigitalLinkHarness()
        h.link.start(.init())
        h.link.haltTransmit()
        h.link.setMode("FT8")
        h.link.answerSelected()
        XCTAssertEqual(h.udp.sent.count, 0, "the app never sends first")
        h.link.stop()
    }

    func testShowProgramActivatesIt() {
        let h = DigitalLinkHarness()
        h.link.showProgram()
        XCTAssertEqual(h.activations, 1)
    }

    // MARK: Logging

    func testLoggedContactIsAppendedOnceWithTheSinksUndoManager() async throws {
        let h = DigitalLinkHarness()
        let document = potaDocument()
        let undo = UndoManager()
        undo.groupsByEvent = false
        h.link.attach(sink(document, contest: try pota, undoManager: undo))
        await h.linked()
        undo.beginUndoGrouping()
        await h.datagram(WSJTXWire.logged(timeOff: timeOff))
        undo.endUndoGrouping()
        XCTAssertEqual(document.log.qsos.count, 1)
        XCTAssertEqual(document.log.qsos.first?.call, "K1ABC")
        await h.datagram(WSJTXWire.logged(timeOff: timeOff))
        XCTAssertEqual(document.log.qsos.count, 1, "the same datagram again is logged once")
        undo.undo()
        XCTAssertEqual(document.log.qsos.count, 0, "⌘Z on the window's undo manager removes it")
        XCTAssertTrue(h.link.unlogged.isEmpty)
        h.link.stop()
    }

    func testTheSameContactResentIsLoggedOnceAndADifferentOneIsNot() async throws {
        let h = DigitalLinkHarness()
        let document = potaDocument()
        h.link.attach(sink(document, contest: try pota))
        await h.linked()
        await h.datagram(WSJTXWire.logged(call: "k1abc", timeOff: timeOff))
        await h.datagram(WSJTXWire.logged(call: "K1ABC ", timeOff: timeOff.addingTimeInterval(0.4)))
        XCTAssertEqual(document.log.qsos.count, 1)
        await h.datagram(WSJTXWire.logged(call: "K1ABC", timeOff: timeOff.addingTimeInterval(120)))
        await h.datagram(WSJTXWire.logged(call: "K1ABC", hz: 7_075_250, timeOff: timeOff))
        XCTAssertEqual(document.log.qsos.count, 3)
        h.link.stop()
    }

    /// The window keeps each contact — saves it, or marks its log edited — as
    /// it keeps a linked copy: once per contact, not again for a resend, and
    /// not for a contact that could not be logged (final review, I1).
    func testEachLoggedContactIsKeptByItsWindowOnce() async throws {
        let h = DigitalLinkHarness()
        let document = potaDocument()
        var keeps: [Int] = []
        h.link.attach(sink(document, contest: try pota, keep: { keeps.append(document.log.qsos.count) }))
        await h.linked()
        await h.datagram(WSJTXWire.logged(timeOff: timeOff))
        XCTAssertEqual(keeps, [1], "kept once, after the row is in the log")
        await h.datagram(WSJTXWire.logged(timeOff: timeOff))
        XCTAssertEqual(keeps, [1], "a resent datagram is not kept again")
        await h.datagram(WSJTXWire.logged(call: "W1AW", timeOff: timeOff.addingTimeInterval(120)))
        XCTAssertEqual(keeps, [1, 2])
        await h.datagram(WSJTXWire.logged(call: "N0CALL", hz: 14_999_000, timeOff: timeOff.addingTimeInterval(240)))
        XCTAssertEqual(keeps, [1, 2], "a contact kept unlogged changes no log")
        h.link.stop()
    }

    /// The link holds the window's document weakly: once the window lets it
    /// go, a contact is kept unlogged — never appended to a closed log.
    func testALogGoneFromUnderTheLinkIsNotKeptAlive() async throws {
        let h = DigitalLinkHarness()
        var document: LogDocument? = potaDocument()
        weak let held = document
        var keeps = 0
        h.link.attach(sink(try XCTUnwrap(document), contest: try pota, keep: { keeps += 1 }))
        document = nil
        XCTAssertNil(held, "the link does not keep the document alive")
        await h.linked()
        await h.datagram(WSJTXWire.logged(timeOff: timeOff))
        XCTAssertEqual(h.link.unlogged.first?.reason, DigitalLink.noLogReason)
        XCTAssertEqual(keeps, 0)
        h.link.stop()
    }

    func testLoggedContactWithNoSinkIsKeptAsUnlogged() async {
        let h = DigitalLinkHarness()
        await h.linked()
        await h.datagram(WSJTXWire.logged(timeOff: timeOff))
        XCTAssertEqual(h.link.unlogged.count, 1)
        XCTAssertEqual(h.link.unlogged.first?.call, "K1ABC")
        XCTAssertEqual(h.link.unlogged.first?.reason, "not logged — no log open")
        h.link.stop()
    }

    func testUnplaceableContactIsKeptWithItsReason() async throws {
        let h = DigitalLinkHarness()
        let document = potaDocument()
        h.link.attach(sink(document, contest: try pota))
        await h.linked()
        await h.datagram(WSJTXWire.logged(hz: 14_999_000, timeOff: timeOff))
        XCTAssertTrue(document.log.qsos.isEmpty)
        XCTAssertEqual(h.link.unlogged.first?.call, "K1ABC")
        XCTAssertEqual(h.link.unlogged.first?.reason, DigitalContact.Refusal.noBand(hz: 14_999_000).reason)
        h.link.stop()
    }

    func testNoticeFollowsTheSinkAndTheMode() async throws {
        let h = DigitalLinkHarness()
        await h.linked()
        XCTAssertNil(h.link.notice, "no log, no notice")
        let tqp = try PartyLowering.lower(XCTUnwrap(PartyCatalog.party(id: "tqp")))
        let document = LogDocument()
        var log = ContestLog(partyID: "tqp", myLocation: .outOfState(location: "OK"))
        log.station.callsign = "KE5CW"
        document.log = log
        h.link.attach(sink(document, contest: tqp, name: "Texas QSO Party"))
        XCTAssertEqual(h.link.notice, "Texas QSO Party: FT8 contacts log as received and earn no credit")
        await h.datagram(WSJTXWire.status(mode: "FT4"))
        XCTAssertEqual(h.link.notice, "Texas QSO Party: FT4 contacts log as received and earn no credit")
        h.link.attach(sink(heldPotaDocument(),contest: try pota))
        XCTAssertNil(h.link.notice)
        h.link.attach(nil)
        XCTAssertNil(h.link.notice)
        h.link.stop()
    }

    // MARK: The contact line's state

    /// What a station sends to this station's call is kept, one message per
    /// sender, for the contact line; other stations' traffic is not, and
    /// WSJT-X's Clear empties it with the list.
    func testMessagesAddressedToThisStationAreKeptOnePerSender() async {
        let h = DigitalLinkHarness()
        await h.linked()
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("CQ K1ABC FN42")))
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("W1AW K1ABC -05")))
        XCTAssertTrue(h.link.addressedToMe.isEmpty, "a CQ and someone else's contact are not to this station")
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("KE5CW K1ABC -09", timeMs: 66_135_000)))
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("KE5CW W1AW FN31", timeMs: 66_135_000)))
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("KE5CW K1ABC RR73", timeMs: 66_165_000)))
        XCTAssertEqual(h.link.addressedToMe, [
            DigitalProgress.Heard(from: "W1AW", timeMs: 66_135_000, message: "KE5CW W1AW FN31"),
            DigitalProgress.Heard(from: "K1ABC", timeMs: 66_165_000, message: "KE5CW K1ABC RR73"),
        ])
        await h.datagram(WSJTXWire.clear())
        XCTAssertTrue(h.link.addressedToMe.isEmpty)
        h.link.stop()
    }

    func testNoMoreSendersAreKeptThanTheLimit() async {
        let h = DigitalLinkHarness()
        await h.linked()
        for n in 0..<(DigitalProgress.heardLimit + 4) {
            await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("KE5CW K\(n % 10)AB\(n / 10) -09")))
        }
        XCTAssertEqual(h.link.addressedToMe.count, DigitalProgress.heardLimit)
        XCTAssertEqual(h.link.addressedToMe.last?.from, "K9AB1")
        h.link.stop()
    }

    /// A logged contact is noted for the contact line — in the log or not —
    /// and what that station sent during it is put behind it. The note lasts
    /// through the 73 that logged it and goes when WSJT-X starts on something
    /// else.
    func testALoggedContactIsNotedUntilWSJTXMovesOn() async throws {
        let h = DigitalLinkHarness()
        let document = potaDocument()
        h.link.attach(sink(document, contest: try pota))
        await h.linked()
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("KE5CW K1ABC R-09")))
        await h.datagram(WSJTXWire.status(dxCall: "K1ABC", txEnabled: true, transmitting: true,
                                          txMessage: "K1ABC KE5CW 73"))
        XCTAssertNil(h.link.loggedNote)
        await h.datagram(WSJTXWire.logged(timeOff: timeOff))
        XCTAssertEqual(h.link.loggedNote, DigitalProgress.Logged(call: "K1ABC", inLog: true))
        XCTAssertTrue(h.link.addressedToMe.isEmpty)
        await h.datagram(WSJTXWire.status(dxCall: "K1ABC", txEnabled: true, transmitting: true,
                                          txMessage: "K1ABC KE5CW 73"))
        await h.datagram(WSJTXWire.status(dxCall: "K1ABC", txEnabled: true, transmitting: false,
                                          txMessage: "K1ABC KE5CW 73"))
        XCTAssertNotNil(h.link.loggedNote, "still the same contact's 73")
        await h.datagram(WSJTXWire.status(dxCall: "K1ABC", txEnabled: true, transmitting: true,
                                          txMessage: "CQ KE5CW EM10"))
        XCTAssertNil(h.link.loggedNote, "the next CQ puts the logged contact behind it")
        h.link.stop()
    }

    /// The board's park goes on the row, on the contact line and into the
    /// colour's probe; a station the board does not name gets none.
    func testAContactTakesTheParkTheBoardNames() async throws {
        let h = DigitalLinkHarness()
        let document = potaDocument()
        var probed: [String: [String]?] = [:]
        var sink = sink(document, contest: try pota, worked: { probed[$0.call] = $0.theirPotaRefs; return false })
        sink.recentPark = { call, _, _ in call == "K1ABC" ? "US-3051" : nil }
        h.link.attach(sink)
        await h.linked()
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("CQ K1ABC FN42")))
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("CQ W9XYZ EN52")))
        XCTAssertEqual(probed["K1ABC"], ["US-3051"])
        XCTAssertEqual(probed["W9XYZ"], .some(nil))
        await h.datagram(WSJTXWire.logged(timeOff: timeOff))
        XCTAssertEqual(h.link.loggedNote, DigitalProgress.Logged(call: "K1ABC", inLog: true, park: "US-3051"))
        await h.datagram(WSJTXWire.logged(call: "W9XYZ", timeOff: timeOff))
        XCTAssertEqual(document.log.qsos.map(\.theirPotaRefs), [["US-3051"], nil])
        h.link.stop()
    }

    func testAContactKeptUnloggedIsNotedAsNotInALogHere() async {
        let h = DigitalLinkHarness()
        await h.linked()
        await h.datagram(WSJTXWire.logged(timeOff: timeOff))
        XCTAssertEqual(h.link.loggedNote, DigitalProgress.Logged(call: "K1ABC", inLog: false))
        h.link.stop()
        XCTAssertNil(h.link.loggedNote, "a stopped link says nothing")
    }

    // MARK: Untrusted input and late arrivals

    func testMalformedTruncatedAndOversizedDatagramsChangeNothing() async {
        let h = DigitalLinkHarness()
        h.link.start(.init())
        let good = WSJTXWire.heartbeat()
        let bad: [Data] = [
            Data(),
            Data([0xDE, 0xAD]),
            Data(good.prefix(good.count - 3)),
            Data(repeating: 0xFF, count: 70_000),
            WSJTXWire.decode(WSJTXWire.decodeValue("CQ K1ABC FN42")).prefix(30),
        ]
        for data in bad { await h.datagram(Data(data)) }
        XCTAssertEqual(h.link.phase, .listening)
        XCTAssertNil(h.link.status)
        XCTAssertTrue(h.link.list.entries.isEmpty)
        XCTAssertTrue(h.link.ignoredInstances.isEmpty)
        h.link.haltTransmit()
        XCTAssertEqual(h.udp.sent.count, 0, "no peer was learned from garbage")
        h.link.stop()
    }

    func testADatagramArrivingAfterStopIsIgnored() async throws {
        let h = DigitalLinkHarness()
        let document = potaDocument()
        h.link.attach(sink(document, contest: try pota))
        h.link.start(.init())
        let late = try XCTUnwrap(h.udp.onDatagram)
        h.link.stop()
        late(WSJTXWire.heartbeat(), WSJTXWire.peer)
        late(WSJTXWire.logged(timeOff: timeOff), WSJTXWire.peer)
        await h.settle()
        XCTAssertEqual(h.link.phase, .off)
        XCTAssertTrue(document.log.qsos.isEmpty)
        XCTAssertTrue(h.link.unlogged.isEmpty)
    }

    func testWSJTXClosingUnlinks() async {
        let h = DigitalLinkHarness()
        await h.linked()
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("CQ K1ABC FN42")))
        await h.datagram(WSJTXWire.close())
        XCTAssertEqual(h.link.phase, .listening)
        XCTAssertNil(h.link.status)
        XCTAssertTrue(h.link.list.entries.isEmpty)
        h.link.stop()
    }

    // MARK: Highlights in WSJT-X's Band Activity pane

    /// A Highlight Callsign datagram read back: the call and its background
    /// (nil = an invalid QColor, a clear). Read field by field in the header's
    /// order, independent of the encoder.
    private struct SentHighlight: Equatable {
        let call: String
        let background: WSJTXColor?
    }

    private func highlights(_ sent: [(Data, UDPPeer)]) -> [SentHighlight] {
        sent.compactMap { data, _ in
            var r = QtDataStreamReader(data)
            guard (try? r.uint32()) != nil, (try? r.uint32()) != nil, (try? r.uint32()) == 13,
                  (try? r.utf8()) != nil, let call = try? r.utf8(), let spec = try? r.uint8() else { return nil }
            var words: [UInt16] = []
            for _ in 0..<5 {
                guard let hi = try? r.uint8(), let lo = try? r.uint8() else { return nil }
                words.append(UInt16(hi) << 8 | UInt16(lo))
            }
            return SentHighlight(call: call, background: spec == 0 ? nil
                                 : WSJTXColor(red: words[1], green: words[2], blue: words[3]))
        }
    }

    /// The calls WSJT-X would hold highlighted after each datagram, replayed.
    private func activeCounts(_ sent: [SentHighlight]) -> [Int] {
        var active: Set<String> = []
        return sent.map { h in
            if h.call == WSJTXCommand.clearAllCallsign { active = [] }
            else if h.background == nil { active.remove(h.call) }
            else { active.insert(h.call) }
            return active.count
        }
    }

    func testEachListedCallerIsHighlightedOncePerStatusChange() async throws {
        let h = DigitalLinkHarness()
        let document = potaDocument()
        h.link.attach(sink(document, contest: try pota, worked: { probe in
            document.log.qsos.contains { $0.call == probe.call && $0.band == probe.band }
        }))
        await h.linked()
        let blue = SpotStatus.unworked.highlight.background
        let grey = SpotStatus.worked.highlight.background

        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("CQ K1ABC FN42")))
        XCTAssertEqual(highlights(h.udp.sent), [SentHighlight(call: "K1ABC", background: blue)])

        // Decoded again next period, and a second caller: only the newcomer is sent.
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("CQ K1ABC FN42", timeMs: 66_150_000)))
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("CQ W9XYZ EN52", timeMs: 66_150_000)))
        XCTAssertEqual(highlights(h.udp.sent), [SentHighlight(call: "K1ABC", background: blue),
                                                SentHighlight(call: "W9XYZ", background: blue)])

        // K1ABC is worked: one datagram for the one call whose colour changed.
        document.append(qsos: [QSO(call: "K1ABC", band: .m20, modeClass: .digital, rawMode: "FT8",
                                   sent: [:], rcvd: [:])], undoManager: nil)
        await h.settle()
        XCTAssertEqual(highlights(h.udp.sent).dropFirst(2), [SentHighlight(call: "K1ABC", background: grey)])

        // A restatus that changes nothing sends nothing.
        await h.datagram(WSJTXWire.status())
        h.link.attach(sink(document, contest: try pota, worked: { probe in
            document.log.qsos.contains { $0.call == probe.call && $0.band == probe.band }
        }))
        XCTAssertEqual(highlights(h.udp.sent).count, 3)

        // The list emptied: both callers' highlights cleared.
        await h.datagram(WSJTXWire.clear())
        XCTAssertEqual(highlights(h.udp.sent).dropFirst(3).sorted { $0.call < $1.call },
                       [SentHighlight(call: "K1ABC", background: nil), SentHighlight(call: "W9XYZ", background: nil)])
        XCTAssertTrue(h.udp.sent.allSatisfy { $0.1 == WSJTXWire.peer })
        h.link.stop()
    }

    func testNoHighlightWithoutALogToJudgeBy() async {
        let h = DigitalLinkHarness()
        await h.linked()
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("CQ K1ABC FN42")))
        XCTAssertEqual(h.link.list.entries.count, 1)
        XCTAssertEqual(highlights(h.udp.sent), [], "no log: the list's blue is a default, not a verdict")
        h.link.stop()
    }

    /// A listener that notes any send made after it was closed.
    private final class CloseOrderUDP: UDPListening, @unchecked Sendable {
        let inner = FakeUDPListener()
        private(set) var sentAfterClose = 0
        var onDatagram: (@Sendable (Data, UDPPeer) -> Void)? {
            get { inner.onDatagram }
            set { inner.onDatagram = newValue }
        }
        func send(_ data: Data, to peer: UDPPeer) {
            if inner.isClosed { sentAfterClose += 1 }
            inner.send(data, to: peer)
        }
        func close() { inner.close() }
    }

    func testStopClearsHighlights() async throws {
        let h = DigitalLinkHarness()
        let udp = CloseOrderUDP()
        h.link.makeUDP = { _ in udp }
        h.link.attach(sink(heldPotaDocument(),contest: try pota))
        h.link.start(.init())   // not running: launched, so stop also closes it
        for data in [WSJTXWire.heartbeat(), WSJTXWire.status(),
                     WSJTXWire.decode(WSJTXWire.decodeValue("CQ K1ABC FN42"))] {
            udp.inner.receive(data, from: WSJTXWire.peer)
            await h.settle()
        }
        XCTAssertEqual(highlights(udp.inner.sent).count, 1)
        h.link.stop()
        let afterDecode = Array(udp.inner.sent.dropFirst())
        XCTAssertEqual(highlights(afterDecode), [SentHighlight(call: "K1ABC", background: nil),
                                                 SentHighlight(call: WSJTXCommand.clearAllCallsign, background: nil)])
        XCTAssertEqual(afterDecode.last?.0, WSJTXCommand.close(id: "WSJT-X").encoded(schema: 3),
                       "the clears go before Close, which stays last")
        XCTAssertEqual(udp.sentAfterClose, 0, "everything went out before the listener closed")
        XCTAssertTrue(udp.inner.isClosed)
    }

    /// One ordered record of what reached the radio and what went to WSJT-X.
    private final class Sequence: @unchecked Sendable {
        private let lock = NSLock()
        private var entries: [String] = []
        var all: [String] { lock.withLock { entries } }
        func note(_ s: String) { lock.withLock { entries.append(s) } }
    }

    /// Keyable over CAT; notes each key change in the shared sequence.
    private final class SequenceDriver: TransmitControlCapable, @unchecked Sendable {
        let sequence: Sequence
        init(_ sequence: Sequence) { self.sequence = sequence }
        var onStateChange: (@Sendable (RadioState) -> Void)?
        var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
        func start(transport: any SerialTransport) {}
        func stop() {}
        func setFrequency(hz: Int) {}
        func setMode(rawMode: String) {}
        func setKeyerSpeed(wpm: Int) {}
        func setTransmit(_ on: Bool) { sequence.note(on ? "key" : "unkey") }
    }

    /// A UDP listener that notes each datagram sent, by type (and call, for a
    /// highlight), in the shared sequence.
    private final class SequenceUDP: UDPListening, @unchecked Sendable {
        let inner = FakeUDPListener()
        let sequence: Sequence
        init(_ sequence: Sequence) { self.sequence = sequence }
        var onDatagram: (@Sendable (Data, UDPPeer) -> Void)? {
            get { inner.onDatagram }
            set { inner.onDatagram = newValue }
        }
        func send(_ data: Data, to peer: UDPPeer) {
            var r = QtDataStreamReader(data)
            _ = try? r.uint32()
            _ = try? r.uint32()
            let type = (try? r.uint32()) ?? 0
            _ = try? r.utf8()
            let label: String
            switch type {
            case 13: label = "highlight \((try? r.utf8()) ?? "?")"
            case 14: label = "switch \((try? r.utf8()) ?? "?")"
            case 6: label = "close"
            default: label = "type \(type)"
            }
            sequence.note(inner.isClosed ? "\(label) AFTER CLOSE" : label)
            inner.send(data, to: peer)
        }
        func close() {
            sequence.note("udp closed")
            inner.close()
        }
    }

    func testStopUnkeysThenClearsHighlightsThenSwitchesBackThenCloses() async throws {
        let sequence = Sequence()
        let radio = DigitalLinkRadioTests.connectedRadio(SequenceDriver(sequence))
        defer { radio.disconnect() }
        radio.driverDidReportState(RadioState(frequencyHz: 14_074_000, rawMode: "RTTY", isTransmitting: false))
        let h = DigitalLinkHarness(radio: radio)
        let udp = SequenceUDP(sequence)
        h.link.makeUDP = { _ in udp }
        h.link.attach(sink(heldPotaDocument(),contest: try pota))
        h.link.start(.init(configuration: "QSOPartyLogger"))   // not running: launched, so Close at the end
        for data in [WSJTXWire.heartbeat(), WSJTXWire.status(configuration: "Default"),
                     WSJTXWire.decode(WSJTXWire.decodeValue("CQ K1ABC FN42"))] {
            udp.inner.receive(data, from: WSJTXWire.peer)
            await h.settle()
        }
        // WSJT-X, through this app, keys the radio.
        h.tcp.connect()
        await h.settle()
        h.tcp.receive(Data("<command:5>CmdTX<parameters:0>".utf8))
        await h.settle()
        XCTAssertEqual(sequence.all, ["switch QSOPartyLogger", "highlight K1ABC", "key"])

        h.link.stop()
        XCTAssertEqual(Array(sequence.all.dropFirst(3)), [
            "unkey",
            "highlight K1ABC",
            "highlight \(WSJTXCommand.clearAllCallsign)",
            "switch Default",
            "close",
            "udp closed",
        ])
    }

    /// What this proves is the bound as WSJT-X sees it: replaying every
    /// datagram sent, no more than 100 are ever active. The list holds at most
    /// 60 callers, so the cap itself is never reached here and this cannot fail
    /// on it; `testAtTheLimitTheOldestHighlightIsClearedFirst` is the test that
    /// exercises eviction at the limit. The assertions below pin the limit the
    /// link really uses to the header's 100.
    func testNoMoreThanAHundredActiveHighlights() async throws {
        XCTAssertEqual(DigitalLink.highlightLimit, 100, "NetworkMessage.hpp: \"no more than 100\"")
        let h = DigitalLinkHarness()
        XCTAssertEqual(h.link.highlightLimit, 100, "a link starts with the header's limit")
        h.link.attach(sink(heldPotaDocument(),contest: try pota))
        await h.linked()
        for i in 0..<150 {
            await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("CQ W\(i)XX", timeMs: 66_135_000 + UInt32(i / 10) * 15_000)))
        }
        let counts = activeCounts(highlights(h.udp.sent))
        XCTAssertLessThanOrEqual(counts.max() ?? 0, DigitalLink.highlightLimit)
        XCTAssertEqual(counts.last, h.link.list.entries.count, "exactly the listed callers stay highlighted")
        h.link.stop()
    }

    func testAtTheLimitTheOldestHighlightIsClearedFirst() async throws {
        let h = DigitalLinkHarness()
        h.link.highlightLimit = 2
        h.link.attach(sink(heldPotaDocument(),contest: try pota))
        await h.linked()
        for call in ["K1AAA", "K1BBB", "K1CCC"] {
            await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("CQ \(call)")))
        }
        let blue = SpotStatus.unworked.highlight.background
        XCTAssertEqual(highlights(h.udp.sent), [
            SentHighlight(call: "K1AAA", background: blue),
            SentHighlight(call: "K1BBB", background: blue),
            SentHighlight(call: "K1AAA", background: nil),
            SentHighlight(call: "K1CCC", background: blue),
        ])
        XCTAssertEqual(activeCounts(highlights(h.udp.sent)).max(), 2)
        h.link.stop()
    }
}
