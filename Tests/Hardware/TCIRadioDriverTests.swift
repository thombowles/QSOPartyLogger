import XCTest
@testable import QSOPartyLogger

/// The TCI driver over a mock transport: every byte it writes, and what it
/// makes of what a server sends.
///
/// Nothing here was captured from a running server. The initial-state burst
/// is **constructed** from the order and spelling in AetherSDR's
/// `src/core/TciProtocol.cpp` lines 361–556 at commit 0bd3a8f373 (see
/// `docs/research/tci_sources.md`); the WebSocket bytes are RFC 6455's own
/// examples (§1.3 key and accept, §5.7 frames).
final class TCIRadioDriverTests: XCTestCase {

    // MARK: Fixtures

    /// RFC 6455 §1.3's example key, and §5.7's example masking key.
    static let key = "dGhlIHNhbXBsZSBub25jZQ=="
    static let mask: [UInt8] = [0x37, 0xfa, 0x21, 0x3d]

    /// What AetherSDR sends a new client, unasked. Two slices: A on 20 m CW,
    /// B on 40 m LSB, and B has focus.
    static let initialState = [
        "protocol:ExpertSDR3,2.1;device:AetherSDR;receive_only:false;trx_count:2;channels_count:2;",
        "modulations_list:usb,lsb,cw,cwr,am,sam,dsb,fm,nfm,digu,digl,rtty;",
        "vfo:0,0,14025000;vfo:0,1,14025000;modulation:0,cw;vfo:1,0,7030000;vfo:1,1,7030000;modulation:1,lsb;",
        "trx:0,false;trx:1,false;active_slice:1,B;audio_samplerate:48000;start;ready;",
    ].joined()

    /// A TCP-shaped mock that plays the server: records what the client
    /// writes and feeds it bytes as a socket would.
    final class MockTCITransport: NetworkTransport, @unchecked Sendable {
        var isOpen = true
        var onReceive: (@Sendable (Data) -> Void)?
        let hostName = "10.0.0.5"
        let port: UInt16 = 50001
        private let lock = NSLock()
        private var written: [Data] = []

        func open(baudRate: Int) throws {}
        func close() { isOpen = false }
        func set(line: SerialLine, active: Bool) {}
        func write(_ data: Data) { lock.withLock { written.append(data) } }

        /// Every write, in order — the upgrade request first.
        var writes: [Data] { lock.withLock { written } }

        /// The WebSocket frames the client wrote: everything but the HTTP request.
        var clientFrames: [Data] { writes.filter { !$0.starts(with: Data("GET ".utf8)) } }

        /// The client's frames, unmasked and decoded.
        var clientMessages: [TCIWebSocket.Message] {
            var decoder = TCIWebSocket.Decoder()
            return clientFrames.flatMap { decoder.feed($0) }
        }

        /// The text the client sent, one entry per frame.
        var clientTexts: [String] {
            clientMessages.compactMap { if case .text(let text) = $0 { text } else { nil } }
        }

        func clearWritten() { lock.withLock { written = [] } }

        static func upgradeResponse(key: String) -> Data {
            Data([
                "HTTP/1.1 101 Switching Protocols",
                "Upgrade: websocket",
                "Connection: Upgrade",
                "Sec-WebSocket-Accept: \(TCIWebSocket.acceptValue(forKey: key))",
                "",
                "",
            ].joined(separator: "\r\n").utf8)
        }

        /// An unmasked frame, as a server sends it (RFC 6455 §5.1: "A server
        /// MUST NOT mask any frames that it sends to the client").
        static func serverFrame(_ opcode: TCIWebSocket.Opcode, _ payload: Data) -> Data {
            var frame = Data([0x80 | opcode.rawValue])
            if payload.count <= 125 {
                frame.append(UInt8(payload.count))
            } else {
                frame.append(126)
                frame.append(UInt8(payload.count >> 8))
                frame.append(UInt8(payload.count & 0xFF))
            }
            frame.append(payload)
            return frame
        }

        func serverAccepts(key: String) { onReceive?(Self.upgradeResponse(key: key)) }
        func serverSends(text: String) { onReceive?(Self.serverFrame(.text, Data(text.utf8))) }
        func serverSends(raw: Data) { onReceive?(raw) }
    }

    /// Collects what the driver reports, from whatever queue it reports on.
    final class Reports: @unchecked Sendable {
        private let lock = NSLock()
        private var _states: [RadioState] = []
        private var _speeds: [Int] = []
        func add(_ state: RadioState) { lock.withLock { _states.append(state) } }
        func add(_ wpm: Int) { lock.withLock { _speeds.append(wpm) } }
        func add(_ play: Int, _ event: TransmitAudioEvent) {
            lock.withLock { _events.append(event); _plays.append(play) }
        }
        private var _events: [TransmitAudioEvent] = []
        private var _plays: [Int] = []
        var states: [RadioState] { lock.withLock { _states } }
        var speeds: [Int] { lock.withLock { _speeds } }
        var events: [TransmitAudioEvent] { lock.withLock { _events } }
        /// The play number each event in `events` named.
        var plays: [Int] { lock.withLock { _plays } }

        private var _received: [[Float]] = []
        private var _receiveEvents: [ReceiveAudioEvent] = []
        func addReceived(_ samples: [Float]) { lock.withLock { _received.append(samples) } }
        func add(_ event: ReceiveAudioEvent) { lock.withLock { _receiveEvents.append(event) } }
        /// Each delivery of receive audio, in order.
        var received: [[Float]] { lock.withLock { _received } }
        var receiveEvents: [ReceiveAudioEvent] { lock.withLock { _receiveEvents } }
    }

    /// A clock the test moves by hand.
    final class Clock: @unchecked Sendable {
        private let lock = NSLock()
        private var date = Date(timeIntervalSince1970: 1_800_000_000)
        var now: Date { lock.withLock { date } }
        func advance(_ seconds: TimeInterval) { lock.withLock { date = date.addingTimeInterval(seconds) } }
    }

    private struct Rig {
        let driver: TCIRadioDriver
        let transport: MockTCITransport
        let reports: Reports
        let clock: Clock
    }

    /// A driver with the RFC's key and mask and a hand-moved clock, not yet
    /// started. The speed timer is set far out so that only a test that asks
    /// for it sees a timed read.
    private func makeRig() -> Rig {
        let rig = Rig(driver: TCIRadioDriver(), transport: MockTCITransport(), reports: Reports(), clock: Clock())
        rig.driver.makeHandshakeKey = { Self.key }
        rig.driver.makeMaskKey = { Self.mask }
        rig.driver.now = { [clock = rig.clock] in clock.now }
        rig.driver.speedReadInterval = 3600
        rig.driver.onStateChange = { [reports = rig.reports] in reports.add($0) }
        rig.driver.onKeyerSpeedChange = { [reports = rig.reports] in reports.add($0) }
        rig.driver.onTransmitAudioEvent = { [reports = rig.reports] in reports.add($0, $1) }
        rig.driver.onReceiveAudio = { [reports = rig.reports] in reports.addReceived($0) }
        rig.driver.onReceiveAudioEvent = { [reports = rig.reports] in reports.add($0) }
        addTeardownBlock { [driver = rig.driver] in driver.stop() }
        return rig
    }

    /// Started and upgraded; nothing sent by the server yet.
    private func connectedDriver() -> Rig {
        let rig = makeRig()
        rig.driver.start(transport: rig.transport)
        rig.transport.serverAccepts(key: Self.key)
        return rig
    }

    /// Upgraded, the initial state delivered, and the writes so far forgotten.
    private func readyDriver() -> Rig {
        let rig = connectedDriver()
        rig.transport.serverSends(text: Self.initialState)
        rig.transport.clearWritten()
        return rig
    }

    // MARK: Connecting

    func testStartWritesOnlyTheUpgradeRequest() {
        let rig = makeRig()
        rig.driver.start(transport: rig.transport)
        XCTAssertEqual(rig.transport.writes,
                       [TCIWebSocket.upgradeRequest(host: "10.0.0.5", port: 50001, key: Self.key)])
    }

    func testCommandsBeforeTheUpgradeAreDropped() {
        let rig = makeRig()
        rig.driver.start(transport: rig.transport)
        rig.driver.setFrequency(hz: 14_030_000)
        rig.driver.setKeyerSpeed(wpm: 28)
        rig.driver.sendInternalKeyerText("CQ")
        rig.driver.readSpeedNow()
        XCTAssertEqual(rig.transport.writes.count, 1)
    }

    func testWrongAcceptLeavesTheRadioSilent() {
        let rig = makeRig()
        rig.driver.start(transport: rig.transport)
        rig.transport.serverSends(raw: MockTCITransport.upgradeResponse(key: "bm90IHRoZSBrZXkgd2Ugc2VudA=="))
        rig.transport.serverSends(text: Self.initialState)
        rig.driver.setFrequency(hz: 14_030_000)
        XCTAssertEqual(rig.reports.states, [])
        XCTAssertEqual(rig.transport.writes.count, 1, "nothing follows a refused upgrade")
    }

    func testAnHTTPErrorLeavesTheRadioSilent() {
        let rig = makeRig()
        rig.driver.start(transport: rig.transport)
        rig.transport.serverSends(raw: Data("HTTP/1.1 400 Bad Request\r\nContent-Length: 0\r\n\r\n".utf8))
        rig.transport.serverSends(text: Self.initialState)
        XCTAssertEqual(rig.reports.states, [])
        XCTAssertEqual(rig.transport.writes.count, 1)
    }

    /// A TCI server speaks first, so its state can share a TCP read with the 101.
    func testStateSharingTheReadWithThe101IsNotLost() {
        let rig = makeRig()
        rig.driver.start(transport: rig.transport)
        rig.transport.serverSends(raw: MockTCITransport.upgradeResponse(key: Self.key)
                                  + MockTCITransport.serverFrame(.text, Data(Self.initialState.utf8)))
        XCTAssertEqual(rig.reports.states.last,
                       RadioState(frequencyHz: 7_030_000, rawMode: "LSB", isTransmitting: false))
    }

    /// And the 101 itself can arrive in pieces.
    func testASplitUpgradeResponseStillUpgrades() {
        let rig = makeRig()
        rig.driver.start(transport: rig.transport)
        let response = MockTCITransport.upgradeResponse(key: Self.key)
        rig.transport.serverSends(raw: response.prefix(20))
        rig.transport.serverSends(raw: response.dropFirst(20))
        rig.transport.serverSends(text: Self.initialState)
        XCTAssertEqual(rig.reports.states.last,
                       RadioState(frequencyHz: 7_030_000, rawMode: "LSB", isTransmitting: false))
    }

    // MARK: State

    /// The burst names receiver 0 before it names the focus, so receiver 0 is
    /// what the app sees for the instant in between; what it is left on is
    /// the receiver with focus.
    func testInitialStatePublishesTheFocusedReceiver() {
        let rig = connectedDriver()
        rig.transport.serverSends(text: Self.initialState)
        XCTAssertEqual(rig.reports.states, [
            RadioState(frequencyHz: 14_025_000, rawMode: "CW", isTransmitting: false),
            RadioState(frequencyHz: 7_030_000, rawMode: "LSB", isTransmitting: false),
        ])
        XCTAssertEqual(rig.driver.followedReceiver, 1)
    }

    func testWithoutActiveSliceReceiverZeroIsFollowed() {
        let rig = connectedDriver()
        rig.transport.serverSends(text: Self.initialState.replacingOccurrences(of: "active_slice:1,B;", with: ""))
        XCTAssertEqual(rig.reports.states,
                       [RadioState(frequencyHz: 14_025_000, rawMode: "CW", isTransmitting: false)])
        XCTAssertEqual(rig.driver.followedReceiver, 0)
    }

