import XCTest
@testable import QSOPartyLogger

/// The radio side of the link: WSJT-X using this app as its radio through
/// Commander's protocol — queries answered from the radio, commands relayed to
/// it, and above all the key: taken only on an explicit transmit request from
/// the connected program, and let go the moment anything goes wrong.
///
/// The radio is `RadioControllerRelayedTransmitTests`' harness — a serial
/// radio on `/dev/null` with `makeDriver` handing in a fake that records what
/// it is told — and the listeners are fakes, so nothing opens a socket.
@MainActor
final class DigitalLinkRadioTests: XCTestCase {

    /// Keyable over CAT; records every command in order.
    final class RecordingDriver: TransmitControlCapable, @unchecked Sendable {
        var onStateChange: (@Sendable (RadioState) -> Void)?
        var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
        var transmits: [Bool] = []
        var events: [String] = []
        func start(transport: any SerialTransport) {}
        /// The radio's disconnect reaching the driver.
        func stop() { events.append("stop") }
        func setFrequency(hz: Int) { events.append("freq \(hz)") }
        func setMode(rawMode: String) { events.append("mode \(rawMode)") }
        func setKeyerSpeed(wpm: Int) {}
        func setTransmit(_ on: Bool) {
            transmits.append(on)
            events.append("tx \(on)")
        }
    }

    static func settings() -> AppSettings {
        let s = AppSettings(defaults: Preferences.store)
        s.radioID = "elecraft-k3"
        s.portPath = "/dev/null"
        s.voiceOutputDeviceUID = "codec"
        s.voicePTT = .vox
        return s
    }

    /// A controller connected to `driver`, polled at 14.074 MHz in its data mode.
    static func connectedRadio(_ driver: any RadioDriver) -> RadioController {
        let radio = RadioController()
        radio.makeDriver = { _ in driver }
        radio.makeVoicePlayer = { RadioControllerRecordingTests.FakePlayer() }
        radio.resolveOutputDevice = { _ in "USB Audio CODEC" }
        radio.connect(settings: settings())
        XCTAssertTrue(radio.isConnected)
        return radio
    }

    private var radios: [RadioController] = []

    override func tearDown() async throws {
        for radio in radios { radio.disconnect() }
        radios = []
        try await super.tearDown()
    }

    private func radio(_ driver: any RadioDriver, hz: Int = 14_074_000, mode: String = "RTTY") -> RadioController {
        let radio = Self.connectedRadio(driver)
        radio.driverDidReportState(RadioState(frequencyHz: hz, rawMode: mode, isTransmitting: false))
        radios.append(radio)
        return radio
    }

    /// Started, heard from over UDP, and WSJT-X connected to the radio link.
    private func linked(_ radio: RadioController) async -> DigitalLinkHarness {
        let h = DigitalLinkHarness(radio: radio)
        h.programRunning = true
        await h.linked()
        h.tcp.connect()
        await h.settle()
        return h
    }

    // MARK: Commander bytes as WSJT-X writes them

    private func token(_ name: String, _ value: String) -> String { "<\(name):\(value.count)>\(value)" }

    private func command(_ name: String, _ parameters: String = "") -> Data {
        Data((token("command", name) + token("parameters", parameters)).utf8)
    }

    private func send(_ h: DigitalLinkHarness, _ data: Data) async {
        h.tcp.receive(data)
        await h.settle()
    }

    private func transmit(_ h: DigitalLinkHarness) async { await send(h, command("CmdTX")) }

    // MARK: Which arrangement is in force

    func testNoClientMeansOwnConnection() async {
        let h = DigitalLinkHarness()
        h.link.start(.init())
        XCTAssertEqual(h.link.radioPath, .ownConnection)
        h.tcp.connect()
        await h.settle()
        XCTAssertEqual(h.link.radioPath, .throughApp)
        h.tcp.drop()
        await h.settle()
        XCTAssertEqual(h.link.radioPath, .ownConnection)
        h.link.stop()
    }

