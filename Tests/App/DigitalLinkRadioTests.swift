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
        func stop() {}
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

    func testGetFreqWithNoRadioAnswersNothingAndSaysSo() async {
        let h = await linked(RadioController())
        await send(h, command("CmdGetFreq"))
        await send(h, command("CmdGetTXFreq"))
        await send(h, command("CmdSendMode"))
        XCTAssertEqual(h.tcp.sent, [], "the link does not invent a frequency")
        XCTAssertEqual(h.link.radioNote, "The radio is not connected to the app")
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
        XCTAssertEqual(h.link.radioNote, "This radio cannot be keyed from the app — set WSJT-X's PTT to VOX")
        h.link.stop()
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

    func testMalformedAndOversizedReadsChangeNothing() async {
        let driver = RecordingDriver()
        let h = await linked(radio(driver))
        await send(h, Data("<command:99999>CmdTX<parameters:0>".utf8))
        await send(h, Data("<command:4>CmdT<parameters:0>".utf8))
        await send(h, Data(repeating: UInt8(ascii: "<"), count: 20_000))
        await send(h, Data((0..<10_000).map { UInt8(truncatingIfNeeded: $0) }))
        await send(h, Data("<parameters:0><command:5>CmdTX".utf8))
        XCTAssertEqual(driver.transmits, [])
        XCTAssertEqual(driver.events, [])
        XCTAssertEqual(h.tcp.sent, [])
        await send(h, command("CmdSendSplit"))
        XCTAssertEqual(h.tcp.sent, [CommanderReply.split(false)], "the stream recovers")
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
        await send(h, command("CmdSendSplit"))
        XCTAssertEqual(h.tcp.sent, [CommanderReply.split(false)])
        h.link.stop()
    }
}