    func testFocusChangeSwitchesReceiver() {
        let rig = readyDriver()
        rig.transport.serverSends(text: "active_slice:0,A;")
        XCTAssertEqual(rig.reports.states.last,
                       RadioState(frequencyHz: 14_025_000, rawMode: "CW", isTransmitting: false))
        XCTAssertEqual(rig.driver.followedReceiver, 0)
    }

    func testFrequencyAndModeChangesOnTheFollowedReceiverPublish() {
        let rig = readyDriver()
        rig.transport.serverSends(text: "VFO:1,0,7035500;")
        rig.transport.serverSends(text: "Modulation:1,CW;")
        XCTAssertEqual(rig.reports.states.suffix(2), [
            RadioState(frequencyHz: 7_035_500, rawMode: "LSB", isTransmitting: false),
            RadioState(frequencyHz: 7_035_500, rawMode: "CW", isTransmitting: false),
        ])
    }

    func testVFOBIsIgnored() {
        let rig = readyDriver()
        let before = rig.reports.states
        rig.transport.serverSends(text: "vfo:1,1,7100000;")
        XCTAssertEqual(rig.reports.states, before)
    }

    // MARK: Which modes a recording may key in (the gate, 2026-12-17)

    /// Every phone mode the banked names hold — TCI 2.1's examples (`AM`,
    /// `LSB`, `USB`, `FM`, `NFM`) and AetherSDR's list (`usb`, `lsb`, `am`,
    /// `sam`, `fm`, `nfm`) — reaches the app as one of its voice modes
    /// through the driver's own reading of `modulation:`, and the app's gate
    /// lets a recording key in it. The direct Flex connection says the same
    /// of the same radio's modes. USB and LSB — the operator's SSB — exactly
    /// as before.
    func testEveryPhoneModeTheServerReportsIsAVoiceMode() {
        for (server, app) in [("usb", "USB"), ("lsb", "LSB"), ("USB", "USB"), ("LSB", "LSB"),
                              ("am", "AM"), ("sam", "AM"), ("fm", "FM"), ("nfm", "FM"), ("NFM", "FM")] {
            let rig = readyDriver()
            rig.transport.serverSends(text: "modulation:1,cw;modulation:1,\(server);")
            XCTAssertEqual(rig.reports.states.last?.rawMode, app, server)
            XCTAssertEqual(rig.reports.states.last?.modeClass, .phone, server)
            XCTAssertNil(RadioController.recordingModeReason(rawMode: rig.reports.states.last?.rawMode), server)
        }
    }

    /// CW and the data modes are not phone. `dsb` is on AetherSDR's list
    /// but no banked page says what it is, and the direct Flex connection's
    /// banked list does not have it: left as the server names it, and
    /// refused, on both connections. `wfm` is on no banked list.
    func testNoOtherModeTheServerReportsIsAVoiceMode() {
        for server in ["cw", "cwr", "digu", "digl", "rtty", "dsb", "wfm"] {
            let rig = readyDriver()
            rig.transport.serverSends(text: "modulation:1,usb;modulation:1,\(server);")
            XCTAssertNotEqual(rig.reports.states.last?.modeClass, .phone, server)
            XCTAssertNotNil(RadioController.recordingModeReason(rawMode: rig.reports.states.last?.rawMode),
                            server)
        }
    }

    func testAnotherReceiversChangesDoNotPublish() {
        let rig = readyDriver()
        let before = rig.reports.states
        rig.transport.serverSends(text: "vfo:0,0,14050000;modulation:0,usb;")
        XCTAssertEqual(rig.reports.states, before)
    }

    /// One transmitter behind every receiver: the badge shows it whichever
    /// receiver the server names.
    func testTXBadgeFollowsAnyReceiver() {
        let rig = readyDriver()
        rig.transport.serverSends(text: "trx:0,true;")
        XCTAssertEqual(rig.reports.states.last,
                       RadioState(frequencyHz: 7_030_000, rawMode: "LSB", isTransmitting: true))
        rig.transport.serverSends(text: "trx:0,false;")
        XCTAssertEqual(rig.reports.states.last?.isTransmitting, false)
    }

    func testUnchangedStateIsNotRepublished() {
        let rig = readyDriver()
        let before = rig.reports.states.count
        rig.transport.serverSends(text: "vfo:1,0,7030000;modulation:1,lsb;trx:1,false;active_slice:1,B;")
        XCTAssertEqual(rig.reports.states.count, before)
    }

    func testMalformedCommandsAreIgnored() {
        let rig = readyDriver()
        let before = rig.reports.states
        for text in ["vfo:1,0,abc;", "vfo:;", "vfo:1,0;", "vfo:-1,0,7000000;", "vfo:99999,0,7000000;",
                     "vfo:1,0,-5;", "modulation:9;", "modulation:x,cw;", "active_slice:x,A;", "active_slice:;",
                     "trx:1;", "trx:x,true;", ";;;", ":", "nonsense", "unknown_command:1,2,3;"] {
            rig.transport.serverSends(text: text)
        }
        // A text frame that is not UTF-8.
        rig.transport.serverSends(raw: MockTCITransport.serverFrame(.text, Data([0xFF, 0xFE, 0x3B])))
        // A binary frame too short to be anything.
        rig.transport.serverSends(raw: MockTCITransport.serverFrame(.binary, Data([1, 2, 3])))
        XCTAssertEqual(rig.reports.states, before)
        XCTAssertEqual(rig.driver.followedReceiver, 1)
        // And the connection is still good.
        rig.driver.setFrequency(hz: 7_040_000)
        XCTAssertEqual(rig.transport.clientTexts.last, "vfo:1,0,7040000;")
    }

    /// A binary frame claiming 2 GB: refused before anything is buffered for
    /// it, and the stream is not trusted afterwards.
    func testOversizeFrameStopsTheDriverQuietly() {
        let rig = readyDriver()
        rig.transport.serverSends(raw: Data([0x82, 0x7F, 0, 0, 0, 0, 0x80, 0, 0, 0]))
        rig.transport.serverSends(text: "vfo:1,0,7100000;")
        rig.driver.setFrequency(hz: 7_040_000)
        rig.driver.readSpeedNow()
        XCTAssertEqual(rig.transport.clientTexts, [])
        XCTAssertEqual(rig.reports.states.last?.frequencyHz, 7_030_000)
    }

    // MARK: Commands

    func testSetFrequencyBytes() {
        let rig = readyDriver()
        rig.driver.setFrequency(hz: 14_030_000)
        XCTAssertEqual(rig.transport.clientTexts, ["vfo:1,0,14030000;"])
    }

    /// The whole frame, not only its text: FIN + text, masked, the RFC's key.
    func testACommandIsOneMaskedTextFrame() {
        let rig = readyDriver()
        rig.driver.sendCommand("ready;")
        XCTAssertEqual(rig.transport.clientFrames,
                       [TCIWebSocket.frame(.text, payload: Data("ready;".utf8), maskKey: Self.mask)])
        XCTAssertEqual(rig.transport.clientFrames.first?.prefix(6), Data([0x81, 0x86, 0x37, 0xfa, 0x21, 0x3d]))
    }

    func testSetModeResolvesSSBByFrequency() {
        let rig = readyDriver()
        rig.driver.setMode(rawMode: "SSB")
        XCTAssertEqual(rig.transport.clientTexts, ["modulation:1,lsb;"])
        rig.transport.serverSends(text: "active_slice:0,A;")
        rig.driver.setMode(rawMode: "SSB")
        XCTAssertEqual(rig.transport.clientTexts.last, "modulation:0,usb;")
    }

    func testSetModeNamesTheServersOwnModes() {
        let rig = readyDriver()
        rig.driver.setMode(rawMode: "CW")
        rig.driver.setMode(rawMode: "RTTY")
        rig.driver.setMode(rawMode: "FM")
        XCTAssertEqual(rig.transport.clientTexts, ["modulation:1,cw;", "modulation:1,rtty;", "modulation:1,fm;"])
    }

    func testSetModeNotOfferedSendsNothing() {
        let rig = readyDriver()
        rig.driver.setMode(rawMode: "PSK31")
        XCTAssertEqual(rig.transport.clientFrames, [])
        // A mode the app knows but this server does not list.
        rig.transport.serverSends(text: "modulations_list:usb,lsb,cw;")
        rig.driver.setMode(rawMode: "AM")
        XCTAssertEqual(rig.transport.clientFrames, [])
    }

    func testSetKeyerSpeedSendsBothImmediately() {
        let rig = readyDriver()
        rig.driver.setKeyerSpeed(wpm: 28)
        XCTAssertEqual(rig.transport.clientTexts, ["cw_macros_speed:28;", "cw_keyer_speed:28;"])
    }

    func testSetKeyerSpeedIsClamped() {
        let rig = readyDriver()
        rig.driver.setKeyerSpeed(wpm: 99)
        rig.driver.setKeyerSpeed(wpm: 1)
        XCTAssertEqual(rig.transport.clientTexts,
                       ["cw_macros_speed:50;", "cw_keyer_speed:50;", "cw_macros_speed:8;", "cw_keyer_speed:8;"])
    }

    func testSendCWBytesAndCleaning() {
        let rig = readyDriver()
        rig.driver.sendInternalKeyerText("tu k5abc 5nn, tx")
        XCTAssertEqual(rig.transport.clientTexts, ["cw_macros:1,TU K5ABC 5NN TX;"])
    }

    func testCWTextThatCleansToNothingSendsNothing() {
        let rig = readyDriver()
        rig.driver.sendInternalKeyerText(" ;,: ")
        XCTAssertEqual(rig.transport.clientFrames, [])
    }

    func testStopCWBytes() {
        let rig = readyDriver()
        rig.driver.stopInternalKeyer()
        XCTAssertEqual(rig.transport.clientTexts, ["cw_macros_stop;"])
    }

    // MARK: Speed sync

    func testReadySendsOneSpeedRead() {
        let rig = connectedDriver()
        rig.transport.serverSends(text: Self.initialState)
        XCTAssertEqual(rig.transport.clientTexts, ["cw_macros_speed;", "digl_offset;"])
    }

    func testSpeedReplyReportsOnce() {
        let rig = readyDriver()
        rig.transport.serverSends(text: "cw_macros_speed:25;")
        rig.transport.serverSends(text: "cw_macros_speed:25;")
        XCTAssertEqual(rig.reports.speeds, [25])
    }

    func testKeyerSpeedPushAlsoReports() {
        let rig = readyDriver()
        rig.transport.serverSends(text: "cw_keyer_speed:30;")
        XCTAssertEqual(rig.reports.speeds, [30])
    }

    /// A read that crosses the logger's own set would otherwise bounce the
    /// logger back to the speed it just left.
    func testReplyInsideTheGuardIsIgnored() {
        let rig = readyDriver()
        rig.driver.setKeyerSpeed(wpm: 28)
        rig.clock.advance(0.5)
        rig.transport.serverSends(text: "cw_macros_speed:25;")
        XCTAssertEqual(rig.reports.speeds, [])
        rig.clock.advance(1.0)
        rig.transport.serverSends(text: "cw_macros_speed:25;")
        XCTAssertEqual(rig.reports.speeds, [25])
    }

    /// The logger's own speed coming back is not news.
    func testTheLoggersOwnSpeedIsNotReportedBack() {
        let rig = readyDriver()
        rig.driver.setKeyerSpeed(wpm: 28)
        rig.clock.advance(2)
        rig.transport.serverSends(text: "cw_macros_speed:28;")
        XCTAssertEqual(rig.reports.speeds, [])
    }

    func testReadSpeedNowWritesARead() {
        let rig = readyDriver()
        rig.driver.readSpeedNow()
        XCTAssertEqual(rig.transport.clientTexts, ["cw_macros_speed;"])
    }