    // MARK: Queries

    func testGetFreqAnswersTheReckonedFrequency() async throws {
        let radio = radio(RecordingDriver())
        let h = await linked(radio)
        await send(h, command("CmdGetFreq"))
        let hz = try XCTUnwrap(radio.reckonedFrequencyHz(now: h.clock))
        XCTAssertEqual(h.tcp.sent, [CommanderReply.frequency(hz: hz)])
        XCTAssertEqual(h.tcp.sent.first.map { String(decoding: $0, as: UTF8.self) }, "<CmdFreq:9>14074.000")
        h.link.stop()
    }

    /// No radio in the app. WSJT-X's Commander client waits 30 s, four times,
    /// for each reply (`command_with_reply`, DXLabSuiteCommanderTransceiver.cpp
    /// 417–440), so silence is a Test CAT that looks dead for two minutes
    /// (bench, 2026-12-06). The link refuses at once by closing the
    /// connection, and still invents nothing.
    func testAQueryWithNoRadioDropsTheClientAtOnceAndSaysSo() async {
        for query in ["CmdGetFreq", "CmdGetTXFreq", "CmdSendMode"] {
            let h = await linked(RadioController())
            await send(h, command(query))
            XCTAssertEqual(h.tcp.sent, [], "\(query): the link does not invent an answer")
            XCTAssertEqual(h.tcp.drops, 1, "\(query): refused at once, not left waiting")
            XCTAssertEqual(h.link.radioPath, .ownConnection, query)
            XCTAssertEqual(h.link.radioNote, "The radio is not connected to the app", query)
            await send(h, command("CmdSendSplit"))
            XCTAssertEqual(h.tcp.sent, [], "\(query): bytes after the drop reach nothing")
            h.link.stop()
        }
    }

    /// The refusal is for that connection only: WSJT-X's retry, once the
    /// radio is connected, is served.
    func testAfterANoRadioRefusalAReconnectIsServed() async {
        let h = await linked(RadioController())
        await send(h, command("CmdGetFreq"))
        XCTAssertEqual(h.tcp.drops, 1)
        h.tcp.connect()
        await h.settle()
        XCTAssertEqual(h.link.radioPath, .throughApp)
        await send(h, command("CmdSendSplit"))
        XCTAssertEqual(h.tcp.sent, [CommanderReply.split(false)])
        h.link.stop()
    }

    func testGetTXFreqEqualsGetFreq() async {
        let radio = radio(RecordingDriver(), hz: 7_074_000)
        let h = await linked(radio)
        await send(h, command("CmdGetTXFreq"))
        XCTAssertEqual(h.tcp.sent, [CommanderReply.txFrequency(hz: 7_074_000)])
        h.link.stop()
    }

    func testGetModeMapsTheDataModeToDataU() async {
        let radio = radio(RecordingDriver(), mode: "RTTY")
        let h = await linked(radio)
        await send(h, command("CmdSendMode"))
        XCTAssertEqual(h.tcp.sent, [CommanderReply.mode("DATA-U")])
        radio.driverDidReportState(RadioState(frequencyHz: 14_074_000, rawMode: "USB", isTransmitting: false))
        await send(h, command("CmdSendMode"))
        XCTAssertEqual(h.tcp.sent.last, CommanderReply.mode("USB"))
        h.link.stop()
    }

    func testGetSplitIsAlwaysOff() async {
        let h = await linked(radio(RecordingDriver()))
        await send(h, command("CmdSendSplit"))
        XCTAssertEqual(h.tcp.sent, [CommanderReply.split(false)])
        h.link.stop()
    }

    // MARK: Commands