    func testSpeedOutOfRangeIsIgnored() {
        let rig = readyDriver()
        for text in ["cw_macros_speed:0;", "cw_macros_speed:61;", "cw_macros_speed:abc;", "cw_macros_speed;",
                     "cw_macros_speed:-20;", "cw_keyer_speed:25,30;"] {
            rig.transport.serverSends(text: text)
        }
        XCTAssertEqual(rig.reports.speeds, [])
    }

    /// The read repeats on a timer, and stops with the driver.
    func testSpeedIsReadAgainOnTheTimerUntilStop() {
        let rig = makeRig()
        rig.driver.speedReadInterval = 0.05
        rig.driver.start(transport: rig.transport)
        rig.transport.serverAccepts(key: Self.key)
        rig.transport.serverSends(text: Self.initialState)

        let reads = { rig.transport.clientTexts.filter { $0 == "cw_macros_speed;" }.count }
        let deadline = Date().addingTimeInterval(10)
        while reads() < 3, Date() < deadline { Thread.sleep(forTimeInterval: 0.01) }
        XCTAssertGreaterThanOrEqual(reads(), 3, "the read after ready, then at least two timed ones")

        rig.driver.stop()
        let afterStop = reads()
        Thread.sleep(forTimeInterval: 0.25)
        XCTAssertEqual(reads(), afterStop, "nothing is read once the driver has stopped")
    }

    // MARK: Keep-alive and close

    /// RFC 6455 §5.7's unmasked ping, and the masked pong it gives as the answer.
    func testPingIsAnsweredWithTheSamePayload() {
        let rig = readyDriver()
        rig.transport.serverSends(raw: Data([0x89, 0x05, 0x48, 0x65, 0x6c, 0x6c, 0x6f]))
        XCTAssertEqual(rig.transport.clientFrames,
                       [Data([0x8a, 0x85, 0x37, 0xfa, 0x21, 0x3d, 0x7f, 0x9f, 0x4d, 0x51, 0x58])])
    }

    func testServerCloseIsAnsweredOnceAndStopsCommands() {
        let rig = readyDriver()
        rig.transport.serverSends(raw: Data([0x88, 0x00]))
        rig.transport.serverSends(raw: Data([0x88, 0x00]))
        rig.driver.setFrequency(hz: 7_040_000)
        rig.driver.readSpeedNow()
        XCTAssertEqual(rig.transport.clientFrames, [Data([0x88, 0x80, 0x37, 0xfa, 0x21, 0x3d])])
    }

    func testStopWritesCloseAndIsIdempotent() {
        let rig = readyDriver()
        rig.driver.stop()
        rig.driver.stop()
        rig.driver.setFrequency(hz: 7_040_000)
        XCTAssertEqual(rig.transport.clientFrames, [Data([0x88, 0x80, 0x37, 0xfa, 0x21, 0x3d])])
    }

    func testStopBeforeTheUpgradeWritesNothing() {
        let rig = makeRig()
        rig.driver.start(transport: rig.transport)
        rig.driver.stop()
        XCTAssertEqual(rig.transport.writes.count, 1)
    }

    /// The same driver object, started again: a clean slate, not the last
    /// connection's receivers.
    func testAStoppedDriverStartsClean() {
        let rig = readyDriver()
        rig.driver.stop()
        let second = MockTCITransport()
        rig.driver.start(transport: second)
        second.serverAccepts(key: Self.key)
        XCTAssertEqual(rig.driver.followedReceiver, 0)
        second.serverSends(text: "vfo:0,0,3550000;modulation:0,cw;")
        XCTAssertEqual(rig.reports.states.last,
                       RadioState(frequencyHz: 3_550_000, rawMode: "CW", isTransmitting: false))
    }

    // MARK: Article 11 — never key on connect

    /// A whole quiet session — connect, initial state, a focus change, pings,
    /// speed replies, timed reads — and not one command that keys, opens an
    /// audio stream or sends CW.
    func testDriverNeverKeysOnConnect() {
        let rig = connectedDriver()
        rig.transport.serverSends(text: Self.initialState)
        rig.transport.serverSends(text: "active_slice:0,A;")
        rig.transport.serverSends(raw: MockTCITransport.serverFrame(.ping, Data()))
        rig.transport.serverSends(text: "cw_macros_speed:25;")
        rig.transport.serverSends(text: "trx:0,true;trx:0,false;")
        rig.driver.readSpeedNow()

        let texts = rig.transport.clientTexts
        XCTAssertFalse(texts.isEmpty)
        for text in texts {
            for keying in ["trx:", "audio_start", "audio_samplerate", "cw_macros:", "cw_msg", "keyer:", "tune:", "cw_terminal"] {
                XCTAssertFalse(text.lowercased().hasPrefix(keying), "'\(text)' was sent with nothing asking for it")
            }
        }
        XCTAssertEqual(Set(texts), ["cw_macros_speed;", "digl_offset;"],
                       "a quiet session only ever asks the speed and the lower data mode's offset")
    }

    // MARK: Phone messages — fixtures

    /// The request AetherSDR makes for transmit audio (`TciIoWorker.cpp`
    /// 938–954): a header with no samples, asking for 2048 float32 samples in
    /// two channels at 48 kHz — 1024 frames.
    private func chrono(receiver: UInt32 = 1, sampleRate: UInt32 = 48_000, format: UInt32 = 3,
                        length: UInt32 = 2048, channels: UInt32 = 2) -> Data {
        MockTCITransport.serverFrame(.binary, TCIAudioFrameTests.header(
            receiver: receiver, sampleRate: sampleRate, format: format, length: length, type: 3, channels: channels))
    }

    private static let framesPerChrono = 1024

    /// 256 samples at 48 kHz, each one different, so a sample's place in the
    /// stream can be read back. With the lead (5760) and tail (4800) that is
    /// 10 816 frames: eleven requests' worth.
    private let clip = VoiceAudio(sampleRate: 48_000, samples: (0..<256).map { Float($0 + 1) / 512 })
    private static let chronosForTheClip = 11

    private func binaryFrames(_ transport: MockTCITransport) -> [Data] {
        transport.clientMessages.compactMap { if case .binary(let data) = $0 { data } else { nil } }
    }

    /// The left channel of every audio block the client sent, end to end.
    private func leftChannel(_ transport: MockTCITransport) -> [Float] {
        binaryFrames(transport).flatMap { frame -> [Float] in
            let bytes = [UInt8](frame.dropFirst(64))
            return stride(from: 0, to: bytes.count - 7, by: 8).map { offset in
                Float(bitPattern: UInt32(bytes[offset]) | UInt32(bytes[offset + 1]) << 8
                      | UInt32(bytes[offset + 2]) << 16 | UInt32(bytes[offset + 3]) << 24)
            }
        }
    }

    private func waitFor(_ what: String, timeout: TimeInterval = 10, _ condition: () -> Bool) {
        let deadline = Date().addingTimeInterval(timeout)
        while !condition(), Date() < deadline { Thread.sleep(forTimeInterval: 0.005) }
        XCTAssertTrue(condition(), "timed out waiting for \(what)")
    }

    private static let refusal = "The TCI server refused to key. In AetherSDR, check that the TX stream is "
        + "Selected in DAX Audio and that nothing else is transmitting."

    // MARK: Phone messages

    func testTransmitRateIs48k() {
        XCTAssertEqual(TCIRadioDriver().transmitSampleRate, 48_000)
        XCTAssertEqual(TCIRadioDriver.leadSeconds, 0.12)
        XCTAssertEqual(TCIRadioDriver.tailSeconds, 0.10)
        XCTAssertEqual(TCIRadioDriver().keyConfirmTimeout, 2)
    }

    /// Article 11: a server asking for audio is not a reason to send any.
    func testNothingIsKeyedUntilAPlayIsAsked() {
        let rig = readyDriver()
        rig.transport.serverSends(raw: chrono())
        rig.transport.serverSends(raw: chrono())
        rig.transport.serverSends(text: "trx:1,false;")
        XCTAssertEqual(rig.transport.clientFrames, [])
        XCTAssertEqual(rig.reports.events, [])
    }

    func testPlayWritesRateStartKeyInOrder() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        XCTAssertEqual(rig.transport.clientTexts, ["audio_samplerate:48000;", "audio_start:1;", "trx:1,true,tci;"])
        XCTAssertEqual(binaryFrames(rig.transport), [], "no audio before the server asks for it")
        XCTAssertEqual(rig.reports.events, [])
    }

    func testEachChronoGetsOneAudioFrameOfTheAskedSize() throws {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        for _ in 0..<3 { rig.transport.serverSends(raw: chrono()) }
        let frames = binaryFrames(rig.transport)
        XCTAssertEqual(frames.map(\.count), [64 + 8192, 64 + 8192, 64 + 8192])
        let headers = try frames.map { try XCTUnwrap(TCIAudioFrame.parseHeader($0)) }
        XCTAssertEqual(headers.map(\.count), [0, 1, 2])
        XCTAssertEqual(headers.map(\.type), [2, 2, 2])
        XCTAssertEqual(headers.map(\.receiver), [1, 1, 1])
        XCTAssertEqual(headers.map(\.length), [2048, 2048, 2048])
    }

    func testLeadSilenceThenClipThenTail() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        for _ in 0..<Self.chronosForTheClip { rig.transport.serverSends(raw: chrono()) }
        let left = leftChannel(rig.transport)
        XCTAssertEqual(left.count, Self.chronosForTheClip * Self.framesPerChrono)
        XCTAssertTrue(left.prefix(5760).allSatisfy { $0 == 0 }, "0.12 s of silence leads")
        XCTAssertEqual(Array(left[5760..<5760 + 256]), clip.samples)
        XCTAssertTrue(left.dropFirst(5760 + 256).allSatisfy { $0 == 0 }, "silence to the end")
    }

    func testStartedFiresOnceOnTheFirstFrame() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        XCTAssertEqual(rig.reports.events, [])
        rig.transport.serverSends(raw: chrono())
        XCTAssertEqual(rig.reports.events, [.started])
        rig.transport.serverSends(raw: chrono())
        XCTAssertEqual(rig.reports.events, [.started])
    }

    func testEndOfClipUnkeysStopsAndFinishes() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        for _ in 0..<(Self.chronosForTheClip - 1) { rig.transport.serverSends(raw: chrono()) }
        XCTAssertEqual(rig.reports.events, [.started], "not finished while the tail is still going out")
        rig.transport.serverSends(raw: chrono())
        XCTAssertEqual(rig.transport.clientTexts.suffix(2), ["trx:1,false;", "audio_stop:1;"])
        XCTAssertEqual(rig.reports.events, [.started, .finished])
        XCTAssertEqual(binaryFrames(rig.transport).count, Self.chronosForTheClip)

        // The server asks once more as it winds down: nothing answers.
        rig.transport.serverSends(raw: chrono())
        rig.transport.serverSends(text: "trx:1,false;")
        XCTAssertEqual(binaryFrames(rig.transport).count, Self.chronosForTheClip)
        XCTAssertEqual(rig.reports.events, [.started, .finished])
    }

    func testRefusalFailsWithoutStreaming() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(text: "trx:1,false;")
        XCTAssertEqual(rig.reports.events, [.failed(Self.refusal)])
        // The key request is withdrawn as well: a server that had not acted
        // on it yet must not key for a message that has been given up.
        XCTAssertEqual(rig.transport.clientTexts.suffix(2), ["trx:1,false;", "audio_stop:1;"])
        // A request that arrives anyway is not answered.
        rig.transport.serverSends(raw: chrono())
        XCTAssertEqual(binaryFrames(rig.transport), [])
        XCTAssertEqual(rig.reports.events, [.failed(Self.refusal)])
    }

    func testNoChronoWithinTheWindowFailsAndUnkeys() {
        let rig = readyDriver()
        rig.driver.keyConfirmTimeout = 0.05
        rig.driver.transmitAudio(clip, play: 1)
        waitFor("the confirm window to close") { !rig.reports.events.isEmpty }
        XCTAssertEqual(rig.reports.events, [.failed("The TCI server did not start the transmit audio stream.")])
        XCTAssertEqual(rig.transport.clientTexts.suffix(2), ["trx:1,false;", "audio_stop:1;"])
    }

    /// A server that keys, takes some audio and then stops asking would leave
    /// the radio keyed with nothing going out.
    func testAStalledStreamFailsAndUnkeys() {
        let rig = readyDriver()
        rig.driver.keyConfirmTimeout = 0.05
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(raw: chrono())
        waitFor("the stall to be noticed") { rig.reports.events.count >= 2 }
        XCTAssertEqual(rig.reports.events,
                       [.started, .failed("The TCI server stopped asking for audio before the message finished.")])
        XCTAssertEqual(rig.transport.clientTexts.suffix(2), ["trx:1,false;", "audio_stop:1;"])
    }

    func testEscUnkeysAtOnce() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(raw: chrono())
        rig.driver.stopTransmitAudio()
        XCTAssertEqual(rig.transport.clientTexts.suffix(2), ["trx:1,false;", "audio_stop:1;"])
        XCTAssertEqual(rig.reports.events, [.started, .stopped])
        rig.transport.serverSends(raw: chrono())
        XCTAssertEqual(binaryFrames(rig.transport).count, 1)
        // And a second Esc has nothing to stop.
        rig.driver.stopTransmitAudio()
        XCTAssertEqual(rig.reports.events, [.started, .stopped])
    }

    func testEscBeforeTheStreamStartsUnkeysToo() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        rig.driver.stopTransmitAudio()
        XCTAssertEqual(rig.transport.clientTexts.suffix(2), ["trx:1,false;", "audio_stop:1;"])
        XCTAssertEqual(rig.reports.events, [.stopped])
    }

    func testStopWithNothingPlayingWritesNothing() {
        let rig = readyDriver()
        rig.driver.stopTransmitAudio()
        XCTAssertEqual(rig.transport.clientFrames, [])
        XCTAssertEqual(rig.reports.events, [])
    }

    func testUnkeyedAtTheRadioMidPlayFails() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(text: "trx:1,true;")
        rig.transport.serverSends(raw: chrono())
        rig.transport.serverSends(text: "trx:1,false;")
        XCTAssertEqual(rig.reports.events,
                       [.started, .failed("Transmit ended at the radio before the message finished.")])
        XCTAssertEqual(rig.transport.clientTexts.suffix(2), ["trx:1,false;", "audio_stop:1;"])
        rig.transport.serverSends(raw: chrono())
        XCTAssertEqual(binaryFrames(rig.transport).count, 1)
    }

    /// Another receiver dropping out of transmit is not this play's business.
    func testAnotherReceiversUnkeyDoesNotEndThePlay() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(text: "trx:0,false;")
        rig.transport.serverSends(raw: chrono())
        XCTAssertEqual(rig.reports.events, [.started])
    }

    func testUnanswerableChronoFailsAndUnkeys() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(raw: chrono(sampleRate: 44_100))
        XCTAssertEqual(rig.reports.events, [.failed(
            "The TCI server asked for audio this app does not send (44100 Hz, format 3, 2 channels)."
        )])
        XCTAssertEqual(rig.transport.clientTexts.suffix(2), ["trx:1,false;", "audio_stop:1;"])
        XCTAssertEqual(binaryFrames(rig.transport), [])
    }

    func testServerCloseMidPlayFails() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(raw: chrono())
        rig.transport.serverSends(raw: Data([0x88, 0x00]))
        XCTAssertEqual(rig.reports.events, [.started, .failed("The TCI server closed the connection.")])
    }

    /// A stream that stops making sense mid-message: the radio is unkeyed on
    /// the way out, while the socket can still carry it.
    func testABrokenStreamMidPlayUnkeysAndFails() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(raw: chrono())
        rig.transport.serverSends(raw: Data([0x82, 0x7F, 0, 0, 0, 0, 0x80, 0, 0, 0]))
        XCTAssertEqual(rig.reports.events, [.started, .failed("The connection to the TCI server was lost.")])
        XCTAssertEqual(rig.transport.clientTexts.suffix(2), ["trx:1,false;", "audio_stop:1;"])
    }

    /// The receiver that was keyed is the one that is unkeyed, wherever the
    /// focus has gone since.
    func testFocusChangeMidPlayKeepsTheKeyedReceiver() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(raw: chrono())
        rig.transport.serverSends(text: "active_slice:0,A;")
        rig.driver.stopTransmitAudio()
        XCTAssertEqual(rig.transport.clientTexts.suffix(2), ["trx:1,false;", "audio_stop:1;"])
    }

    /// AetherSDR routes a key request itself, so the request for audio is
    /// answered whichever receiver number it carries — with that number.
    func testAChronoNamingAnotherReceiverIsStillAnswered() throws {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(raw: chrono(receiver: 0))
        let frame = try XCTUnwrap(binaryFrames(rig.transport).first)
        XCTAssertEqual(TCIAudioFrame.parseHeader(frame)?.receiver, 0)
        XCTAssertEqual(rig.reports.events, [.started])
    }

    /// AetherSDR answers the client's own unkey with `trx:<n>,false;` once
    /// the radio is in receive (`TciServer.cpp` 3011–3034, 6063–6078), and
    /// until then answers a new key with `trx:<n>,true;` and does not act on
    /// it (3051–3061). So a message that interrupts another is not keyed
    /// until that confirmation has come — and the confirmation is not read
    /// as the new message being refused.
    func testSecondPlayReplacesTheFirst() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(text: "trx:1,true;")
        rig.transport.serverSends(raw: chrono())
        rig.driver.transmitAudio(clip, play: 1)
        XCTAssertEqual(rig.reports.events, [.started, .stopped])
        XCTAssertEqual(rig.transport.clientTexts.suffix(2), ["trx:1,false;", "audio_stop:1;"],
                       "the new message is not keyed while the old unkey is unconfirmed")

        rig.transport.serverSends(text: "trx:1,false;")
        XCTAssertEqual(rig.reports.events, [.started, .stopped], "the confirmation is not a refusal")
        XCTAssertEqual(rig.transport.clientTexts.suffix(3),
                       ["audio_samplerate:48000;", "audio_start:1;", "trx:1,true,tci;"])

        rig.transport.serverSends(text: "trx:1,true;")
        rig.transport.serverSends(raw: chrono())
        XCTAssertEqual(rig.reports.events, [.started, .stopped, .started])
        // The second play starts from its own beginning, counting from 0.
        XCTAssertEqual(binaryFrames(rig.transport).count, 2)
        XCTAssertEqual(binaryFrames(rig.transport).last.flatMap { TCIAudioFrame.parseHeader($0) }?.count, 0)
    }

    /// The same wait after a message that ran to its end: the next one can
    /// be asked for before the server has said the radio is in receive.
    func testAPlayRightAfterAFinishedOneWaitsForReceive() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        for _ in 0..<Self.chronosForTheClip { rig.transport.serverSends(raw: chrono()) }
        XCTAssertEqual(rig.reports.events, [.started, .finished])
        let written = rig.transport.clientTexts.count

        rig.driver.transmitAudio(clip, play: 1)
        XCTAssertEqual(rig.transport.clientTexts.count, written, "held until the unkey is confirmed")
        rig.transport.serverSends(text: "trx:1,false;")
        XCTAssertEqual(rig.transport.clientTexts.suffix(3),
                       ["audio_samplerate:48000;", "audio_start:1;", "trx:1,true,tci;"])
        XCTAssertEqual(rig.reports.events, [.started, .finished])
    }

    /// Once the confirmation has come, the next message keys at once.
    func testAPlayAfterTheUnkeyIsConfirmedKeysAtOnce() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(raw: chrono())
        rig.driver.stopTransmitAudio()
        rig.transport.serverSends(text: "trx:1,false;")
        rig.driver.transmitAudio(clip, play: 1)
        XCTAssertEqual(rig.transport.clientTexts.suffix(3),
                       ["audio_samplerate:48000;", "audio_start:1;", "trx:1,true,tci;"])
    }

    /// The old stream's requests keep coming until the server stops it; they
    /// are not fed the new message.
    func testAnOldStreamsRequestsAreNotAnsweredWhileWaitingToKey() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(raw: chrono())
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(raw: chrono())
        rig.transport.serverSends(raw: chrono())
        XCTAssertEqual(binaryFrames(rig.transport).count, 1)
        XCTAssertEqual(rig.reports.events, [.started, .stopped])
    }

    /// Every event names the play it is about: the `.stopped` of a play a
    /// new one displaced carries the displaced play's number, and the new
    /// play's events carry its own.
    func testAPlayDisplacedByANewOneReportsItsOwnNumber() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(raw: chrono())
        rig.driver.transmitAudio(clip, play: 2)
        rig.transport.serverSends(text: "trx:1,false;")
        rig.transport.serverSends(raw: chrono())
        XCTAssertEqual(rig.reports.events, [.started, .stopped, .started])
        XCTAssertEqual(rig.reports.plays, [1, 1, 2])
    }

    /// A server that never confirms an unkey does not silence the next
    /// message for good: after a short wait it is keyed anyway.
    func testANewPlayKeysAnywayIfTheUnkeyIsNeverConfirmed() {
        let rig = readyDriver()
        rig.driver.unkeySettleTimeout = 0.05
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(raw: chrono())
        rig.driver.transmitAudio(clip, play: 1)
        waitFor("the held message to be keyed") { rig.transport.clientTexts.last == "trx:1,true,tci;" }
        XCTAssertEqual(rig.transport.clientTexts.suffix(3),
                       ["audio_samplerate:48000;", "audio_start:1;", "trx:1,true,tci;"])
        rig.transport.serverSends(raw: chrono())
        XCTAssertEqual(rig.reports.events, [.started, .stopped, .started])
    }

    /// Esc on a message that is still waiting to key: nothing was keyed for
    /// it, so there is nothing to unkey.
    func testEscWhileWaitingToKeyStopsWithoutKeying() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(raw: chrono())
        rig.driver.transmitAudio(clip, play: 1)
        let written = rig.transport.clientTexts.count
        rig.driver.stopTransmitAudio()
        XCTAssertEqual(rig.transport.clientTexts.count, written)
        XCTAssertEqual(rig.reports.events, [.started, .stopped, .stopped])
        // The late confirmation finds nothing waiting, and keys nothing.
        rig.transport.serverSends(text: "trx:1,false;")
        XCTAssertEqual(rig.transport.clientTexts.count, written)
    }

    /// One transmitter behind every receiver: AetherSDR can report transmit
    /// under one receiver's number and receive under another's
    /// (`TciServer.cpp` 2992–2995, 5784), and the badge must not stick on.
    func testTXBadgeClearsWhicheverReceiverReportsReceive() {
        let rig = readyDriver()
        rig.transport.serverSends(text: "trx:1,true;")
        XCTAssertEqual(rig.reports.states.last?.isTransmitting, true)
        rig.transport.serverSends(text: "trx:0,false;")
        XCTAssertEqual(rig.reports.states.last?.isTransmitting, false)
    }

    // MARK: A key for a linked program (ProgramTransmitCapable)
    //
    // WSJT-X reaching the radio through the app, its audio going to the SDR
    // program's own audio device. The bytes are TCI 2.1 §4.2's first and
    // third examples for `TRX` — `TRX:0,true;` and `TRX:0,false;` — with no
    // audio source. What AetherSDR does with them is from its
    // `TciServer.cpp` at commit 0bd3a8f373 (`docs/research/tci_sources.md`).

    /// What the driver said about a key it lost, from whatever queue.
    final class Losses: @unchecked Sendable {
        private let lock = NSLock()
        private var _reasons: [String] = []
        func add(_ reason: String) { lock.withLock { _reasons.append(reason) } }
        var reasons: [String] { lock.withLock { _reasons } }
    }

    private func programRig() -> (Rig, Losses) {
        let rig = readyDriver()
        let losses = Losses()
        rig.driver.onProgramTransmitLost = { [losses] in losses.add($0) }
        return (rig, losses)
    }

    func testTheDriverCanBeKeyedForAProgramAndStillHasOnePathForARecording() {
        let driver: any RadioDriver = TCIRadioDriver()
        XCTAssertNotNil(driver as? any ProgramTransmitCapable)
        XCTAssertNotNil(driver as? any AudioStreamTransmitCapable)
        XCTAssertNil(driver as? any TransmitControlCapable, "exactly one path for a recording (Article 11)")
    }

    func testProgramKeyBytes() {
        XCTAssertEqual(TCIProtocol.programKey(trx: 0, on: true), "trx:0,true;")
        XCTAssertEqual(TCIProtocol.programKey(trx: 0, on: false), "trx:0,false;")
    }

    /// The focused receiver is keyed, with no audio source and no stream.
    func testAProgramKeyIsTheTrxLineAndNothingElse() {
        let (rig, losses) = programRig()
        rig.driver.setProgramTransmit(true)
        XCTAssertEqual(rig.transport.clientTexts, ["trx:1,true;"])
        rig.driver.setProgramTransmit(false)
        XCTAssertEqual(rig.transport.clientTexts, ["trx:1,true;", "trx:1,false;"])
        XCTAssertEqual(losses.reasons, [])
        XCTAssertEqual(rig.reports.events, [], "not a play: the recordings path hears nothing")
    }

    func testASecondProgramKeyWhileHeldSendsNothingMore() {
        let (rig, _) = programRig()
        rig.driver.setProgramTransmit(true)
        rig.driver.setProgramTransmit(true)
        XCTAssertEqual(rig.transport.clientTexts, ["trx:1,true;"])
    }

    func testAProgramUnkeyWithNothingHeldSendsNothing() {
        let (rig, _) = programRig()
        rig.driver.setProgramTransmit(false)
        XCTAssertEqual(rig.transport.clientFrames, [])
    }

    /// The server's own report of transmit is the confirmation, not a loss.
    func testTheServersConfirmationOfTransmitKeepsTheKey() {
        let (rig, losses) = programRig()
        rig.driver.setProgramTransmit(true)
        rig.transport.serverSends(text: "trx:1,true;")
        XCTAssertEqual(rig.reports.states.last?.isTransmitting, true)
        XCTAssertEqual(losses.reasons, [])
        XCTAssertEqual(rig.transport.clientTexts, ["trx:1,true;"])
    }

    /// AetherSDR starts its request stream for a key on a digital mode
    /// (`startTxChrono`). WSJT-X's audio does not come through this
    /// connection, so the requests are not answered.
    func testAudioRequestsUnderAProgramKeyAreNotAnswered() {
        let (rig, losses) = programRig()
        rig.driver.setProgramTransmit(true)
        rig.transport.serverSends(text: "trx:1,true;")
        rig.transport.serverSends(raw: chrono())
        rig.transport.serverSends(raw: chrono())
        XCTAssertEqual(binaryFrames(rig.transport), [])
        XCTAssertEqual(rig.transport.clientTexts, ["trx:1,true;"])
        XCTAssertEqual(losses.reasons, [])
    }

    /// "Every refused PTT is answered with `trx:<n>,false;`" (AetherSDR's
    /// TCI Server page): the key is withdrawn and the loss reported, once.
    func testARefusedProgramKeyIsWithdrawnAndReported() {
        let (rig, losses) = programRig()
        rig.driver.setProgramTransmit(true)
        rig.transport.serverSends(text: "trx:1,false;")
        XCTAssertEqual(rig.transport.clientTexts, ["trx:1,true;", "trx:1,false;"])
        XCTAssertEqual(losses.reasons, [TCIRadioDriver.programKeyLostReason])
        // The server's answer to the withdrawal is not a second loss, and a
        // later unkey from the app has nothing left to unkey.
        rig.transport.serverSends(text: "trx:1,false;")
        rig.driver.setProgramTransmit(false)
        XCTAssertEqual(rig.transport.clientTexts, ["trx:1,true;", "trx:1,false;"])
        XCTAssertEqual(losses.reasons.count, 1)
    }

    /// The radio dropping out of transmit mid-transmission is the same
    /// report, under whichever receiver's number the server uses: there is
    /// one transmitter.
    func testTheRadioLeavingTransmitUnderAProgramKeyIsReported() {
        let (rig, losses) = programRig()
        rig.driver.setProgramTransmit(true)
        rig.transport.serverSends(text: "trx:1,true;")
        rig.transport.serverSends(text: "trx:0,false;")
        XCTAssertEqual(losses.reasons, [TCIRadioDriver.programKeyLostReason])
        XCTAssertEqual(rig.transport.clientTexts.last, "trx:1,false;")
    }

    /// The app's own unkey is confirmed with the same line, which is not a
    /// loss — and the next key is held until it arrives, because AetherSDR
    /// answers a key made before then and does not act on it
    /// (`TciServer.cpp` 3051–3061).
    func testAProgramKeyRightAfterAnUnkeyWaitsForReceive() {
        let (rig, losses) = programRig()
        rig.driver.setProgramTransmit(true)
        rig.driver.setProgramTransmit(false)
        rig.driver.setProgramTransmit(true)
        XCTAssertEqual(rig.transport.clientTexts, ["trx:1,true;", "trx:1,false;"], "held until receive is confirmed")
        rig.transport.serverSends(text: "trx:1,false;")
        XCTAssertEqual(rig.transport.clientTexts, ["trx:1,true;", "trx:1,false;", "trx:1,true;"])
        XCTAssertEqual(losses.reasons, [])
    }

    func testAProgramKeyGoesAnywayIfTheUnkeyIsNeverConfirmed() {
        let (rig, losses) = programRig()
        rig.driver.unkeySettleTimeout = 0.05
        rig.driver.setProgramTransmit(true)
        rig.driver.setProgramTransmit(false)
        rig.driver.setProgramTransmit(true)
        waitFor("the held key to go out") { rig.transport.clientTexts.count == 3 }
        XCTAssertEqual(rig.transport.clientTexts.last, "trx:1,true;")
        XCTAssertEqual(losses.reasons, [])
    }

    /// An unkey while the key is still waiting to go out: nothing was keyed,
    /// so nothing is unkeyed, and the late confirmation keys nothing.
    func testAnUnkeyWhileWaitingToKeySendsNothing() {
        let (rig, _) = programRig()
        rig.driver.setProgramTransmit(true)
        rig.driver.setProgramTransmit(false)
        rig.driver.setProgramTransmit(true)
        rig.driver.setProgramTransmit(false)
        rig.transport.serverSends(text: "trx:1,false;")
        XCTAssertEqual(rig.transport.clientTexts, ["trx:1,true;", "trx:1,false;"])
    }

    /// The receiver unkeyed is the one keyed, wherever the focus went.
    func testFocusChangeUnderAProgramKeyKeepsTheKeyedReceiver() {
        let (rig, _) = programRig()
        rig.driver.setProgramTransmit(true)
        rig.transport.serverSends(text: "active_slice:0,A;")
        rig.driver.setProgramTransmit(false)
        XCTAssertEqual(rig.transport.clientTexts, ["trx:1,true;", "trx:1,false;"])
    }

    func testStopUnderAProgramKeyUnkeysBeforeClosing() {
        let (rig, losses) = programRig()
        rig.driver.setProgramTransmit(true)
        rig.driver.stop()
        XCTAssertEqual(rig.transport.clientMessages.suffix(2), [.text("trx:1,false;"), .close])
        XCTAssertEqual(losses.reasons, [], "the app's own stop is not a loss")
    }

    func testAProgramKeyWhenNotConnectedSendsNothingAndSaysSo() {
        let rig = makeRig()
        let losses = Losses()
        rig.driver.onProgramTransmitLost = { [losses] in losses.add($0) }
        rig.driver.start(transport: rig.transport)
        rig.driver.setProgramTransmit(true)
        XCTAssertEqual(rig.transport.writes.count, 1, "only the upgrade request")
        XCTAssertEqual(losses.reasons, ["Not connected to the TCI server."])
    }

    func testServerCloseUnderAProgramKeyIsReported() {
        let (rig, losses) = programRig()
        rig.driver.setProgramTransmit(true)
        rig.transport.serverSends(raw: Data([0x88, 0x00]))
        XCTAssertEqual(losses.reasons, ["The TCI server closed the connection."])
    }

    /// What the server sends can no longer be read, but what the driver
    /// sends is still well-formed: the unkey goes out on the way down.
    func testABrokenStreamUnderAProgramKeyUnkeysAndIsReported() {
        let (rig, losses) = programRig()
        rig.driver.setProgramTransmit(true)
        rig.transport.serverSends(raw: Data([0x82, 0x7F, 0, 0, 0, 0, 0x80, 0, 0, 0]))
        XCTAssertEqual(rig.transport.clientTexts, ["trx:1,true;", "trx:1,false;"])
        XCTAssertEqual(losses.reasons, ["The connection to the TCI server was lost."])
    }

    /// A phone message keyed right after a program's key waits for receive
    /// like any other, and goes out on the stream — the recordings path is
    /// untouched by this one.
    func testAPlayAfterAProgramKeyStillGoesOutOnTheStream() {
        let (rig, losses) = programRig()
        rig.driver.setProgramTransmit(true)
        rig.driver.setProgramTransmit(false)
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(text: "trx:1,false;")
        XCTAssertEqual(rig.transport.clientTexts.suffix(3),
                       ["audio_samplerate:48000;", "audio_start:1;", "trx:1,true,tci;"])
        XCTAssertEqual(losses.reasons, [])
    }

    func testTheTranscriptShowsAProgramKey() {
        let (rig, _) = programRig()
        rig.driver.setProgramTransmit(true)
        rig.transport.serverSends(text: "trx:1,false;")
        let transcript = rig.driver.transmitAudioTranscript
        for expected in ["→ trx:1,true;", "← trx:1,false; while keyed for a linked program", "→ trx:1,false;"] {
            XCTAssertTrue(transcript.contains { $0.hasSuffix(expected) }, "no line ending '\(expected)' in \(transcript)")
        }
    }

    // MARK: A server with no radio yet

    /// AetherSDR started before its radio is connected sends a burst with no
    /// receiver in it, and afterwards announces only what changes — so a
    /// receiver can turn up with a frequency and no mode. What is missing is
    /// asked for on the same timer as the speed, and reads key nothing.
    func testMissingFrequencyAndModeAreAskedFor() {
        let rig = connectedDriver()
        rig.transport.serverSends(text: "protocol:ExpertSDR3,2.1;device:AetherSDR;trx_count:0;"
                                  + "modulations_list:usb,lsb,cw;start;ready;")
        rig.transport.clearWritten()
        rig.driver.timedRead()
        XCTAssertEqual(rig.transport.clientTexts, ["cw_macros_speed;", "vfo:0,0;", "modulation:0;"])
        XCTAssertEqual(rig.reports.states, [])

        rig.transport.serverSends(text: "vfo:0,0,14025000;")
        rig.transport.clearWritten()
        rig.driver.timedRead()
        XCTAssertEqual(rig.transport.clientTexts, ["cw_macros_speed;", "modulation:0;"])

        rig.transport.serverSends(text: "modulation:0,cw;")
        XCTAssertEqual(rig.reports.states, [RadioState(frequencyHz: 14_025_000, rawMode: "CW", isTransmitting: false)])
        rig.transport.clearWritten()
        rig.driver.timedRead()
        XCTAssertEqual(rig.transport.clientTexts, ["cw_macros_speed;"], "nothing is asked once nothing is missing")
    }

    /// `audio_start` also starts the receive audio coming this way. With the
    /// pane not asking for it, it is dropped, and a malformed block too.
    func testReceiveAudioFramesAreDiscarded() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        let before = rig.transport.clientFrames.count
        let receiveAudio = TCIAudioFrameTests.header(type: 1) + Data(repeating: 0, count: 8192)
        rig.transport.serverSends(raw: MockTCITransport.serverFrame(.binary, receiveAudio))
        rig.transport.serverSends(raw: MockTCITransport.serverFrame(.binary, Data([1, 2, 3])))
        XCTAssertEqual(rig.transport.clientFrames.count, before)
        XCTAssertEqual(rig.reports.events, [])
    }

    func testStopMidPlayUnkeysBeforeClosing() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(raw: chrono())
        rig.driver.stop()
        XCTAssertEqual(rig.transport.clientMessages.suffix(3),
                       [.text("trx:1,false;"), .text("audio_stop:1;"), .close])
        XCTAssertEqual(rig.reports.events, [.started, .stopped])
    }

    func testPlayWhenNotConnectedFails() {
        let rig = makeRig()
        rig.driver.transmitAudio(clip, play: 1)
        XCTAssertEqual(rig.reports.events, [.failed("Not connected to the TCI server.")])
        // Started but not yet upgraded is not connected either.
        rig.driver.start(transport: rig.transport)
        rig.driver.transmitAudio(clip, play: 1)
        XCTAssertEqual(rig.reports.events.count, 2)
        XCTAssertEqual(rig.transport.writes.count, 1, "only the upgrade request")
    }

    func testTranscriptRecordsCommandsAndTheRefusal() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(text: "trx:1,false;")
        let transcript = rig.driver.transmitAudioTranscript
        for expected in ["→ audio_samplerate:48000;", "→ audio_start:1;", "→ trx:1,true,tci;", "← trx:1,false;",
                         "→ audio_stop:1;", "failed: \(Self.refusal)"] {
            XCTAssertTrue(transcript.contains { $0.hasSuffix(expected) }, "no line ending '\(expected)' in \(transcript)")
        }
    }

    func testTranscriptCountsTheBlocksAndIsCapped() {
        let rig = readyDriver()
        rig.driver.transmitAudio(clip, play: 1)
        for _ in 0..<Self.chronosForTheClip { rig.transport.serverSends(raw: chrono()) }
        XCTAssertTrue(rig.driver.transmitAudioTranscript.contains { $0.contains("11 audio blocks") },
                      "\(rig.driver.transmitAudioTranscript)")
        for _ in 0..<60 {
            rig.driver.transmitAudio(clip, play: 1)
            rig.driver.stopTransmitAudio()
        }
        XCTAssertEqual(rig.driver.transmitAudioTranscript.count, 120)
    }

    // MARK: RTTY — the lower data mode, and the mark (RTTYTonesCapable)

    private static let typeRTTY = "Over TCI this app's RTTY uses the lower data mode. Type RTTY in the call field "
        + "to select it."

    /// Any server but AetherSDR: its own `rtty` is a mode no banked source
    /// places the mark in.
    private static let anotherServer = "device:ExpertSDR3;"

    /// Through AetherSDR the mode word `RTTY` selects the server's own
    /// `rtty` — the FlexRadio's RTTY mode (operator, 2026-12-15) — and
    /// `digl` only if the server does not list it.
    func testRTTYSelectsAetherSDRsOwnRTTYMode() {
        let rig = readyDriver()
        rig.driver.setMode(rawMode: "RTTY")
        XCTAssertEqual(rig.transport.clientTexts, ["modulation:1,rtty;"])
        rig.transport.serverSends(text: "modulations_list:usb,lsb,cw,digu,digl;")
        rig.driver.setMode(rawMode: "RTTY")
        XCTAssertEqual(rig.transport.clientTexts, ["modulation:1,rtty;", "modulation:1,digl;"])
    }

    /// Through any other server `RTTY` selects `digl`; one that does not
    /// list it is sent nothing — not its own `rtty`.
    func testRTTYSelectsTheLowerDataModeOnAnotherServer() {
        let rig = readyDriver()
        rig.transport.serverSends(text: Self.anotherServer)
        rig.driver.setMode(rawMode: "RTTY")
        XCTAssertEqual(rig.transport.clientTexts, ["modulation:1,digl;"])
        rig.transport.serverSends(text: "modulations_list:usb,lsb,cw,digu,rtty;")
        rig.driver.setMode(rawMode: "RTTY")
        XCTAssertEqual(rig.transport.clientTexts, ["modulation:1,digl;"])
    }

    /// AetherSDR's `rtty` is the FlexRadio's RTTY mode and the frequency it
    /// reports is the slice's, which there is the mark.
    func testInAetherSDRsRTTYModeTheFrequencyIsTheMark() {
        let rig = readyDriver()
        rig.transport.serverSends(text: "modulation:1,rtty;")
        XCTAssertEqual(rig.reports.states.last?.rawMode, "RTTY")
        XCTAssertEqual(rig.reports.states.last?.frequencyHz, 7_030_000)
        XCTAssertEqual(rig.driver.rttyDialRelation, .markIsDial(audio: .lower))
        XCTAssertEqual(rig.driver.rttyTones, .lowerSideband)
        XCTAssertNil(rig.driver.rttyUnreadyReason)
    }

    /// AetherSDR reports the slice's frequency with no offset applied, and
    /// the FlexRadio's DIGL offset is 2210 Hz out of the box: the relation
    /// stands (seen on the air 2026-12-15, where withholding it hid the pane).
    func testAetherSDRsDIGLOffsetDoesNotWithholdTheRelation() {
        let rig = readyDriver()
        rig.transport.serverSends(text: "modulation:1,digl;digl_offset:2210;")
        XCTAssertEqual(rig.driver.rttyDialRelation, .markBelowDial(hz: 2125))
        XCTAssertNil(rig.driver.rttyUnreadyReason)
    }

    /// The server's name decides, so its arrival is published like any
    /// other change to the relation.
    func testTheServersNameArrivingLateIsPublished() {
        let rig = readyDriver()
        rig.transport.serverSends(text: Self.anotherServer + "modulation:1,rtty;")
        XCTAssertNil(rig.driver.rttyDialRelation)
        let before = rig.reports.states.count
        rig.transport.serverSends(text: "device:AetherSDR;")
        XCTAssertEqual(rig.reports.states.count, before + 1)
        XCTAssertEqual(rig.driver.rttyDialRelation, .markIsDial(audio: .lower))
    }

    /// WSJT-X's data mode through the Commander relay is `DIGI`, still the
    /// upper data mode — FT8's.
    @MainActor
    func testTheLinkedProgramsDataModeIsStillUpper() {
        let rig = readyDriver()
        rig.driver.setMode(rawMode: CommanderMode.radioMode(for: "DATA-U"))
        rig.driver.setMode(rawMode: CommanderMode.radioMode(for: "DATA-L"))
        rig.driver.setMode(rawMode: RadioController.resolvedRawMode("FT8", commandedHz: nil, commandedAt: nil,
                                                                    polledHz: 14_074_000, now: Date()))
        XCTAssertEqual(rig.transport.clientTexts, ["modulation:1,digu;", "modulation:1,digu;", "modulation:1,digu;"])
    }

    func testInTheLowerDataModeTheMarkIs2125BelowTheDial() {
        let rig = readyDriver()
        rig.transport.serverSends(text: "modulation:1,digl;")
        XCTAssertEqual(rig.reports.states.last, RadioState(frequencyHz: 7_030_000, rawMode: "RTTY",
                                                           isTransmitting: false, dataSideband: .lower))
        XCTAssertEqual(rig.driver.rttyDialRelation, .markBelowDial(hz: 2125))
        XCTAssertEqual(rig.driver.rttyTones, .lowerSideband)
        XCTAssertNil(rig.driver.rttyUnreadyReason)
    }

    /// `digu` is FT8's mode: no relation, and nothing to tell the operator.
    func testTheUpperDataModeStatesNoRelation() {
        let rig = readyDriver()
        rig.transport.serverSends(text: "modulation:1,digu;")
        XCTAssertEqual(rig.reports.states.last?.dataSideband, .upper)
        XCTAssertNil(rig.driver.rttyDialRelation)
        XCTAssertNil(rig.driver.rttyUnreadyReason)
    }

    /// Another server's own `rtty` mode: no source says where the mark is
    /// in it, so no relation — and the operator is told how to get the one
    /// that has one.
    func testAnotherServersOwnRTTYModeSaysWhatToType() {
        let rig = readyDriver()
        rig.transport.serverSends(text: Self.anotherServer + "modulation:1,rtty;")
        XCTAssertEqual(rig.reports.states.last?.rawMode, "RTTY")
        XCTAssertNil(rig.driver.rttyDialRelation)
        XCTAssertEqual(rig.driver.rttyUnreadyReason, Self.typeRTTY)
    }

    func testOtherModesStateNothing() {
        let rig = readyDriver()
        XCTAssertNil(rig.driver.rttyDialRelation, "lsb")
        XCTAssertNil(rig.driver.rttyUnreadyReason, "lsb")
        for mode in ["usb", "cw", "am", "fm"] {
            rig.transport.serverSends(text: "modulation:1,\(mode);")
            XCTAssertNil(rig.driver.rttyDialRelation, mode)
            XCTAssertNil(rig.driver.rttyUnreadyReason, mode)
        }
    }

    /// The app reads the relation when a state is reported, and the three
    /// data modes are all `RTTY` to it: moving between them must publish.
    func testMovingBetweenDataModesPublishes() {
        let rig = readyDriver()
        for mode in ["digu", "digl", "rtty", "digl"] {
            let before = rig.reports.states.count
            rig.transport.serverSends(text: "modulation:1,\(mode);")
            XCTAssertEqual(rig.reports.states.count, before + 1, mode)
        }
        XCTAssertEqual(rig.driver.rttyDialRelation, .markBelowDial(hz: 2125))
        rig.transport.serverSends(text: Self.anotherServer)
        for mode in ["rtty", "digl", "digu"] {
            let before = rig.reports.states.count
            rig.transport.serverSends(text: "modulation:1,\(mode);")
            XCTAssertEqual(rig.reports.states.count, before + 1, mode)
        }
    }

    func testTheRelationFollowsTheFollowedReceiver() {
        let rig = readyDriver()
        rig.transport.serverSends(text: "modulation:1,digl;modulation:0,usb;")
        XCTAssertEqual(rig.driver.rttyDialRelation, .markBelowDial(hz: 2125))
        rig.transport.serverSends(text: "active_slice:0,A;")
        XCTAssertNil(rig.driver.rttyDialRelation)
        XCTAssertEqual(rig.reports.states.last?.rawMode, "USB")
        rig.transport.serverSends(text: "active_slice:1,B;")
        XCTAssertEqual(rig.driver.rttyDialRelation, .markBelowDial(hz: 2125))
    }

    /// TCI 2.1 4.2 has `DIGL_OFFSET` and does not say how it moves the
    /// frequency the server reports in `digl`. The relation is stated only
    /// with no offset reported, or 0; another withholds it, in words — for
    /// a server whose source has not been read.
    func testANonZeroDIGLOffsetWithholdsTheRelation() {
        let rig = readyDriver()
        rig.transport.serverSends(text: Self.anotherServer + "modulation:1,digl;")
        let before = rig.reports.states.count
        rig.transport.serverSends(text: "digl_offset:1500;")
        XCTAssertNil(rig.driver.rttyDialRelation)
        XCTAssertEqual(rig.driver.rttyUnreadyReason, "The TCI server reports a DIGL offset of 1500 Hz. The TCI "
            + "document does not say how that offset moves the frequency it reports, so this app places the RTTY "
            + "mark only with the offset at 0 — set it to 0 in the SDR program.")
        XCTAssertEqual(rig.reports.states.count, before + 1, "the change is published, so the app reads it")
        rig.transport.serverSends(text: "digl_offset:0;")
        XCTAssertEqual(rig.driver.rttyDialRelation, .markBelowDial(hz: 2125))
        XCTAssertNil(rig.driver.rttyUnreadyReason)
        // Out of the lower data mode the offset says nothing.
        rig.transport.serverSends(text: "digl_offset:1500;modulation:1,usb;")
        XCTAssertNil(rig.driver.rttyUnreadyReason)
    }

    /// TCI 2.1 4.2 gives `DIGL_OFFSET;` as a read. It is asked once, when the
    /// server has said `ready;` — not before — and is the only new thing
    /// written on connect. A read keys nothing.
    func testTheLowerDataOffsetIsAskedForOnceTheServerIsReady() {
        let rig = connectedDriver()
        rig.transport.serverSends(text: Self.initialState.replacingOccurrences(of: "ready;", with: ""))
        XCTAssertEqual(rig.transport.clientTexts, [], "nothing before ready")
        rig.transport.serverSends(text: "ready;")
        XCTAssertEqual(rig.transport.clientTexts, ["cw_macros_speed;", "digl_offset;"])
        rig.driver.timedRead()
        XCTAssertEqual(rig.transport.clientTexts.filter { $0 == "digl_offset;" }.count, 1, "asked once")
    }

    /// Until the server answers, the mark is stated as before; 0 keeps it;
    /// anything else withholds it with the reason.
    func testANonZeroOffsetReplyWithholdsTheMark() {
        let rig = readyDriver()
        rig.transport.serverSends(text: Self.anotherServer + "modulation:1,digl;")
        XCTAssertEqual(rig.driver.rttyDialRelation, .markBelowDial(hz: 2125), "no answer yet")
        rig.transport.serverSends(text: "digl_offset:0;")
        XCTAssertEqual(rig.driver.rttyDialRelation, .markBelowDial(hz: 2125))
        rig.transport.serverSends(text: "digl_offset:1500;")
        XCTAssertNil(rig.driver.rttyDialRelation)
        XCTAssertEqual(rig.driver.rttyUnreadyReason, TCIRadioDriver.diglOffsetReason(hz: 1500))
    }

    /// Focus on a receiver nothing is known of yet: no relation at once —
    /// not the previous receiver's.
    func testFocusOnAnUnknownReceiverStatesNoRelation() {
        let rig = connectedDriver()
        rig.transport.serverSends(text: "protocol:ExpertSDR3,2.1;modulations_list:usb,lsb,digu,digl;"
                                  + "vfo:0,0,14080000;modulation:0,digl;active_slice:0,A;ready;")
        XCTAssertEqual(rig.driver.rttyDialRelation, .markBelowDial(hz: 2125))
        rig.transport.serverSends(text: "active_slice:1;")
        XCTAssertNil(rig.driver.rttyDialRelation)
        XCTAssertNil(rig.driver.rttyUnreadyReason)
        rig.transport.serverSends(text: "vfo:1,0,7080000;modulation:1,digl;")
        XCTAssertEqual(rig.driver.rttyDialRelation, .markBelowDial(hz: 2125))
    }

    /// The server closing the link takes the relation with it.
    func testTheServerClosingClearsTheRelation() {
        let rig = readyDriver()
        rig.transport.serverSends(text: "modulation:1,digl;")
        XCTAssertNotNil(rig.driver.rttyDialRelation)
        rig.transport.serverSends(raw: Data([0x88, 0x00]))
        XCTAssertNil(rig.driver.rttyDialRelation)
        XCTAssertNil(rig.driver.rttyUnreadyReason)

        let broken = readyDriver()
        broken.transport.serverSends(text: Self.anotherServer + "modulation:1,rtty;")
        XCTAssertNotNil(broken.driver.rttyUnreadyReason)
        broken.transport.serverSends(raw: Data([0x82, 0x7F, 0, 0, 0, 0, 0x80, 0, 0, 0]))
        XCTAssertNil(broken.driver.rttyDialRelation)
        XCTAssertNil(broken.driver.rttyUnreadyReason)
    }

    // MARK: Receive audio for the built-in RTTY modem (ReceiveAudioCapable)

    /// An `RX_AUDIO_STREAM` block in a binary frame, as the server sends it.
    private func rx(receiver: UInt32 = 1, sampleRate: UInt32 = 48_000, format: UInt32 = 3,
                    channels: UInt32 = 2, _ samples: [Float]) -> Data {
        MockTCITransport.serverFrame(.binary, TCIAudioFrameTests.rxBlock(
            receiver: receiver, sampleRate: sampleRate, format: format, channels: channels, samples: samples))
    }

    private static let stereo: [Float] = [0.1, -0.1, 0.2, -0.2]

    /// Article 11: a receive stream may open without a key, but only when
    /// the pane asks — never because the link came up. And a block the
    /// server sends unasked is not delivered.
    func testNothingIsAskedForOnConnect() {
        let rig = connectedDriver()
        rig.transport.serverSends(text: Self.initialState)
        rig.transport.serverSends(raw: rx(Self.stereo))
        for text in rig.transport.clientTexts {
            XCTAssertFalse(text.hasPrefix("audio_start"), "'\(text)' was sent with nothing asking for it")
            XCTAssertFalse(text.hasPrefix("audio_samplerate"), "'\(text)' was sent with nothing asking for it")
        }
        XCTAssertEqual(rig.reports.received, [])
        XCTAssertEqual(rig.reports.receiveEvents, [])
    }

    /// TCI 2.1 4.3: `AUDIO_SAMPLERATE` sets this client's audio rate,
    /// `AUDIO_START:<receiver>` starts its audio. The receiver is the one
    /// followed — receiver 1, which has focus in the initial state.
    func testStartingReceiveAsksForAudioOnTheFollowedReceiver() {
        let rig = readyDriver()
        XCTAssertEqual(rig.driver.receiveSampleRate, 48_000)
        rig.driver.startReceiveAudio()
        XCTAssertEqual(rig.transport.clientTexts, ["audio_samplerate:48000;", "audio_start:1;"])
        rig.driver.startReceiveAudio()
        XCTAssertEqual(rig.transport.clientTexts, ["audio_samplerate:48000;", "audio_start:1;"],
                       "a second start changes nothing")
        XCTAssertEqual(rig.reports.receiveEvents, [], "started is said when audio arrives, not when asked for")
    }

    func testReceiveFramesAreDelivered() {
        let rig = readyDriver()
        rig.driver.startReceiveAudio()
        let asked = rig.transport.clientFrames.count
        rig.transport.serverSends(raw: rx(Self.stereo))
        XCTAssertEqual(rig.reports.received, [[0.1, 0.2]], "two channels: the first of each pair")
        XCTAssertEqual(rig.reports.receiveEvents, [.started])
        rig.transport.serverSends(raw: rx(channels: 1, [0.3, 0.4]))
        XCTAssertEqual(rig.reports.received, [[0.1, 0.2], [0.3, 0.4]])
        XCTAssertEqual(rig.reports.receiveEvents, [.started], "started once")
        XCTAssertEqual(rig.transport.clientFrames.count, asked, "receive audio is not answered")
    }

    func testFramesForAnotherReceiverAreDropped() {
        let rig = readyDriver()
        rig.driver.startReceiveAudio()
        rig.transport.serverSends(raw: rx(receiver: 0, Self.stereo))
        XCTAssertEqual(rig.reports.received, [])
        XCTAssertEqual(rig.reports.receiveEvents, [])
        rig.transport.serverSends(raw: rx(receiver: 1, Self.stereo))
        XCTAssertEqual(rig.reports.received, [[0.1, 0.2]])
    }

    /// A server that stamps every block with another receiver's number
    /// would starve the pane in silence. Fifty blocks for other receivers
    /// and none for the one followed end the stream, in words, once.
    func testAudioOnlyForAnotherReceiverFailsWithWords() {
        let rig = readyDriver()
        rig.transport.serverSends(text: "active_slice:0,A;")
        rig.driver.startReceiveAudio()
        rig.transport.clearWritten()
        for _ in 0..<49 { rig.transport.serverSends(raw: rx(receiver: 1, Self.stereo)) }
        XCTAssertEqual(rig.reports.receiveEvents, [], "49 blocks say nothing yet")
        rig.transport.serverSends(raw: rx(receiver: 1, Self.stereo))
        XCTAssertEqual(rig.reports.receiveEvents, [.failed(
            "The TCI server is sending receive audio for receiver 1, not receiver 0 which this app follows.")])
        XCTAssertEqual(rig.transport.clientTexts, ["audio_stop:0;"])
        XCTAssertEqual(rig.reports.received, [])
        for _ in 0..<60 { rig.transport.serverSends(raw: rx(receiver: 1, Self.stereo)) }
        rig.transport.serverSends(raw: rx(receiver: 0, Self.stereo))
        XCTAssertEqual(rig.reports.receiveEvents.count, 1, "said once")
        XCTAssertEqual(rig.reports.received, [], "the stream is over")
    }

    /// Blocks for another receiver among the followed one's are dropped and
    /// nothing more: the followed one's flow, and nothing fails.
    func testAStrayBlockForAnotherReceiverDoesNotFail() {
        let rig = readyDriver()
        rig.driver.startReceiveAudio()
        for _ in 0..<49 { rig.transport.serverSends(raw: rx(receiver: 0, Self.stereo)) }
        for _ in 0..<60 {
            rig.transport.serverSends(raw: rx(receiver: 1, Self.stereo))
            rig.transport.serverSends(raw: rx(receiver: 0, Self.stereo))
        }
        XCTAssertEqual(rig.reports.received.count, 60)
        XCTAssertEqual(rig.reports.receiveEvents, [.started])
    }

    /// A message still waiting to key has started no stream of its own:
    /// stopping receive then stops the audio at once.
    func testStoppingReceiveWhileAMessageWaitsToKeyStopsAudioAtOnce() {
        let rig = readyDriver()
        rig.driver.startReceiveAudio()
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(raw: chrono())
        rig.driver.transmitAudio(clip, play: 2)
        rig.transport.clearWritten()
        rig.driver.stopReceiveAudio()
        XCTAssertEqual(rig.transport.clientTexts, ["audio_stop:1;"])
        XCTAssertEqual(rig.reports.receiveEvents, [.stopped])
    }

    /// An unusable block while a keyed message holds the receiver ends
    /// receive, and leaves the audio to the message until it unkeys.
    func testAnUnusableBlockDuringAMessageLeavesTheAudioToIt() {
        let rig = readyDriver()
        rig.driver.startReceiveAudio()
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(raw: chrono())
        rig.transport.clearWritten()
        rig.transport.serverSends(raw: rx(sampleRate: 44_100, Self.stereo))
        XCTAssertEqual(rig.reports.receiveEvents.count, 1)
        XCTAssertEqual(rig.transport.clientTexts, [], "no audio_stop under the message")
        for _ in 1..<Self.chronosForTheClip { rig.transport.serverSends(raw: chrono()) }
        XCTAssertEqual(rig.reports.events, [.started, .finished])
        XCTAssertEqual(rig.transport.clientTexts, ["trx:1,false;", "audio_stop:1;"])
    }

    /// A stream started again says `.started` again.
    func testStartedIsSaidAgainAfterAStopAndAStart() {
        let rig = readyDriver()
        rig.driver.startReceiveAudio()
        rig.transport.serverSends(raw: rx(Self.stereo))
        rig.driver.stopReceiveAudio()
        rig.driver.startReceiveAudio()
        rig.transport.serverSends(raw: rx(Self.stereo))
        XCTAssertEqual(rig.reports.receiveEvents, [.started, .stopped, .started])
        XCTAssertEqual(rig.reports.received.count, 2)
    }

    /// Audio the app cannot read would reach the decoder as noise. The
    /// operator is told what came instead, once; nothing is delivered, and
    /// the stream is stopped.
    func testAnUnusableFrameFailsWithWords() {
        let rig = readyDriver()
        rig.driver.startReceiveAudio()
        rig.transport.serverSends(raw: rx(sampleRate: 44_100, Self.stereo))
        let rate = "The TCI server sent receive audio in a form this app cannot read: 44100 Hz, float32, "
            + "2 channels, 4 samples. The app reads 48000 Hz float32."
        XCTAssertEqual(rig.reports.receiveEvents, [.failed(rate)])
        XCTAssertEqual(rig.reports.received, [])
        XCTAssertEqual(rig.transport.clientTexts.last, "audio_stop:1;")
        rig.transport.serverSends(raw: rx(sampleRate: 44_100, Self.stereo))
        rig.transport.serverSends(raw: rx(Self.stereo))
        XCTAssertEqual(rig.reports.receiveEvents, [.failed(rate)], "said once")
        XCTAssertEqual(rig.reports.received, [], "nothing after the failure")

        let other = readyDriver()
        other.driver.startReceiveAudio()
        other.transport.serverSends(raw: rx(format: 0, Self.stereo))
        XCTAssertEqual(other.reports.receiveEvents, [.failed(
            "The TCI server sent receive audio in a form this app cannot read: 48000 Hz, int16, "
                + "2 channels, 4 samples. The app reads 48000 Hz float32.")])
        XCTAssertEqual(other.reports.received, [])
    }

    /// Review focus 1. The pane keeps decoding after every message: the end
    /// of a play unkeys and leaves the audio stream the pane is using.
    func testAMessageEndingKeepsReceiveAudio() {
        let rig = readyDriver()
        rig.driver.startReceiveAudio()
        rig.transport.serverSends(raw: rx(Self.stereo))
        rig.transport.clearWritten()
        rig.driver.transmitAudio(clip, play: 1)
        for _ in 0..<Self.chronosForTheClip { rig.transport.serverSends(raw: chrono()) }
        XCTAssertEqual(rig.reports.events, [.started, .finished])
        XCTAssertEqual(rig.transport.clientTexts,
                       ["audio_samplerate:48000;", "audio_start:1;", "trx:1,true,tci;", "trx:1,false;"],
                       "unkeyed, and the audio left running")
        rig.transport.serverSends(text: "trx:1,false;")
        rig.transport.serverSends(raw: rx(channels: 1, [0.5]))
        XCTAssertEqual(rig.reports.received.last, [0.5])
        XCTAssertEqual(rig.reports.receiveEvents, [.started])
    }

    /// The present behaviour: a message with no receive wanted stops the
    /// audio it started — also after the pane came and went.
    func testAMessageWithNoReceiveStillStopsAudio() {
        let rig = readyDriver()
        rig.driver.startReceiveAudio()
        rig.driver.stopReceiveAudio()
        rig.transport.clearWritten()
        rig.driver.transmitAudio(clip, play: 1)
        for _ in 0..<Self.chronosForTheClip { rig.transport.serverSends(raw: chrono()) }
        XCTAssertEqual(rig.transport.clientTexts,
                       ["audio_samplerate:48000;", "audio_start:1;", "trx:1,true,tci;", "trx:1,false;",
                        "audio_stop:1;"])
        XCTAssertEqual(rig.reports.events, [.started, .finished])
    }

    /// The pane going mid-message must not take the audio out from under
    /// the message; the stream stops when the message ends.
    func testStoppingReceiveDuringAMessageLeavesTheMessage() {
        let rig = readyDriver()
        rig.driver.startReceiveAudio()
        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(raw: chrono())
        rig.transport.clearWritten()
        rig.driver.stopReceiveAudio()
        XCTAssertEqual(rig.transport.clientTexts, [], "no audio_stop while the message is going out")
        XCTAssertEqual(rig.reports.receiveEvents, [.stopped])
        for _ in 1..<Self.chronosForTheClip { rig.transport.serverSends(raw: chrono()) }
        XCTAssertEqual(rig.reports.events, [.started, .finished])
        XCTAssertEqual(binaryFrames(rig.transport).count, Self.chronosForTheClip - 1)
        XCTAssertEqual(rig.transport.clientTexts, ["trx:1,false;", "audio_stop:1;"])
        rig.transport.serverSends(raw: rx(Self.stereo))
        XCTAssertEqual(rig.reports.received, [])
    }

    /// Review focus 2. The audio follows the followed receiver — but not out
    /// from under a message keyed on the old one: then it moves after it.
    func testFocusMovingMovesTheAudio() {
        let rig = readyDriver()
        rig.driver.startReceiveAudio()
        rig.transport.clearWritten()
        rig.transport.serverSends(text: "active_slice:0,A;")
        XCTAssertEqual(rig.transport.clientTexts, ["audio_stop:1;", "audio_start:0;"])
        rig.transport.serverSends(raw: rx(receiver: 1, Self.stereo))
        XCTAssertEqual(rig.reports.received, [], "the old receiver's audio is not decoded")
        rig.transport.serverSends(raw: rx(receiver: 0, Self.stereo))
        XCTAssertEqual(rig.reports.received, [[0.1, 0.2]])

        rig.driver.transmitAudio(clip, play: 1)
        rig.transport.serverSends(raw: chrono(receiver: 0))
        rig.transport.clearWritten()
        rig.transport.serverSends(text: "active_slice:1,B;")
        XCTAssertEqual(rig.transport.clientTexts, [], "nothing moves while receiver 0 is keyed")
        for _ in 1..<Self.chronosForTheClip { rig.transport.serverSends(raw: chrono(receiver: 0)) }
        XCTAssertEqual(rig.reports.events, [.started, .finished])
        XCTAssertEqual(rig.transport.clientTexts, ["trx:0,false;", "audio_stop:0;", "audio_start:1;"])
        rig.transport.serverSends(raw: rx(receiver: 1, channels: 1, [0.9]))
        XCTAssertEqual(rig.reports.received.last, [0.9])
        XCTAssertEqual(rig.reports.receiveEvents, [.started])
    }

    func testTheServerClosingStopsReceive() {
        let rig = readyDriver()
        rig.driver.startReceiveAudio()
        rig.transport.serverSends(raw: Data([0x88, 0x00]))
        XCTAssertEqual(rig.reports.receiveEvents, [.failed("The TCI server closed the connection.")])
        let written = rig.transport.clientFrames.count
        rig.driver.startReceiveAudio()
        XCTAssertEqual(rig.reports.receiveEvents, [.failed("The TCI server closed the connection."),
                                                   .failed("Not connected to the TCI server.")])
        XCTAssertEqual(rig.transport.clientFrames.count, written, "nothing is written on a link that is down")

        // A stream that stops making sense ends receive the same way.
        let broken = readyDriver()
        broken.driver.startReceiveAudio()
        broken.transport.serverSends(raw: Data([0x82, 0x7F, 0, 0, 0, 0, 0x80, 0, 0, 0]))
        XCTAssertEqual(broken.reports.receiveEvents, [.failed("The connection to the TCI server was lost.")])
    }

    func testStoppingReceiveStopsAudio() {
        let rig = readyDriver()
        rig.driver.stopReceiveAudio()
        XCTAssertEqual(rig.transport.clientFrames, [], "stopping what was never started writes nothing")
        XCTAssertEqual(rig.reports.receiveEvents, [])

        rig.driver.startReceiveAudio()
        rig.transport.serverSends(raw: rx(Self.stereo))
        rig.driver.stopReceiveAudio()
        XCTAssertEqual(rig.transport.clientTexts, ["audio_samplerate:48000;", "audio_start:1;", "audio_stop:1;"])
        XCTAssertEqual(rig.reports.receiveEvents, [.started, .stopped])
        rig.transport.serverSends(raw: rx(Self.stereo))
        XCTAssertEqual(rig.reports.received.count, 1, "nothing after the stop")
        rig.driver.stopReceiveAudio()
        XCTAssertEqual(rig.transport.clientTexts.count, 3)
        XCTAssertEqual(rig.reports.receiveEvents, [.started, .stopped])
    }

    /// Disconnecting stops the stream while the link can still carry it.
    func testDisconnectStopsReceiveBeforeClosing() {
        let rig = readyDriver()
        rig.driver.startReceiveAudio()
        rig.driver.stop()
        XCTAssertEqual(rig.transport.clientMessages.suffix(2), [.text("audio_stop:1;"), .close])
        XCTAssertEqual(rig.reports.receiveEvents, [.stopped])
    }

    /// A message with the pane showing goes out byte for byte as one without
    /// it: the same three commands, the same answer to every request,
    /// whatever receive audio arrives in between. Only the stream is left
    /// running at the end.
    func testAPlayWithReceiveOnIsAnsweredTheSame() {
        let plain = readyDriver()
        plain.driver.transmitAudio(clip, play: 7)
        for _ in 0..<Self.chronosForTheClip { plain.transport.serverSends(raw: chrono()) }

        let receiving = readyDriver()
        receiving.driver.startReceiveAudio()
        receiving.transport.serverSends(raw: rx(Self.stereo))
        receiving.transport.clearWritten()
        receiving.driver.transmitAudio(clip, play: 7)
        for _ in 0..<Self.chronosForTheClip {
            receiving.transport.serverSends(raw: rx(Self.stereo))
            receiving.transport.serverSends(raw: chrono())
        }

        XCTAssertEqual(binaryFrames(receiving.transport), binaryFrames(plain.transport))
        XCTAssertEqual(binaryFrames(plain.transport).count, Self.chronosForTheClip)
        XCTAssertEqual(receiving.reports.events, plain.reports.events)
        XCTAssertEqual(receiving.reports.plays, plain.reports.plays)
        XCTAssertEqual(plain.transport.clientTexts,
                       ["audio_samplerate:48000;", "audio_start:1;", "trx:1,true,tci;", "trx:1,false;",
                        "audio_stop:1;"])
        XCTAssertEqual(receiving.transport.clientTexts, Array(plain.transport.clientTexts.dropLast()))
        XCTAssertEqual(receiving.reports.received.count, Self.chronosForTheClip + 1)
    }

    // MARK: Descriptor

    func testTheDescriptorStartsOnThisMacAndTheServersPort() throws {
        let descriptor = try XCTUnwrap(RadioRegistry.descriptor(id: "tci"))
        XCTAssertEqual(descriptor.defaultNetworkPort, 50001)
        XCTAssertEqual(descriptor.defaultHost, "localhost")
        XCTAssertFalse(descriptor.supportsDirectKeying)
        XCTAssertEqual(
            descriptor.notAnsweringHint,
            "This radio is reached through a TCI server: check that the server is turned on in the SDR program "
                + "(in AetherSDR, the TCI applet's Enabled button), that the port matches, and that the SDR "
                + "program itself is connected to a radio."
        )
        XCTAssertTrue(descriptor.makeDriver() is TCIRadioDriver)
    }
}