    func testSetFreqReachesTheRadio() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await send(h, command("CmdSetFreq", token("xcvrfreq", "14,074.055")))
        XCTAssertEqual(driver.events, ["freq 14074055"])
        XCTAssertEqual(h.tcp.sent, [], "a command is never answered")
        h.link.stop()
    }

    func testSetFreqModeSetsBothInOrder() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await send(h, command("CmdSetFreqMode", token("xcvrfreq", "7.074,000") + token("xcvrmode", "USB")
                                + token("preservesplitanddual", "Y")))
        XCTAssertEqual(driver.events, ["freq 7074000", "mode USB"])
        h.link.stop()
    }

    func testDataUGoesToTheRadioAsTheDataMode() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await send(h, command("CmdSetMode", token("1", "DATA-U")))
        await send(h, command("CmdSetMode", token("1", "DATA-L")))
        XCTAssertEqual(driver.events, ["mode \(ModeCatalog.dataModeToken)", "mode \(ModeCatalog.dataModeToken)"])
        h.link.stop()
    }

    func testAModeWSJTXDoesNotSendGoesNowhere() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await send(h, command("CmdSetMode", token("1", "TX;")))
        await send(h, command("CmdSetFreqMode", token("xcvrfreq", "14,074.000") + token("xcvrmode", "PKT")))
        XCTAssertEqual(driver.events, ["freq 14074000"], "an unknown mode word is never handed to the radio")
        XCTAssertEqual(driver.transmits, [])
        h.link.stop()
    }

    func testSplitRequestRaisesTheNoteAndMovesNothing() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await send(h, command("CmdQSXSplit", token("xcvrfreq", "14,075.500") + token("SuppressDual", "Y")))
        await send(h, command("CmdSplit", token("1", "on")))
        XCTAssertEqual(driver.events, [])
        let note = h.link.radioNote ?? ""
        XCTAssertTrue(note.contains("Fake It"), note)
        h.link.stop()
    }

    /// `CmdSplit off` arrives with every mode change when WSJT-X's Split is
    /// None or Fake It. It asks for no split, so it raises no warning (bench,
    /// 2026-12-07: the note told an operator on Split None to change it) —
    /// and it answers a warning a real split request raised.
    func testSplitOffRaisesNoNoteAndAnswersAStaleOne() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await send(h, command("CmdSplit", token("1", "off")))
        XCTAssertNil(h.link.radioNote)
        await send(h, command("CmdSplit", token("1", "on")))
        XCTAssertEqual(h.link.radioNote, DigitalLink.splitNote)
        await send(h, command("CmdSplit", token("1", "off")))
        XCTAssertNil(h.link.radioNote)
        XCTAssertEqual(driver.events, [])
        h.link.stop()
    }

    // MARK: Keying

    func testCmdTXKeysAndCmdSendTxSaysOn() async {
        let driver = RecordingDriver()
        let radio = radio(driver)
        let h = await linked(radio)
        await send(h, command("CmdSendTx"))
        await transmit(h)
        await send(h, command("CmdSendTx"))
        XCTAssertEqual(driver.transmits, [true])
        XCTAssertEqual(h.tcp.sent, [CommanderReply.tx(false), CommanderReply.tx(true)])
        XCTAssertEqual(radio.relayedTransmitLabel, "WSJT-X")
        h.link.stop()
    }

    /// The app's radio follows the slice picked in the SDR program. With it
    /// on the second WSJT-X's slice, keying for the first would transmit there.
    func testNoKeyWhileTheRadioIsOnAnotherWSJTXsSlice() async {
        let driver = RecordingDriver()
        let radio = radio(driver)
        let h = await linked(radio)
        let peerB = UDPPeer(host: "127.0.0.1", port: 50_999)
        await h.datagram(WSJTXWire.status(id: "WSJT-X - SliceB", dialHz: 7_074_000), from: peerB)
        radio.driverDidReportState(RadioState(frequencyHz: 7_074_000, rawMode: "RTTY", isTransmitting: false))
        await transmit(h)
        XCTAssertEqual(driver.transmits, [])
        XCTAssertEqual(h.link.radioNote, DigitalLink.sameSliceNote)
        // Its own slice picked again: keyed, and the note gone.
        radio.driverDidReportState(RadioState(frequencyHz: 14_074_000, rawMode: "RTTY", isTransmitting: false))
        await transmit(h)
        XCTAssertEqual(driver.transmits, [true])
        XCTAssertNil(h.link.radioNote)
        // FT4 four kilohertz up from FT8, as on 30 m, is not the same place.
        await h.datagram(WSJTXWire.status(id: "WSJT-X - SliceB", dialHz: 14_078_000, mode: "FT4"), from: peerB)
        XCTAssertNil(h.link.sharingNote)
        await transmit(h)
        XCTAssertNil(h.link.radioNote)
        h.link.stop()
    }

    /// A second WSJT-X still being heard does not hold the first one's key.
    func testTheFirstWSJTXGoingSilentUnkeysWhateverElseIsHeard() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await transmit(h)
        h.clock = h.clock.addingTimeInterval(46)
        await h.datagram(WSJTXWire.status(id: "WSJT-X - SliceB", dialHz: 7_074_000),
                         from: UDPPeer(host: "127.0.0.1", port: 50_999))
        h.link.tick()
        XCTAssertEqual(h.link.phase, .linked)
        XCTAssertEqual(driver.transmits, [true, false])
        await transmit(h)
        XCTAssertEqual(driver.transmits, [true, false], "not keyed again while it is silent")
        h.link.stop()
    }

    func testCmdRXUnkeys() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await transmit(h)
        await send(h, command("CmdRX"))
        await send(h, command("CmdSendTx"))
        XCTAssertEqual(driver.transmits, [true, false])
        XCTAssertEqual(h.tcp.sent, [CommanderReply.tx(false)])
        h.link.stop()
    }

    func testRadioThatCannotBeKeyedAnswersOffWithTheReason() async {
        let h = await linked(radio(RadioControllerRelayedTransmitTests.PlainDriver()))
        await transmit(h)
        await send(h, command("CmdSendTx"))
        XCTAssertEqual(h.tcp.sent, [CommanderReply.tx(false)])
        XCTAssertEqual(h.link.radioNote, "This radio cannot be keyed from the app — set WSJT-X's PTT to VOX "
                       + "if the radio keys on audio")
        h.link.stop()
    }

    // MARK: A radio keyed by its driver's own key for a program

    /// A radio reached through an SDR program: no CAT transmit command, but
    /// a key of its own for a program that brings its own audio. `CmdTX` and
    /// `CmdRX` reach it exactly as they reach a radio keyed over CAT.
    func testCmdTXKeysARadioThroughItsDriversOwnProgramKey() async {
        let driver = RadioControllerRelayedTransmitTests.ProgramKeyableDriver()
        let radio = radio(driver)
        let h = await linked(radio)
        await transmit(h)
        await send(h, command("CmdSendTx"))
        XCTAssertEqual(driver.keys, [true])
        XCTAssertEqual(h.tcp.sent, [CommanderReply.tx(true)])
        XCTAssertNil(h.link.radioNote)
        await send(h, command("CmdRX"))
        XCTAssertEqual(driver.keys, [true, false])
        h.link.stop()
    }

    func testADroppedClientUnkeysTheDriversOwnProgramKey() async {
        let driver = RadioControllerRelayedTransmitTests.ProgramKeyableDriver()
        let h = await linked(radio(driver))
        await transmit(h)
        h.tcp.drop()
        await h.settle()
        XCTAssertEqual(driver.keys, [true, false])
        h.link.stop()
    }

    /// The radio would not key, or dropped out of transmit. WSJT-X asks
    /// whether the radio is transmitting only in the second after `CmdTX`
    /// (`do_ptt`, DXLabSuiteCommanderTransceiver.cpp 150–196), so it would
    /// send the rest of its transmission into a radio in receive. The link
    /// closes its connection, which makes it stop and report at once, and
    /// the panel carries the driver's reason.
    func testALostKeyDropsTheClientAndSaysWhy() async {
        let driver = RadioControllerRelayedTransmitTests.ProgramKeyableDriver()
        let radio = radio(driver)
        let h = await linked(radio)
        await transmit(h)
        XCTAssertEqual(radio.relayedTransmitLabel, "WSJT-X")

        driver.onProgramTransmitLost?("The radio did not stay in transmit.")
        await h.settle()
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertEqual(h.tcp.drops, 1)
        XCTAssertEqual(h.link.radioPath, .ownConnection)
        XCTAssertEqual(h.link.radioNote, "The radio did not stay in transmit.")
        XCTAssertEqual(driver.keys, [true], "the driver withdrew the key itself; the app sends no second unkey")
        await send(h, command("CmdSendTx"))
        XCTAssertEqual(h.tcp.sent, [], "bytes after the drop reach nothing")
        h.link.stop()
    }

    /// Once the link is let go it no longer listens for the radio's report.
    func testLettingTheLinkGoStopsListeningForALostKey() async {
        let driver = RadioControllerRelayedTransmitTests.ProgramKeyableDriver()
        let radio = radio(driver)
        let h = await linked(radio)
        XCTAssertNotNil(radio.onRelayedTransmitLost)
        h.link.stop()
        XCTAssertNil(radio.onRelayedTransmitLost)
    }

    func testTransmitWithNoRadioKeysNothingAndSaysWhy() async {
        let radio = RadioController()
        let h = await linked(radio)
        await transmit(h)
        await send(h, command("CmdSendTx"))
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertEqual(h.tcp.sent, [CommanderReply.tx(false)])
        XCTAssertEqual(h.link.radioNote, "The radio is not connected to the app")
        h.link.stop()
    }

    func testNothingKeysOnStartOrOnClientConnect() async {
        let driver = RecordingDriver()
        let radio = radio(driver)
        let h = DigitalLinkHarness(radio: radio)
        h.link.start(.init())
        h.tcp.connect()
        await h.settle()
        await h.datagram(WSJTXWire.heartbeat())
        await h.datagram(WSJTXWire.status())
        await h.datagram(WSJTXWire.decode(WSJTXWire.decodeValue("CQ K1ABC FN42")))
        for name in ["CmdGetFreq", "CmdGetTXFreq", "CmdSendSplit", "CmdSendMode", "CmdSendTx"] {
            await send(h, command(name))
        }
        h.link.moveSelection(by: 1)
        h.link.answerSelected()
        h.link.setMode("FT4")
        XCTAssertEqual(driver.transmits, [])
        XCTAssertNil(radio.relayedTransmitLabel)
        h.link.stop()
        XCTAssertEqual(driver.transmits, [])
    }

    func testTransmitBeforeAHeartbeatKeysNothing() async {
        let driver = RecordingDriver()
        let h = DigitalLinkHarness(radio: radio(driver))
        h.link.start(.init())
        h.tcp.connect()
        await h.settle()
        await transmit(h)
        XCTAssertEqual(driver.transmits, [], "no heartbeat, no key: nothing would notice the program dying")
        XCTAssertNotNil(h.link.radioNote)
        h.link.stop()
    }

    func testTransmitFromASecondConnectionKeysNothing() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        h.tcp.connect()
        await h.settle()
        await transmit(h)
        XCTAssertEqual(driver.transmits, [])
        h.link.stop()
    }

    func testASecondConnectionLetsGoOfAHeldKey() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await transmit(h)
        h.tcp.connect()
        await h.settle()
        XCTAssertEqual(driver.transmits, [true, false])
        h.link.stop()
    }

    // MARK: What unkeys (each must reach the driver)

    func testClientDropUnkeys() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await transmit(h)
        h.tcp.drop()
        await h.settle()
        XCTAssertEqual(driver.transmits, [true, false])
        XCTAssertEqual(h.link.radioPath, .ownConnection)
        h.link.stop()
    }

    func testARepeatedDropIsHarmless() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await transmit(h)
        h.tcp.drop()
        h.tcp.drop()
        await h.settle()
        XCTAssertEqual(driver.transmits, [true, false])
        h.link.stop()
        XCTAssertEqual(driver.transmits, [true, false])
    }

    func testHeartbeatLossUnkeys() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await transmit(h)
        h.clock = h.clock.addingTimeInterval(46)
        h.link.tick()
        XCTAssertEqual(h.link.phase, .lost)
        XCTAssertEqual(driver.transmits, [true, false])
        await transmit(h)
        XCTAssertEqual(driver.transmits, [true, false], "a lost link does not key again")
        h.link.stop()
    }

    func testStopUnkeys() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await transmit(h)
        h.link.stop()
        XCTAssertEqual(driver.transmits, [true, false])
        XCTAssertTrue(h.tcp.isClosed)
    }

    func testHaltUnkeys() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await transmit(h)
        h.link.haltTransmit()
        XCTAssertEqual(driver.transmits, [true, false])
        XCTAssertEqual(h.udp.sent.last?.0, WSJTXCommand.haltTx(id: "WSJT-X", autoTxOnly: false).encoded(schema: 3))
        h.link.stop()
    }

    func testAConfigChangeRestartUnkeys() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await transmit(h)
        h.link.start(.init(radioPort: 52003))
        XCTAssertEqual(driver.transmits, [true, false])
        XCTAssertTrue(h.tcps[0].isClosed)
        h.link.stop()
    }

    func testWSJTXClosingUnkeys() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await transmit(h)
        await h.datagram(WSJTXWire.close())
        XCTAssertEqual(driver.transmits, [true, false])
        h.link.stop()
    }

    func testRadioDisconnectClearsTheHold() async {
        let driver = RecordingDriver()
        let radio = radio(driver)
        let h = await linked(radio)
        await transmit(h)
        radio.disconnect()
        XCTAssertEqual(driver.transmits, [true, false])
        await send(h, command("CmdSendTx"))
        XCTAssertEqual(h.tcp.sent, [CommanderReply.tx(false)])
        // The radio comes back: nothing re-keys it on its own.
        radio.connect(settings: Self.settings())
        await h.settle()
        XCTAssertEqual(driver.transmits, [true, false])
        h.link.stop()
        XCTAssertEqual(driver.transmits, [true, false], "nothing held, nothing sent")
    }

    // MARK: Late arrivals and untrusted bytes

    func testATransmitRequestAfterStopKeysNothing() async throws {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        let late = try XCTUnwrap(h.tcp.onReceive)
        let lateConnect = try XCTUnwrap(h.tcp.onClientConnected)
        h.link.stop()
        lateConnect()
        late(command("CmdTX"))
        await h.settle()
        XCTAssertEqual(driver.transmits, [])
        XCTAssertEqual(h.link.radioPath, .ownConnection)
    }

    func testATransmitRequestAfterTheDropKeysNothing() async throws {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        h.tcp.drop()
        await h.settle()
        await transmit(h)
        XCTAssertEqual(driver.transmits, [])
        h.link.stop()
    }

    /// Each malformed or oversized read breaks the framing: it changes
    /// nothing and costs the client its connection (ruling R13); a clean
    /// reconnect works as before. A well-framed command the app does not know
    /// is not a violation.
    func testMalformedAndOversizedReadsChangeNothingAndDropTheClient() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        let bad: [Data] = [
            Data("<command:99999>CmdTX<parameters:0>".utf8),
            Data(repeating: UInt8(ascii: "<"), count: 20_000),
            Data((0..<10_000).map { UInt8(truncatingIfNeeded: $0) }),
            Data("<parameters:0><command:5>CmdTX".utf8),
        ]
        for (n, data) in bad.enumerated() {
            await send(h, data)
            XCTAssertEqual(h.tcp.drops, n + 1, "read \(n) drops the client")
            XCTAssertEqual(h.link.radioPath, .ownConnection)
            h.tcp.connect()
            await h.settle()
        }
        await send(h, Data("<command:4>CmdT<parameters:0>".utf8))
        XCTAssertEqual(h.tcp.drops, bad.count, "an unknown command is well framed")
        XCTAssertEqual(driver.transmits, [])
        XCTAssertEqual(driver.events, [])
        XCTAssertEqual(h.tcp.sent, [])
        await send(h, command("CmdSendSplit"))
        XCTAssertEqual(h.tcp.sent, [CommanderReply.split(false)], "a clean connection is served")
        h.link.stop()
    }

    /// The browser route (ruling R13): a web page can make the browser send
    /// an HTTP request to 127.0.0.1:52002 with a Commander command as its
    /// body. The request line comes first, so nothing in it is acted on, the
    /// client is dropped, and a held key is let go as on any drop.
    func testAnHTTPRequestCarryingCmdTXKeysNothingAndDropsTheClient() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        let body = "<command:5>CmdTX<parameters:0>"
        let request = "POST / HTTP/1.1\r\nHost: 127.0.0.1:52002\r\nContent-Type: text/plain\r\n"
            + "Content-Length: \(body.utf8.count)\r\n\r\n" + body
        await send(h, Data(request.utf8))
        XCTAssertEqual(driver.transmits, [])
        XCTAssertEqual(h.tcp.drops, 1)
        XCTAssertEqual(h.link.radioPath, .ownConnection)
        XCTAssertEqual(h.link.radioNote, DigitalLink.strayClientNote)
        await transmit(h)
        XCTAssertEqual(driver.transmits, [], "bytes after the drop reach nothing")
        h.link.stop()
    }

    func testStrayBytesAfterAKeyLetItGo() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await transmit(h)
        await send(h, Data("GET / HTTP/1.1\r\n\r\n".utf8))
        XCTAssertEqual(driver.transmits, [true, false])
        XCTAssertEqual(h.tcp.drops, 1)
        h.link.stop()
    }

    /// A good command and garbage in one read: none of that read is acted on.
    func testAReadThatBreaksTheFramingIsNotActedOnAtAll() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await send(h, command("CmdTX") + Data("\r\n".utf8))
        XCTAssertEqual(driver.transmits, [])
        XCTAssertEqual(h.tcp.drops, 1)
        h.link.stop()
    }

    func testACleanStreamIsNeverDropped() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await send(h, command("CmdSendSplit") + command("CmdTX"))
        await send(h, command("CmdSetFreq", token("xcvrfreq", "14,074.055")).prefix(9))
        await send(h, command("CmdSetFreq", token("xcvrfreq", "14,074.055")).dropFirst(9))
        await send(h, command("CmdRX"))
        XCTAssertEqual(h.tcp.drops, 0)
        XCTAssertEqual(driver.transmits, [true, false])
        XCTAssertEqual(driver.events, ["tx true", "freq 14074055", "tx false"])
        h.link.stop()
    }

    func testAPartialReadIsAPartialCommand() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        let whole = command("CmdTX")
        await send(h, whole.prefix(7))
        XCTAssertEqual(driver.transmits, [])
        await send(h, whole.dropFirst(7))
        XCTAssertEqual(driver.transmits, [true])
        h.link.stop()
    }

    func testANewConnectionStartsWithAnEmptyParser() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await send(h, Data("<command:5>Cm".utf8))
        h.tcp.drop()
        h.tcp.connect()
        await h.settle()
        await send(h, Data("dTX<parameters:0>".utf8))
        XCTAssertEqual(driver.transmits, [], "a tail from the old connection never completes a command")
        XCTAssertEqual(h.tcp.drops, 1, "on a new connection it is not a command at all")
        h.tcp.connect()
        await h.settle()
        await send(h, command("CmdSendSplit"))
        XCTAssertEqual(h.tcp.sent, [CommanderReply.split(false)])
        h.link.stop()
    }

    // MARK: A stale note

    /// A note that said why the key was refused goes once a key goes through.
    func testASuccessfulKeyClearsTheNotKeyedNote() async {
        let driver = RecordingDriver()
        let h = DigitalLinkHarness(radio: radio(driver))
        h.programRunning = true
        h.link.start(.init())
        h.tcp.connect()
        await h.settle()
        await transmit(h)
        XCTAssertEqual(h.link.radioNote, DigitalLink.noHeartbeatNote)
        await h.datagram(WSJTXWire.heartbeat())
        await transmit(h)
        XCTAssertEqual(driver.transmits, [true])
        XCTAssertNil(h.link.radioNote)
        h.link.stop()
    }

    func testASuccessfulKeyLeavesTheSplitNote() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await send(h, command("CmdSplit", token("1", "on")))
        await transmit(h)
        XCTAssertEqual(driver.transmits, [true])
        XCTAssertEqual(h.link.radioNote, DigitalLink.splitNote, "split is still not done: the note stands")
        h.link.stop()
    }

    // MARK: App quit

    /// Quitting with the relay keyed: the unkey reaches the driver, and then
    /// the radio is brought down — which closes its transport behind the
    /// queued unkey, so it is written before the process exits (final review,
    /// C2). This proves the order at the driver, not that the bytes left.
    func testQuittingWithTheKeyHeldUnkeysThenDisconnectsTheRadio() async {
        let driver = RecordingDriver()
        let radio = radio(driver)
        let h = DigitalLinkHarness(radio: radio)
        h.programRunning = true
        let ownership = DecodeListOwnership(link: { h.link })
        let window = UUID()
        ownership.windowOpened(window, hooks: .init(preparePanel: {}, panelOnScreen: { _ in }, showList: {},
                                                    isFrontmost: { true }, title: { "Log" }))
        ownership.take(window, config: .init(), sink: nil)
        await h.datagram(WSJTXWire.heartbeat())
        h.tcp.connect()
        await h.settle()
        await transmit(h)
        XCTAssertEqual(driver.events, ["tx true"])

        ownership.applicationWillTerminate()
        XCTAssertEqual(driver.events, ["tx true", "tx false", "stop"], "unkeyed, then the radio brought down")
        XCTAssertFalse(radio.isConnected)
        XCTAssertEqual(h.link.phase, .off)
    }

    // MARK: The server's own order (`TCPServer.steps`)

    /// A reconnect that arrives in the same wake as the old connection's
    /// close: the old client's read (where its EOF is seen) comes before the
    /// accept, so the new connection is taken, not refused as a second one.
    func testTheServerReadsItsClientBeforeAcceptingAnother() {
        XCTAssertEqual(TCPServer.steps(dropRequested: false, clientReadable: true, listenerReadable: true),
                       [.readClient, .accept])
        XCTAssertEqual(TCPServer.steps(dropRequested: false, clientReadable: false, listenerReadable: true),
                       [.accept])
        XCTAssertEqual(TCPServer.steps(dropRequested: false, clientReadable: true, listenerReadable: false),
                       [.readClient])
    }

    /// A client being dropped is dropped first and never read.
    func testADroppedClientIsDroppedFirstAndNotRead() {
        XCTAssertEqual(TCPServer.steps(dropRequested: true, clientReadable: true, listenerReadable: true),
                       [.dropClient, .accept])
        XCTAssertEqual(TCPServer.steps(dropRequested: true, clientReadable: false, listenerReadable: false),
                       [.dropClient])
    }
}
