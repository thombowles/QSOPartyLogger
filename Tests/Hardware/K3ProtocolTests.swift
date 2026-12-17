import XCTest
@testable import QSOPartyLogger

/// In-memory transport for driver tests — records writes, replays canned data.
final class MockSerialTransport: SerialTransport, @unchecked Sendable {
    var isOpen = true
    var onReceive: (@Sendable (Data) -> Void)?
    private(set) var written: [String] = []
    private(set) var lineStates: [(SerialLine, Bool)] = []
    private let lock = NSLock()

    func open(baudRate: Int) throws {}
    func close() { isOpen = false }

    func write(_ data: Data) {
        lock.withLock { written.append(String(data: data, encoding: .utf8) ?? "") }
    }

    func set(line: SerialLine, active: Bool) {
        lock.withLock { lineStates.append((line, active)) }
    }

    func inject(_ text: String) {
        onReceive?(Data(text.utf8))
    }

    /// Inject raw bytes. `inject` encodes UTF-8, which mangles the high-bit
    /// bytes an `IC` response is made of — the driver decodes ISO Latin-1,
    /// where every byte is exactly one character.
    func injectBytes(_ bytes: [UInt8]) {
        onReceive?(Data(bytes))
    }

    func clearWritten() {
        lock.withLock { written.removeAll() }
    }

    var allWritten: String {
        lock.withLock { written.joined() }
    }

    /// Every poll string any driver here writes on its timer.
    static let pollStrings = [ElecraftProtocol.pollCommands, ElecraftKXDriver.pollCommands]

    /// Writes with the periodic poll filtered out.
    ///
    /// `start` schedules a repeating poll on its own queue, so a test that
    /// asserts *exactly* what a command emitted would race it. Filtering the
    /// poll makes those assertions deterministic instead of merely usually
    /// true, which is the difference between a test and a flake.
    var writtenExcludingPolls: String {
        lock.withLock {
            written.filter { !Self.isPoll($0) }.joined()
        }
    }

    /// A poll string, or the family's poll with the extras a driver adds, in
    /// the order it adds them — on a KX `DT;` in DATA, then `KY;` always; on
    /// a K3 `KY;` only while a message is out; on both `TB;` while the text
    /// is read, `TQ;` while a message is out.
    static func isPoll(_ write: String) -> Bool {
        if pollStrings.contains(write) { return true }
        guard write.hasPrefix(ElecraftProtocol.pollCommands) else { return false }
        var rest = Substring(write.dropFirst(ElecraftProtocol.pollCommands.count))
        while let extra = ["DT;", "KY;", "TB;", "TQ;"].first(where: { rest.hasPrefix($0) }) {
            rest = rest.dropFirst(extra.count)
        }
        return rest.isEmpty
    }
}

final class K3ProtocolTests: XCTestCase {

    /// Build a spec-exact IF response: `IF[f]*****+yyyyrx*00tmvspbd1*;`
    func ifResponse(freqHz: Int, tx: Bool = false, modeDigit: Character = "3",
                    subMode: Character = "0") -> String {
        String(format: "IF%011d", freqHz)   // [0-12]
            + "     "                        // [13-17] 5 blanks
            + "+0000"                        // [18-22] RIT sign+offset
            + "0"                            // [23] RIT off
            + "0"                            // [24] XIT off
            + " 00"                          // [25-27]
            + (tx ? "1" : "0")               // [28] TX flag
            + String(modeDigit)              // [29] mode
            + "0"                            // [30] VFO A
            + "0"                            // [31] scan
            + "0"                            // [32] split
            + "0"                            // [33] b
            + String(subMode)                // [34] data sub-mode (K31)
            + "1"                            // [35]
            + " ;"                           // [36-37]
    }

    func testIFResponseLength() {
        XCTAssertEqual(ifResponse(freqHz: 14_042_000).count, 38, "spec-exact IF is 38 chars")
    }

    func testParseIF() throws {
        let state = try XCTUnwrap(ElecraftProtocol.parseIF(ifResponse(freqHz: 14_042_000)))
        XCTAssertEqual(state.frequencyHz, 14_042_000)
        XCTAssertEqual(state.frequencyKHz, 14042)
        XCTAssertEqual(state.rawMode, "CW")
        XCTAssertEqual(state.band, .m20)
        XCTAssertFalse(state.isTransmitting)
    }

    func testParseIFTransmitAndModes() throws {
        let tx = try XCTUnwrap(ElecraftProtocol.parseIF(ifResponse(freqHz: 7_040_000, tx: true)))
        XCTAssertTrue(tx.isTransmitting)
        XCTAssertEqual(tx.band, .m40)

        let usb = try XCTUnwrap(ElecraftProtocol.parseIF(ifResponse(freqHz: 14_240_000, modeDigit: "2")))
        XCTAssertEqual(usb.rawMode, "USB")
        XCTAssertEqual(usb.modeClass, .phone)

        let data = try XCTUnwrap(ElecraftProtocol.parseIF(ifResponse(freqHz: 14_080_000, modeDigit: "6")))
        XCTAssertEqual(data.modeClass, .digital)

        let cwr = try XCTUnwrap(ElecraftProtocol.parseIF(ifResponse(freqHz: 14_042_000, modeDigit: "7")))
        XCTAssertEqual(cwr.rawMode, "CW")
    }

    func testParseIFRejectsGarbage() {
        XCTAssertNil(ElecraftProtocol.parseIF("FA00014042000;"))
        XCTAssertNil(ElecraftProtocol.parseIF("IF123"))
        XCTAssertNil(ElecraftProtocol.parseIF(""))
        XCTAssertNil(ElecraftProtocol.parseIF("?;"))
    }

    func testParseSimpleResponses() {
        XCTAssertEqual(ElecraftProtocol.parseFA("FA00014042000;"), 14_042_000)
        XCTAssertEqual(ElecraftProtocol.parseMD("MD3;"), .cw)
        XCTAssertEqual(ElecraftProtocol.parseMD("MD9;"), .dataReverse)
        XCTAssertEqual(ElecraftProtocol.parseKS("KS028;"), 28)
        XCTAssertNil(ElecraftProtocol.parseFA("FA;"))
    }

    /// `KS` "nnn is 008-050 (8-50 WPM)" (Pgmrs Ref G5) — a reading outside
    /// that range is not the radio speaking, it is line noise, and RF on the
    /// serial line during a transmission is the classic source. Believing one
    /// is what sent the speed sync to its 8/50 clamp rails mid-message
    /// (2026-08-29): a single flipped bit turns "KS015;" into "KS815;", the
    /// app adopts 815, and the write-back clamps it to 50 on the radio's
    /// front panel while the message on the air jumps with it.
    func testParseKSRejectsSpeedsTheRadioCannotReport() {
        XCTAssertEqual(ElecraftProtocol.parseKS("KS008;"), 8)
        XCTAssertEqual(ElecraftProtocol.parseKS("KS050;"), 50)
        XCTAssertNil(ElecraftProtocol.parseKS("KS815;"))
        XCTAssertNil(ElecraftProtocol.parseKS("KS005;"))
        XCTAssertNil(ElecraftProtocol.parseKS("KS000;"))
        XCTAssertNil(ElecraftProtocol.parseKS("KS999;"))
    }

    func testCommandBuilders() {
        XCTAssertEqual(ElecraftProtocol.cmdSetFrequency(hz: 14_042_000), "FA00014042000;")
        XCTAssertEqual(ElecraftProtocol.cmdSetKeyerSpeed(wpm: 28), "KS028;")
        XCTAssertEqual(ElecraftProtocol.cmdSetKeyerSpeed(wpm: 99), "KS050;", "clamped to 50")
        XCTAssertEqual(ElecraftProtocol.cmdSetKeyerSpeed(wpm: 1), "KS008;", "clamped to 8")
    }

    func testCmdSetMode() {
        XCTAssertEqual(ElecraftProtocol.cmdSetMode(rawMode: "CW", frequencyHz: 14_040_000), "MD3;")
        XCTAssertEqual(
            ElecraftProtocol.cmdSetMode(rawMode: "SSB", frequencyHz: 14_200_000), "MD2;",
            "SSB above 10 MHz is USB"
        )
        XCTAssertEqual(
            ElecraftProtocol.cmdSetMode(rawMode: "SSB", frequencyHz: 7_200_000), "MD1;",
            "SSB below 10 MHz is LSB"
        )
        XCTAssertEqual(ElecraftProtocol.cmdSetMode(rawMode: "USB", frequencyHz: 7_200_000), "MD2;")
        XCTAssertEqual(ElecraftProtocol.cmdSetMode(rawMode: "LSB", frequencyHz: 14_200_000), "MD1;")
        XCTAssertEqual(ElecraftProtocol.cmdSetMode(rawMode: "RTTY", frequencyHz: 14_080_000), "MD6;")
        XCTAssertEqual(ElecraftProtocol.cmdSetMode(rawMode: "AM", frequencyHz: 14_200_000), "MD5;")
        XCTAssertEqual(ElecraftProtocol.cmdSetMode(rawMode: "FM", frequencyHz: 29_600_000), "MD4;")
        XCTAssertNil(ElecraftProtocol.cmdSetMode(rawMode: "???", frequencyHz: 14_000_000))
    }

    /// A K3 has key lines, so it is keyed directly and only directly
    /// (Article 11) and this driver has no internal-keyer path. Asserted on
    /// the wire: nothing it does in a full session may put a `KY` on the port.
    ///
    /// This matters more on a K3 than elsewhere. Programmer's Reference rev G5
    /// documents `KYW` as delaying "any following host commands … until the
    /// current message has been sent … e.g., KS (keyer speed)" — exactly the
    /// deferred speed change the constitution forbids. Not sending `KY` at all
    /// is what puts that trap out of reach.
    func testDriverNeverSendsKY() {
        let mock = MockSerialTransport()
        let driver = ElecraftK3Driver()
        driver.start(transport: mock)
        driver.setFrequency(hz: 14_042_000)
        driver.setMode(rawMode: "CW")
        driver.setKeyerSpeed(wpm: 28)
        // Two poll cycles, so the poll loop gets its chance to ask as well.
        Thread.sleep(forTimeInterval: 1.2)
        driver.stop()

        XCTAssertFalse(mock.allWritten.contains("KY"), "wrote: \(mock.allWritten)")
    }

    func testDriverIsNotAnInternalKeyerDriver() {
        XCTAssertFalse(
            ElecraftK3Driver() is any InternalKeyerDriver,
            "a K3 is keyed from its key line — it must not offer an internal-keyer path"
        )
    }

    func testDriverStartSendsSetupAndPolls() {
        let mock = MockSerialTransport()
        let driver = ElecraftK3Driver()
        driver.start(transport: mock)
        XCTAssertTrue(mock.allWritten.contains("AI0;"))
        XCTAssertTrue(mock.allWritten.contains("K31;"))

        let expectation = expectation(description: "poll happens")
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) {
            if mock.allWritten.contains("IF;") { expectation.fulfill() }
        }
        wait(for: [expectation], timeout: 2.0)
        driver.stop()
    }

    func testDriverParsesFragmentedResponses() {
        let mock = MockSerialTransport()
        let driver = ElecraftK3Driver()

        let got = expectation(description: "state delivered")
        nonisolated(unsafe) var received: RadioState?
        driver.onStateChange = { state in
            received = state
            got.fulfill()
        }
        driver.start(transport: mock)

        // Response arrives split across two reads.
        let full = ifResponse(freqHz: 14_042_000)
        let mid = full.index(full.startIndex, offsetBy: 9)
        mock.inject(String(full[..<mid]))
        mock.inject(String(full[mid...]))

        wait(for: [got], timeout: 2.0)
        XCTAssertEqual(received?.frequencyKHz, 14042)
        XCTAssertEqual(received?.rawMode, "CW")
        driver.stop()
    }

    /// The recordings gate (2026-12-17) through the driver's own `IF`
    /// parsing: G5 `MD` digits 1 (LSB), 2 (USB), 4 (FM) and 5 (AM) are
    /// voice modes, where a recording keys — the operator's SSB on a K3
    /// exactly as before — and 3 (CW), 6 (DATA), 7 (CW-REV) and 9
    /// (DATA-REV) are not. The mode read is VFO A's; in SPLIT the K3
    /// transmits on VFO B, which the app does not read (the README says so).
    func testTheModesAK3ReportsReachTheRecordingsGate() {
        for (digit, mode, voice) in [("1", "LSB", true), ("2", "USB", true), ("4", "FM", true), ("5", "AM", true),
                                     ("3", "CW", false), ("6", "RTTY", false), ("7", "CW", false),
                                     ("9", "RTTY", false)] {
            let mock = MockSerialTransport()
            let driver = ElecraftK3Driver(polls: false)
            nonisolated(unsafe) var received: RadioState?
            driver.onStateChange = { received = $0 }
            driver.start(transport: mock)
            mock.inject(ifResponse(freqHz: 14_250_000, modeDigit: Character(digit)))
            XCTAssertEqual(received?.rawMode, mode, "MD\(digit)")
            XCTAssertEqual(RadioController.recordingModeReason(rawMode: received?.rawMode) == nil, voice,
                           "MD\(digit)")
            driver.stop()
        }
    }

    func testDriverDeduplicatesUnchangedState() {
        let mock = MockSerialTransport()
        let driver = ElecraftK3Driver()
        nonisolated(unsafe) var count = 0
        let first = expectation(description: "first state")
        driver.onStateChange = { _ in
            count += 1
            if count == 1 { first.fulfill() }
        }
        driver.start(transport: mock)
        mock.inject(ifResponse(freqHz: 14_042_000))
        mock.inject(ifResponse(freqHz: 14_042_000))  // identical — no second callback
        mock.inject(ifResponse(freqHz: 14_042_000))
        wait(for: [first], timeout: 2.0)
        // Give the identical injections a moment to (not) fire.
        Thread.sleep(forTimeInterval: 0.1)
        XCTAssertEqual(count, 1)
        driver.stop()
    }

    func testCWKeyerTogglesConfiguredLine() {
        let mock = MockSerialTransport()
        let keyer = CWKeyer(
            transport: mock,
            config: KeyerLineConfig(keyLine: .dtr, pttLine: nil, pttEnabled: false),
            wpm: 40
        )
        keyer.send("E")
        // E at 40 WPM = 30 ms down; allow generous time.
        let deadline = Date().addingTimeInterval(2)
        while keyer.isIdle == false && Date() < deadline {
            Thread.sleep(forTimeInterval: 0.01)
        }
        Thread.sleep(forTimeInterval: 0.1)
        let dtrEvents = mock.lineStates.filter { $0.0 == .dtr }
        XCTAssertTrue(dtrEvents.contains { $0.1 == true }, "key down happened")
        XCTAssertEqual(dtrEvents.last?.1, false, "ends key-up")
        keyer.shutdown()
    }

    func testCWKeyerAbortForcesKeyUp() {
        let mock = MockSerialTransport()
        let keyer = CWKeyer(
            transport: mock,
            config: KeyerLineConfig(keyLine: .dtr, pttLine: .rts, pttEnabled: true, pttLeadMs: 10, pttTailMs: 10),
            wpm: 8
        )
        keyer.send("CQ CQ CQ TEST CQ CQ CQ TEST")
        Thread.sleep(forTimeInterval: 0.15)
        keyer.abort()
        Thread.sleep(forTimeInterval: 0.05)
        XCTAssertEqual(mock.lineStates.last(where: { $0.0 == .dtr })?.1, false)
        XCTAssertEqual(mock.lineStates.last(where: { $0.0 == .rts })?.1, false)
        keyer.shutdown()
    }

    func testRegistryHasK3() {
        XCTAssertNotNil(RadioRegistry.descriptor(id: "elecraft-k3"))
        XCTAssertEqual(RadioRegistry.descriptor(id: "elecraft-k3")?.defaultBaud, 38400)
        XCTAssertEqual(RadioRegistry.descriptor(id: "elecraft-k3")?.baudRates, [4800, 9600, 19200, 38400])
    }

    // MARK: OM — model and voice memory count

    /// Programmer's Reference G5, OM entry: "OM APXSDFfLVR--;" with a missing
    /// module's letter replaced by a dash. D at index 4 is the KDVR3.
    func testParseOMK3WithRecorderHasEightMemories() throws {
        let result = try XCTUnwrap(ElecraftProtocol.parseOM("OM APXSDFfLVR--;"))
        XCTAssertEqual(result.model, .k3)
        XCTAssertEqual(result.voice, .available(count: 8))
    }

    func testParseOMK3WithoutRecorderIsNotInstalled() throws {
        let result = try XCTUnwrap(ElecraftProtocol.parseOM("OM -P-S--------;"))
        XCTAssertEqual(result.model, .k3)
        XCTAssertEqual(result.voice, .notInstalled)
    }

    /// The reference prints the K3 example with a space after OM. Tolerate both.
    func testParseOMWithoutTheSpace() throws {
        let result = try XCTUnwrap(ElecraftProtocol.parseOM("OMAPXSDFfLVR--;"))
        XCTAssertEqual(result.voice, .available(count: 8))
    }

    /// KX3 and KX2 have the recorder built in — two memories, nothing to detect.
    /// The trailing 0n is the product identifier: 1 = KX2, 2 = KX3.
    func testParseOMKX2() throws {
        let result = try XCTUnwrap(ElecraftProtocol.parseOM("OM A-F-------01;"))
        XCTAssertEqual(result.model, .kx2)
        XCTAssertEqual(result.voice, .available(count: 2))
    }

    func testParseOMKX3() throws {
        let result = try XCTUnwrap(ElecraftProtocol.parseOM("OM A-F-------02;"))
        XCTAssertEqual(result.model, .kx3)
        XCTAssertEqual(result.voice, .available(count: 2))
    }

    /// Radios do send partial lines. A driver that traps on one takes the app
    /// down mid-contest (Article 13).
    func testParseOMRejectsTruncatedAndForeignResponses() {
        XCTAssertNil(ElecraftProtocol.parseOM("OM APX;"))
        XCTAssertNil(ElecraftProtocol.parseOM("OM;"))
        XCTAssertNil(ElecraftProtocol.parseOM(""))
        XCTAssertNil(ElecraftProtocol.parseOM("IF00014042000;"))
    }

    /// The reference reserves the K3's trailing dashes "for future module
    /// letters and product ID", so a later K3 could report an identifier where
    /// only a KX reports one today. A K3 read as a KX would be sent memory
    /// commands from the wrong table, so a fitted recorder — a `D` at index 4,
    /// which no KX can carry — settles the family regardless of 10–11.
    func testARecorderEquippedK3IsNeverMistakenForAKX() throws {
        let asIfProductIDed = try XCTUnwrap(ElecraftProtocol.parseOM("OM APXSDFfLVR02;"))
        XCTAssertEqual(asIfProductIDed.model, .k3)
        XCTAssertEqual(asIfProductIDed.voice, .available(count: 8))
    }

    /// ...and the guard must not cost a real KX its identity: index 4 is a
    /// reserved dash on both KX models, so neither is affected.
    func testTheGuardStillIdentifiesBothKXModels() throws {
        XCTAssertEqual(try XCTUnwrap(ElecraftProtocol.parseOM("OM A-F-------01;")).model, .kx2)
        XCTAssertEqual(try XCTUnwrap(ElecraftProtocol.parseOM("OM A-F-------02;")).model, .kx3)
        XCTAssertEqual(try XCTUnwrap(ElecraftProtocol.parseOM("OM APF---TBXI02;")).model, .kx3)
    }

    // MARK: IC — playback and bank

    /// `ICabcde;` — five 8-bit characters. B7 of every byte is always 1, so no
    /// control character is sent; B2 of byte a is "MSG is playing" and B3 is
    /// the message bank. Programmer's Reference G5, Table 4.
    func icResponse(playing: Bool, bank: Int) -> String {
        var a: UInt8 = 0x80
        if playing { a |= 0x04 }
        if bank == 2 { a |= 0x08 }
        let rest = String(repeating: "\u{80}", count: 4)
        return "IC" + String(UnicodeScalar(a)) + rest + ";"
    }

    func testParseICReadsPlaybackState() throws {
        let playing = try XCTUnwrap(ElecraftProtocol.parseIC(icResponse(playing: true, bank: 1)))
        XCTAssertTrue(playing.playing)
        let idle = try XCTUnwrap(ElecraftProtocol.parseIC(icResponse(playing: false, bank: 1)))
        XCTAssertFalse(idle.playing)
    }

    func testParseICReadsBank() throws {
        let one = try XCTUnwrap(ElecraftProtocol.parseIC(icResponse(playing: false, bank: 1)))
        XCTAssertEqual(one.bank, 1)
        let two = try XCTUnwrap(ElecraftProtocol.parseIC(icResponse(playing: false, bank: 2)))
        XCTAssertEqual(two.bank, 2)
    }

    /// The always-set B7 must not leak into either answer, and the two bits
    /// must not be read as one.
    func testParseICSeparatesTheTwoBits() throws {
        let both = try XCTUnwrap(ElecraftProtocol.parseIC(icResponse(playing: true, bank: 2)))
        XCTAssertTrue(both.playing)
        XCTAssertEqual(both.bank, 2)
    }

    func testParseICRejectsShortAndForeignResponses() {
        XCTAssertNil(ElecraftProtocol.parseIC("IC;"))
        XCTAssertNil(ElecraftProtocol.parseIC("IC\u{80}\u{80};"))
        XCTAssertNil(ElecraftProtocol.parseIC("KS020;"))
    }

    /// The raw bytes of an `IC` response, for `injectBytes`.
    func icBytes(playing: Bool, bank: Int) -> [UInt8] {
        var a: UInt8 = 0x80
        if playing { a |= 0x04 }
        if bank == 2 { a |= 0x08 }
        return Array("IC".utf8) + [a, 0x80, 0x80, 0x80, 0x80] + Array(";".utf8)
    }

    // MARK: Voice memory commands

    /// Table 7 — M1-M4 TAP. In a voice mode these play the recorder's
    /// messages; in CW the same switches play CW text memories.
    func testK3MemoryTapCommands() {
        XCTAssertEqual(ElecraftK3Driver.cmdPlayK3Memory[1], "SWT21;")
        XCTAssertEqual(ElecraftK3Driver.cmdPlayK3Memory[2], "SWT31;")
        XCTAssertEqual(ElecraftK3Driver.cmdPlayK3Memory[3], "SWT35;")
        XCTAssertEqual(ElecraftK3Driver.cmdPlayK3Memory[4], "SWT39;")
    }

    /// "Terminates transmit in all modes, including message play and repeating
    /// messages" — Programmer's Reference G5, RX entry.
    func testStopVoiceMessageCommand() {
        XCTAssertEqual(ElecraftK3Driver.cmdStopVoiceMessage, "RX;")
    }

    func testBankSelectCommand() {
        XCTAssertEqual(ElecraftK3Driver.cmdSelectBank, "SWH37;")
    }

    // MARK: Playing, end to end over the transport

    /// Bring a driver up as the given model, clear the start-up writes, and
    /// stop it when the test ends so its poll timer does not outlive the case.
    func startedRadio(om: String, bank: Int = 1) -> (ElecraftK3Driver, MockSerialTransport) {
        let driver = ElecraftK3Driver()
        let transport = MockSerialTransport()
        driver.start(transport: transport)
        addTeardownBlock { driver.stop() }
        transport.inject(om)
        transport.injectBytes(icBytes(playing: false, bank: bank))
        transport.clearWritten()
        return (driver, transport)
    }

    /// A K3 with the KDVR3 fitted, with `bank` already confirmed.
    func startedK3(bank: Int = 1) -> (ElecraftK3Driver, MockSerialTransport) {
        startedRadio(om: "OM APXSDFfLVR--;", bank: bank)
    }

    func testPlayingABankOneMemoryTapsImmediately() {
        let (driver, transport) = startedK3()
        driver.playVoiceMessage(memory: 3)
        XCTAssertEqual(transport.writtenExcludingPolls, "SWT35;")
    }

    func testStopSendsRX() {
        let (driver, transport) = startedK3()
        driver.stopVoiceMessage()
        XCTAssertEqual(transport.writtenExcludingPolls, "RX;")
    }

    // MARK: Transmit control for recordings made on the Mac (Pgmrs Ref G5: TX, RX)

    /// `TX;` — "Same as activating PTT or using the XMIT switch"; `RX;` —
    /// "Terminates transmit in all modes". The sound-card player calls these
    /// around a clip, lead before and tail after.
    func testSetTransmitOnWritesTXAndOffWritesRX() {
        let (driver, transport) = startedK3()
        driver.setTransmit(true)
        XCTAssertEqual(transport.writtenExcludingPolls, "TX;")
        driver.setTransmit(false)
        XCTAssertEqual(transport.writtenExcludingPolls, "TX;RX;")
    }

    /// The Elecraft family keys over CAT for a sound-card recording, and never
    /// takes the samples over its own link (Article 11: exactly one path).
    func testDriverKeysOverCATAndDoesNotStream() {
        let driver: any RadioDriver = ElecraftK3Driver()
        XCTAssertNotNil(driver as? any TransmitControlCapable)
        XCTAssertNil(driver as? any AudioStreamTransmitCapable)
    }

    /// Nothing about the recorder's own path is disturbed by keying: a play
    /// after `TX;`/`RX;` still taps the memory directly.
    func testKeyingLeavesTheVoiceMemoryPathAlone() {
        let (driver, transport) = startedK3()
        driver.setTransmit(true)
        driver.setTransmit(false)
        transport.clearWritten()
        driver.playVoiceMessage(memory: 2)
        XCTAssertEqual(transport.writtenExcludingPolls, "SWT31;")
    }

    /// A memory this radio does not have is ignored, never clamped onto a
    /// neighbouring recording.
    func testOutOfRangeMemoriesTransmitNothing() {
        let (driver, transport) = startedK3()
        driver.playVoiceMessage(memory: 0)
        driver.playVoiceMessage(memory: 9)
        driver.playVoiceMessage(memory: -1)
        XCTAssertEqual(transport.writtenExcludingPolls, "")
    }

    /// A portable answering on this descriptor is not claimed. Its memories
    /// are reached by a different switch sequence, so offering them here could
    /// only tap the wrong switches — the mirror of
    /// `KXProtocolTests.testAK3AnsweringHereIsNotClaimed`.
    func testAKXAnsweringHereIsNotClaimedAndTapsNothing() {
        nonisolated(unsafe) var reported: [VoiceKeyerStatus] = []
        let driver = ElecraftK3Driver()
        let transport = MockSerialTransport()
        driver.onVoiceKeyerStatusChange = { reported.append($0) }
        driver.start(transport: transport)
        addTeardownBlock { driver.stop() }

        transport.inject("OM A-F-------01;")
        transport.clearWritten()
        driver.playVoiceMessage(memory: 1)

        XCTAssertEqual(reported, [], "no memory count may be claimed for a radio this driver cannot play")
        XCTAssertEqual(transport.writtenExcludingPolls, "")
    }

    /// A K3 with no recorder fitted must not emit a tap at all.
    func testNoRecorderMeansNoTap() {
        let (driver, transport) = startedRadio(om: "OM -P-S--------;")
        driver.playVoiceMessage(memory: 1)
        XCTAssertEqual(transport.writtenExcludingPolls, "")
    }

    // MARK: Bank sequencing

    /// Asking for a bank-2 memory requests the bank change and sends no tap.
    func testBankTwoMemoryRequestsTheBankAndDoesNotTapYet() {
        let (driver, transport) = startedK3(bank: 1)
        driver.playVoiceMessage(memory: 6)
        XCTAssertEqual(transport.writtenExcludingPolls, "SWH37;IC;")
        XCTAssertFalse(transport.allWritten.contains("SWT31;"), "tapped before the bank confirmed")
    }

    /// The tap follows only once an IC confirms the radio really is in bank 2 —
    /// and it is bank 2's M2, i.e. memory 6.
    func testTapFollowsTheBankConfirmation() {
        let (driver, transport) = startedK3(bank: 1)
        driver.playVoiceMessage(memory: 6)
        transport.clearWritten()

        transport.injectBytes(icBytes(playing: false, bank: 2))
        XCTAssertEqual(transport.writtenExcludingPolls, "SWT31;")
    }

    /// **The safety property.** If the bank never confirms, nothing is
    /// transmitted at all — and the driver says so rather than failing silent.
    func testAnUnconfirmedBankTransmitsNothingAndReports() {
        let (driver, transport) = startedK3(bank: 1)
        let dropped = expectation(description: "play dropped")
        driver.onVoiceMessageDropped = { memory, reason in
            XCTAssertEqual(memory, 6)
            XCTAssertEqual(reason, .unconfirmed, "a bank that never confirmed is a real failure")
            dropped.fulfill()
        }

        driver.playVoiceMessage(memory: 6)
        transport.clearWritten()

        // Two IC responses that still say bank 1 — the switch did not take.
        transport.injectBytes(icBytes(playing: false, bank: 1))
        transport.injectBytes(icBytes(playing: false, bank: 1))

        wait(for: [dropped], timeout: 1)
        XCTAssertEqual(transport.writtenExcludingPolls, "", "no tap may be sent on an unconfirmed bank")
    }

    /// Never toggle twice: a second SWH37; would land back in bank 1. The
    /// two-response window absorbs a poll that was already in flight, it does
    /// not license a retry.
    func testTheBankIsNeverToggledTwiceForOneRequest() {
        let (driver, transport) = startedK3(bank: 1)
        driver.playVoiceMessage(memory: 5)
        transport.clearWritten()

        transport.injectBytes(icBytes(playing: false, bank: 1))
        transport.injectBytes(icBytes(playing: false, bank: 1))

        XCTAssertFalse(transport.allWritten.contains("SWH37;"))
    }

    /// A stale poll arriving first must not spend the whole window: the real
    /// confirmation still lands the tap.
    func testAStalePollBeforeTheConfirmationStillPlays() {
        let (driver, transport) = startedK3(bank: 1)
        driver.playVoiceMessage(memory: 8)
        transport.clearWritten()

        transport.injectBytes(icBytes(playing: false, bank: 1))   // stale, in flight
        XCTAssertEqual(transport.writtenExcludingPolls, "", "tapped on the stale response")
        transport.injectBytes(icBytes(playing: false, bank: 2))   // the confirmation
        XCTAssertEqual(transport.writtenExcludingPolls, "SWT39;", "bank 2 M4 is memory 8")
    }

    // MARK: A second press inside the confirmation window

    /// A press landing while a bank change this driver requested is still
    /// unconfirmed must not tap: writes are FIFO, so the tap would arrive after
    /// the toggle and play the other bank's recording.
    func testAPressDuringAnUnconfirmedToggleIsRefusedRatherThanMisdirected() {
        let (driver, transport) = startedK3(bank: 1)
        nonisolated(unsafe) var dropped: [Int] = []
        nonisolated(unsafe) var reasons: [VoiceMessageDropReason] = []
        driver.onVoiceMessageDropped = { dropped.append($0); reasons.append($1) }

        driver.playVoiceMessage(memory: 6)      // arms the toggle
        transport.clearWritten()
        driver.playVoiceMessage(memory: 2)      // bank 1 — would tap under the old fast path

        XCTAssertEqual(transport.writtenExcludingPolls, "",
                       "SWT31; here lands in bank 2 and plays memory 6, not memory 2")
        XCTAssertEqual(dropped, [2])
        XCTAssertEqual(reasons, [.busy], "a press while busy is not a fault")
    }

    /// A second bank-2 press must not toggle again — a double toggle lands back
    /// in bank 1 — and must not silently discard the first request.
    func testASecondPressInTheWindowNeitherTogglesAgainNorVanishes() {
        let (driver, transport) = startedK3(bank: 1)
        nonisolated(unsafe) var dropped: [Int] = []
        nonisolated(unsafe) var reasons: [VoiceMessageDropReason] = []
        driver.onVoiceMessageDropped = { dropped.append($0); reasons.append($1) }

        driver.playVoiceMessage(memory: 6)
        transport.clearWritten()
        driver.playVoiceMessage(memory: 7)

        XCTAssertFalse(transport.writtenExcludingPolls.contains("SWH37;"), "toggled twice")
        XCTAssertEqual(dropped, [7], "the refused press must say so")
        XCTAssertEqual(reasons, [.busy])
    }

    /// The refusal is not sticky: once the pending play resolves, the next press
    /// is served normally.
    func testAPlayIsServedAgainOnceThePendingOneResolves() {
        let (driver, transport) = startedK3(bank: 1)
        driver.playVoiceMessage(memory: 6)
        transport.injectBytes(icBytes(playing: false, bank: 2))   // resolves, taps SWT31;
        transport.clearWritten()

        driver.playVoiceMessage(memory: 7)
        XCTAssertEqual(transport.writtenExcludingPolls, "SWT35;", "bank 2 M3 is memory 7")
    }

    /// Once bank 2 is confirmed, a second bank-2 memory taps straight away.
    func testASecondBankTwoMemoryNeedsNoFurtherSwitch() {
        let (driver, transport) = startedK3(bank: 2)
        driver.playVoiceMessage(memory: 7)
        XCTAssertEqual(transport.writtenExcludingPolls, "SWT35;")
    }

    // MARK: A bank that has never been observed

    /// A K3 whose bank has never been observed — `OM` has answered, no `IC` yet.
    func startedK3BeforeAnyIC() -> (ElecraftK3Driver, MockSerialTransport) {
        let driver = ElecraftK3Driver()
        let transport = MockSerialTransport()
        driver.start(transport: transport)
        addTeardownBlock { driver.stop() }
        transport.inject("OM APXSDFfLVR--;")
        transport.clearWritten()
        return (driver, transport)
    }

    /// An unobserved bank is asked about, never toggled: toggling would flip the
    /// operator's bank on the strength of a guess.
    func testAnUnobservedBankIsAskedAboutRatherThanToggled() {
        let (driver, transport) = startedK3BeforeAnyIC()
        driver.playVoiceMessage(memory: 2)
        XCTAssertEqual(transport.writtenExcludingPolls, "IC;")
        XCTAssertFalse(transport.allWritten.contains("SWH37;"), "toggled a bank it had never seen")
    }

    /// ...and when the answer turns out to be the bank we wanted, it just taps.
    func testAnUnobservedBankThatIsAlreadyRightJustTaps() {
        let (driver, transport) = startedK3BeforeAnyIC()
        driver.playVoiceMessage(memory: 2)
        transport.clearWritten()

        transport.injectBytes(icBytes(playing: false, bank: 1))
        XCTAssertEqual(transport.writtenExcludingPolls, "SWT31;")
    }

    /// ...and when it turns out wrong, *then* it toggles, and taps on the
    /// confirmation after that.
    func testAnUnobservedBankThatIsWrongTogglesThenTaps() {
        let (driver, transport) = startedK3BeforeAnyIC()
        driver.playVoiceMessage(memory: 6)
        transport.clearWritten()

        transport.injectBytes(icBytes(playing: false, bank: 1))
        XCTAssertEqual(transport.writtenExcludingPolls, "SWH37;IC;")

        transport.clearWritten()
        transport.injectBytes(icBytes(playing: false, bank: 2))
        XCTAssertEqual(transport.writtenExcludingPolls, "SWT31;", "bank 2 M2 is memory 6")
    }

    /// Aborting clears a pending play: a later IC must not resurrect it.
    func testStopClearsAPendingPlay() {
        let (driver, transport) = startedK3(bank: 1)
        driver.playVoiceMessage(memory: 6)
        driver.stopVoiceMessage()
        transport.clearWritten()

        transport.injectBytes(icBytes(playing: false, bank: 2))
        XCTAssertEqual(transport.writtenExcludingPolls, "")
    }

    /// Aborting inside the confirmation window invalidates the observed bank.
    /// The toggle may well have taken effect — `RX;` stops the audio, it does
    /// not undo a bank change — so the last `IC` reading is no longer evidence
    /// and the next press must ask rather than tap on it.
    func testAbortingAnUnconfirmedToggleForgetsTheObservedBank() {
        let (driver, transport) = startedK3(bank: 1)
        driver.playVoiceMessage(memory: 6)      // toggle requested, unconfirmed
        driver.stopVoiceMessage()
        transport.clearWritten()

        driver.playVoiceMessage(memory: 2)
        XCTAssertEqual(transport.writtenExcludingPolls, "IC;",
                       "SWT31; here plays memory 6 if the toggle did take effect")
    }

    /// A dropped play leaves the same doubt an abort does: a toggle was asked
    /// for and never confirmed. The next press asks rather than assuming the
    /// toggle failed to take.
    func testAPressAfterADroppedPlayAsksForTheBank() {
        let (driver, transport) = startedK3(bank: 1)
        driver.playVoiceMessage(memory: 6)
        transport.injectBytes(icBytes(playing: false, bank: 1))
        transport.injectBytes(icBytes(playing: false, bank: 1))   // window closes, dropped
        transport.clearWritten()

        driver.playVoiceMessage(memory: 2)
        XCTAssertEqual(transport.writtenExcludingPolls, "IC;",
                       "SWT31; here assumes a toggle we never saw land")
    }

    /// ...but an abort with no toggle outstanding must not throw away a good
    /// reading, or every Esc would cost the next press an extra round trip.
    func testAbortingWithNoToggleOutstandingKeepsTheObservedBank() {
        let (driver, transport) = startedK3(bank: 1)
        driver.stopVoiceMessage()
        transport.clearWritten()

        driver.playVoiceMessage(memory: 2)
        XCTAssertEqual(transport.writtenExcludingPolls, "SWT31;")
    }

    // MARK: Discovery

    func testStartAsksForOptionsAndPollsIcons() {
        let driver = ElecraftK3Driver()
        let transport = MockSerialTransport()
        driver.start(transport: transport)
        XCTAssertTrue(transport.allWritten.contains("OM;"), "options never requested")
    }

    /// A radio powered on after the app connected would miss a one-shot query
    /// and read as having no recorder for the rest of the session. The first IF
    /// is the moment it proves it is listening, so ask again there — once.
    func testOptionsAreAskedAgainOnTheFirstIF() {
        let driver = ElecraftK3Driver()
        let transport = MockSerialTransport()
        driver.start(transport: transport)
        transport.clearWritten()

        transport.inject(ifResponse(freqHz: 14_042_000))
        XCTAssertTrue(transport.allWritten.contains("OM;"))

        transport.clearWritten()
        transport.inject(ifResponse(freqHz: 14_043_000))
        XCTAssertFalse(transport.allWritten.contains("OM;"), "asked more than once")
    }

    func testPollIncludesIcons() {
        XCTAssertTrue(ElecraftProtocol.pollCommands.contains("IC;"))
        XCTAssertTrue(ElecraftProtocol.pollCommands.contains("IF;"))
        XCTAssertTrue(ElecraftProtocol.pollCommands.contains("KS;"))
    }

    func testStatusChangeIsReportedOnce() {
        let driver = ElecraftK3Driver()
        let transport = MockSerialTransport()
        nonisolated(unsafe) var reported: [VoiceKeyerStatus] = []
        driver.onVoiceKeyerStatusChange = { reported.append($0) }
        driver.start(transport: transport)

        transport.inject("OM APXSDFfLVR--;")
        transport.inject("OM APXSDFfLVR--;")
        XCTAssertEqual(reported, [.available(count: 8)])
    }

    func testPlaybackChangeIsReportedOnlyOnChange() {
        let (driver, transport) = startedK3()
        nonisolated(unsafe) var reported: [Bool] = []
        driver.onVoicePlaybackChange = { reported.append($0) }

        transport.injectBytes(icBytes(playing: true, bank: 1))
        transport.injectBytes(icBytes(playing: true, bank: 1))
        transport.injectBytes(icBytes(playing: false, bank: 1))
        XCTAssertEqual(reported, [true, false])

        // The very first `IC` of a *session* is a boundary `startedK3()`
        // cannot reach — it already seeds one `IC` (`playing: false`) before
        // returning. A fresh driver's `lastVoicePlaying` starts nil (nothing
        // observed yet, not "was playing"), so the first-ever observation of
        // "not playing" must not itself read as a change, while a first
        // observation of "playing" still does — that really is new
        // information the app never asked for.
        let (idleDriver, idleTransport) = startedK3BeforeAnyIC()
        nonisolated(unsafe) var idleReported: [Bool] = []
        idleDriver.onVoicePlaybackChange = { idleReported.append($0) }
        idleTransport.injectBytes(icBytes(playing: false, bank: 1))
        XCTAssertEqual(idleReported, [], "nil→false is not a transition")

        let (playingDriver, playingTransport) = startedK3BeforeAnyIC()
        nonisolated(unsafe) var playingReported: [Bool] = []
        playingDriver.onVoicePlaybackChange = { playingReported.append($0) }
        playingTransport.injectBytes(icBytes(playing: true, bank: 1))
        XCTAssertEqual(playingReported, [true], "nil→true is still new information")
    }

    // MARK: RTTY with the app's modem — AFSK A through a sound card

    /// G5 `IF`, field `d`: "K3 Extended RSP format (K31): DATA sub-mode, if
    /// applicable (0=DATA A, 1=AFSK A, 2= FSK D, 3=PSK D)" — index 34.
    func testTheDataSubModeIsReadFromIF() {
        let expected: [Character: ElecraftK3Driver.DataSubMode] = [
            "0": .dataA, "1": .afskA, "2": .fskD, "3": .pskD,
        ]
        for (digit, subMode) in expected {
            let reply = ifResponse(freqHz: 14_085_000, modeDigit: "6", subMode: digit)
            XCTAssertEqual(ElecraftK3Driver.dataSubMode(inIF: reply), subMode, "d = \(digit)")
        }
        let short = String(ifResponse(freqHz: 14_085_000, modeDigit: "6", subMode: "1").prefix(31))
        XCTAssertNil(ElecraftK3Driver.dataSubMode(inIF: short), "31 characters carry no d")
        XCTAssertNil(ElecraftK3Driver.dataSubMode(inIF: ifResponse(freqHz: 14_085_000, modeDigit: "6", subMode: "7")))
        XCTAssertNil(ElecraftK3Driver.dataSubMode(inIF: "KS020;"))
    }

    /// `MD6;` is DATA; `DT1;` is AFSK A — "Use DT only when the transceiver
    /// is in DATA mode", so the mode goes first. On this road: the radio's
    /// own modem is the default, and selects FSK D (`K3TextModemTests`).
    func testRTTYSelectsDataThenAFSKA() {
        let (driver, transport) = startedK3()
        driver.selectTextModem(false)
        driver.setMode(rawMode: "RTTY")
        // Then DATA again, so AFSK A's own pair is set normal (G5 `MD`,
        // note 2; `K3TextModemTests.testRTTYEndsWithDataAgainSoItsOwnPairIsNormal`).
        XCTAssertEqual(transport.writtenExcludingPolls, "MD6;DT1;MD6;")
    }

    /// WSJT-X's `DIGI` would otherwise be left in the RTTY sub-mode.
    func testTheLinkedProgramsDataModeIsDataAAgain() {
        let (driver, transport) = startedK3()
        driver.setMode(rawMode: "DIGI")
        XCTAssertEqual(transport.writtenExcludingPolls, "MD6;DT0;MD6;")
    }

    func testCWAndSidebandsAreSentAsBefore() {
        let cases: [(String, Int, String)] = [
            ("CW", 14_040_000, "MD3;"), ("USB", 7_200_000, "MD2;"), ("LSB", 14_200_000, "MD1;"),
            ("SSB", 7_200_000, "MD1;"), ("SSB", 14_200_000, "MD2;"), ("AM", 14_200_000, "MD5;"),
            ("FM", 29_600_000, "MD4;"),
        ]
        for (mode, hz, bytes) in cases {
            XCTAssertEqual(ElecraftK3Driver.cmdSetMode(rawMode: mode, frequencyHz: hz), bytes, mode)
            XCTAssertEqual(ElecraftK3Driver.cmdSetMode(rawMode: mode, frequencyHz: hz, radioModem: true), bytes,
                           "\(mode) is the same on either RTTY road")
            XCTAssertEqual(ElecraftProtocol.cmdSetMode(rawMode: mode, frequencyHz: hz), bytes, mode)
        }
        XCTAssertNil(ElecraftK3Driver.cmdSetMode(rawMode: "???", frequencyHz: 14_000_000))
    }

    /// D10, Data Modes: "AFSK A also uses Audio-shift transmit, but is
    /// optimized for RTTY. The VFO displays the RTTY mark frequency, and LSB
    /// is “normal”."
    func testInAFSKATheFrequencyShownIsTheMark() {
        let (driver, transport) = startedK3()
        transport.inject(ifResponse(freqHz: 14_085_000, modeDigit: "6", subMode: "1"))
        XCTAssertEqual(driver.rttyDialRelation, .markIsDial(audio: .lower))
        XCTAssertEqual(driver.rttyTones, RTTYTones(mark: 2125, space: 2295))
        XCTAssertNil(driver.rttyUnreadyReason)
    }

    /// G5 `TX`: "Applies to all modes except direct data, i.e. FSK-D and
    /// PSK-D … the TX command is ignored in these modes" — the app would play
    /// a message into a radio in receive.
    func testInFSKDTheAppsTonesAreWithheldWithTheReason() {
        let (driver, transport) = startedK3()
        transport.inject(ifResponse(freqHz: 14_085_000, modeDigit: "6", subMode: "2"))
        XCTAssertNil(driver.rttyDialRelation)
        XCTAssertEqual(driver.rttyUnreadyReason, ElecraftK3Driver.rttyNeedsAFSKAReason)
        XCTAssertEqual(
            ElecraftK3Driver.rttyNeedsAFSKAReason,
            "This app's RTTY tones need the radio's AFSK A data mode. Type RTTY in the call field to select it."
        )
    }

    /// DATA A's VFO "displays the suppressed-carrier frequency" (D10), so
    /// the mark is not the dial there.
    func testInDataATheyAreWithheld() {
        let (driver, transport) = startedK3()
        transport.inject(ifResponse(freqHz: 14_085_000, modeDigit: "6", subMode: "0"))
        XCTAssertNil(driver.rttyDialRelation)
        XCTAssertEqual(driver.rttyUnreadyReason, ElecraftK3Driver.rttyNeedsAFSKAReason)
        transport.inject(ifResponse(freqHz: 14_085_000, modeDigit: "6", subMode: "3"))
        XCTAssertNil(driver.rttyDialRelation, "PSK D")
        XCTAssertEqual(driver.rttyUnreadyReason, ElecraftK3Driver.rttyNeedsAFSKAReason)
    }

    /// G5 `MD`: "9 (DATA-REV)"; note 2 pairs AFSK A with FSK D for norm/rev.
    func testInDataRevTheyAreWithheld() {
        let (driver, transport) = startedK3()
        transport.inject(ifResponse(freqHz: 14_085_000, modeDigit: "9", subMode: "1"))
        XCTAssertNil(driver.rttyDialRelation)
        XCTAssertEqual(
            driver.rttyUnreadyReason,
            "The radio is in DATA REV, which turns the tones over. Type RTTY in the call field to select the normal sense."
        )
    }

    func testOutsideDataThereIsNoRelationAndNoReason() {
        let (driver, transport) = startedK3()
        XCTAssertNil(driver.rttyDialRelation, "nothing read yet")
        XCTAssertNil(driver.rttyUnreadyReason)
        for digit: Character in ["3", "2", "1"] {
            transport.inject(ifResponse(freqHz: 14_085_000, modeDigit: digit, subMode: "1"))
            XCTAssertNil(driver.rttyDialRelation, "mode \(digit)")
            XCTAssertNil(driver.rttyUnreadyReason, "mode \(digit)")
        }
    }

    /// A `K31;` lost at start makes `d` read 0 — "Basic RSP format: always
    /// 0" — for the whole session, so it is asked again where `OM;` is.
    func testExtendedModeIsAskedAgainOnTheFirstIF() {
        let driver = ElecraftK3Driver()
        let transport = MockSerialTransport()
        driver.start(transport: transport)
        addTeardownBlock { driver.stop() }
        transport.clearWritten()

        transport.inject(ifResponse(freqHz: 14_042_000))
        XCTAssertEqual(transport.allWritten.components(separatedBy: "K31;").count - 1, 1)
        XCTAssertTrue(transport.allWritten.contains("OM;"))

        transport.clearWritten()
        transport.inject(ifResponse(freqHz: 14_043_000))
        XCTAssertFalse(transport.allWritten.contains("K31;"), "asked more than once")
    }

    /// An `IF` of 31 to 34 characters still gives a frequency and mode, but
    /// no `d`: nothing is stated, and nothing traps.
    func testAnIFTooShortToCarryTheSubModeStatesNothing() {
        let (driver, transport) = startedK3()
        let short = String(ifResponse(freqHz: 14_085_000, modeDigit: "6", subMode: "1").prefix(33)) + ";"
        transport.inject(short)
        XCTAssertNil(driver.rttyDialRelation)
        XCTAssertNotNil(driver.rttyUnreadyReason, "in DATA with the sub-mode unknown, the operator is told")
    }

    /// The operator turns VFO B under DATA MD: AFSK A, then FSK D. The
    /// frequency and mode are unchanged, so the state change is the
    /// sub-mode's, and the app must hear of it.
    func testTheRelationFollowsTheRadio() {
        let (driver, transport) = startedK3()
        nonisolated(unsafe) var changes = 0
        driver.onStateChange = { _ in changes += 1 }
        transport.inject(ifResponse(freqHz: 14_085_000, modeDigit: "6", subMode: "1"))
        XCTAssertEqual(driver.rttyDialRelation, .markIsDial(audio: .lower))
        XCTAssertEqual(changes, 1)
        transport.inject(ifResponse(freqHz: 14_085_000, modeDigit: "6", subMode: "1"))
        XCTAssertEqual(changes, 1, "nothing changed")
        transport.inject(ifResponse(freqHz: 14_085_000, modeDigit: "6", subMode: "2"))
        XCTAssertNil(driver.rttyDialRelation)
        XCTAssertEqual(changes, 2, "the sub-mode's change is reported")
        transport.inject(ifResponse(freqHz: 14_085_000, modeDigit: "9", subMode: "2"))
        XCTAssertEqual(changes, 3, "DATA to DATA-REV is reported")
    }

    /// Connecting writes nothing new (Article 11): the setup is the family's.
    func testConnectingWritesOnlyTheFamilysSetup() {
        let driver = ElecraftK3Driver()
        let transport = MockSerialTransport()
        driver.start(transport: transport)
        addTeardownBlock { driver.stop() }
        XCTAssertTrue(transport.allWritten.hasPrefix(ElecraftProtocol.setupCommands))
        XCTAssertFalse(transport.allWritten.contains("TX;"))
        XCTAssertFalse(transport.allWritten.contains("MD"))
        XCTAssertFalse(transport.allWritten.contains("DT"))
    }
}

/// The wire both Elecraft drivers share, for the radios' own data modem
/// (Article 13's `TextModemCapable` row): `TB`'s received text is read by its
/// count, because "semicolons—which are legal for text decode in some data
/// modes—can appear in the text string" (Pgmrs Ref G5, `TB`). Neither driver
/// polls `TB` yet, so no radio's bytes change here: `K3ProtocolTests` and
/// `KXProtocolTests` pass with their transcripts as they were.
final class ElecraftTextWireTests: XCTestCase {

    /// A session on a mock transport, every response it cuts collected.
    private final class Collected: @unchecked Sendable {
        private let lock = NSLock()
        private var _all: [String] = []
        var all: [String] { lock.withLock { _all } }
        func add(_ response: String) { lock.withLock { _all.append(response) } }
    }

    private func session() -> (ElecraftSession, MockSerialTransport, Collected) {
        let session = ElecraftSession(queueLabel: "org.b5n.QSOPartyLogger.test.elecraft-text")
        let transport = MockSerialTransport()
        let collected = Collected()
        session.start(transport: transport, setup: "", pollCommands: ElecraftProtocol.pollCommands) {
            collected.add($0.text)
        }
        addTeardownBlock { session.stop() }
        return (session, transport, collected)
    }

    /// A spec-exact 38-character `IF` reply, laid out as
    /// `K3ProtocolTests.ifResponse` lays it out: 14.085 MHz, DATA, receive.
    private let ifReply = String(format: "IF%011d", 14_085_000)
        + "     " + "+0000" + "0" + "0" + " 00" + "0" + "6" + "0" + "0" + "0" + "0" + "0" + "1" + " ;"

    // MARK: The session cuts a text reply by its count

    func testATextReplyHoldingASemicolonIsOneResponse() {
        let (_, transport, collected) = session()
        transport.inject("TB003A;B;" + ifReply)
        XCTAssertEqual(collected.all, ["TB003A;B;", ifReply])
    }

    func testATextReplySplitAcrossReadsWaitsForItsCount() {
        let (_, transport, collected) = session()
        transport.inject("TB005CQ;")
        XCTAssertEqual(collected.all, [], "five characters promised, three come: not yet a response")
        transport.inject("R")
        XCTAssertEqual(collected.all, [])
        transport.inject("U;" + ifReply)
        XCTAssertEqual(collected.all, ["TB005CQ;RU;", ifReply])
        // A reply split inside its count digits waits too.
        transport.inject("TB0")
        transport.inject("02;;;")
        XCTAssertEqual(collected.all.last, "TB002;;;")
    }

    /// A reply whose count promises more than came — a truncated line, the
    /// next response running into it — is cut where a reply without a count
    /// would be, and the response behind it survives; nothing grows past the
    /// 4096-character guard.
    func testATruncatedCountIsDroppedNotGrown() {
        let (_, transport, collected) = session()
        transport.inject("TB040ABC;" + ifReply)
        XCTAssertEqual(collected.all, ["TB040ABC;", ifReply])
        XCTAssertNil(ElecraftProtocol.parseTB(collected.all[0]), "a count the text does not meet is no reply")
        // A flood with no terminator is still dropped, and the link recovers.
        transport.inject(String(repeating: "X", count: ElecraftSession.maxBufferedCharacters + 10))
        transport.inject("TB000;")
        XCTAssertEqual(collected.all.last, "TB000;")
    }

    /// Review 11-1: G5 gives `rr` as "the count of received CW/data
    /// characters available (00-40)". A header promising more is noise — a
    /// line that lost bytes, or never was a text reply — and is read as
    /// having no count: cut at its first semicolon, so it cannot hold the
    /// replies behind it hostage while 99 characters fail to arrive.
    func testACountAboveFortyIsNoCount() {
        let (_, transport, collected) = session()
        transport.inject("TB099X;" + ifReply + "TQ0;")
        XCTAssertEqual(collected.all, ["TB099X;", ifReply, "TQ0;"])
        XCTAssertNil(ElecraftProtocol.parseTB("TB099X;"))

        XCTAssertNil(ElecraftProtocol.textReplyCount(Array("TB041".unicodeScalars)))
        XCTAssertEqual(ElecraftProtocol.textReplyCount(Array("TB940".unicodeScalars)), 40, "the top of the range")
        let forty = String(repeating: "R", count: 40), fortyOne = String(repeating: "R", count: 41)
        XCTAssertEqual(ElecraftProtocol.parseTB("TB040" + forty + ";")?.text, forty)
        XCTAssertNil(ElecraftProtocol.parseTB("TB041" + fortyOne + ";"))
    }

    /// Replies without a count are cut at their own semicolon, as before.
    func testOtherRepliesAreCutAsBefore() {
        let (_, transport, collected) = session()
        transport.inject("TQ1;KY0;TBX00;TB0X;")
        XCTAssertEqual(collected.all, ["TQ1;", "KY0;", "TBX00;", "TB0X;"])
    }

    // MARK: The extra poll

    /// Nothing is added to the poll until a driver asks; what it adds rides
    /// on each poll, and clearing it gives the poll back as it was.
    func testTheExtraPollRidesOnEachPollAndCanBeCleared() {
        let (session, transport, _) = session()
        XCTAssertEqual(session.pollString, ElecraftProtocol.pollCommands)
        session.setExtraPoll(ElecraftProtocol.cmdPollText)
        XCTAssertEqual(session.pollString, ElecraftProtocol.pollCommands + "TB;")
        // Review 11-2: looked for until a deadline, not once at a fixed
        // moment, so a poll a starved runner delivers late still counts.
        let deadline = Date().addingTimeInterval(5)
        while !transport.allWritten.contains(ElecraftProtocol.pollCommands + "TB;"), Date() < deadline {
            Thread.sleep(forTimeInterval: 0.02)
        }
        XCTAssertTrue(transport.allWritten.contains(ElecraftProtocol.pollCommands + "TB;"),
                      "the extra poll goes out: \(transport.allWritten)")
        session.setExtraPoll("")
        XCTAssertEqual(session.pollString, ElecraftProtocol.pollCommands)
    }

    // MARK: Parsers and builders (Pgmrs Ref G5)

    func testParseTB() throws {
        let empty = try XCTUnwrap(ElecraftProtocol.parseTB("TB000;"))
        XCTAssertEqual(empty.pending, 0)
        XCTAssertEqual(empty.text, "")
        // "CQ CQ DE W1AW" is 13 characters: C,Q,space,C,Q,space,D,E,space,W,1,A,W.
        let full = try XCTUnwrap(ElecraftProtocol.parseTB("TB913CQ CQ DE W1AW;"))
        XCTAssertEqual(full.pending, 9)
        XCTAssertEqual(full.text, "CQ CQ DE W1AW")
        XCTAssertNil(ElecraftProtocol.parseTB("TB912CQ CQ DE W1AW;"), "a count one short of the text")
        let semicolons = try XCTUnwrap(ElecraftProtocol.parseTB("TB003A;B;"))
        XCTAssertEqual(semicolons.text, "A;B")
        XCTAssertNil(ElecraftProtocol.parseTB("TB0X;"))
        XCTAssertNil(ElecraftProtocol.parseTB("TB00;"))
        XCTAssertNil(ElecraftProtocol.parseTB("TBX00;"), "the KX's transmitted-text read is not this")
        XCTAssertNil(ElecraftProtocol.parseTB("TB002AB"), "no closing semicolon")
        XCTAssertNil(ElecraftProtocol.parseTB("IF;"))
    }

    func testParseTQ() {
        XCTAssertEqual(ElecraftProtocol.parseTQ("TQ0;"), false)
        XCTAssertEqual(ElecraftProtocol.parseTQ("TQ1;"), true)
        XCTAssertNil(ElecraftProtocol.parseTQ("TQ2;"))
        XCTAssertNil(ElecraftProtocol.parseTQ("TQ;"))
        XCTAssertNil(ElecraftProtocol.parseTQ("TB000;"))
    }

    /// `DTn;` — "0 (DATA A), 1 (AFSK A), 2 (FSK D), or 3 (PSK D)".
    func testTheDataSubModeIsSetAndRead() {
        XCTAssertEqual(ElecraftProtocol.cmdSetDataSubMode(.dataA), "DT0;")
        XCTAssertEqual(ElecraftProtocol.cmdSetDataSubMode(.afskA), "DT1;")
        XCTAssertEqual(ElecraftProtocol.cmdSetDataSubMode(.fskD), "DT2;")
        XCTAssertEqual(ElecraftProtocol.cmdSetDataSubMode(.pskD), "DT3;")
        XCTAssertEqual(ElecraftProtocol.cmdPollDataSubMode, "DT;")
        XCTAssertEqual(ElecraftProtocol.parseDT("DT2;"), .fskD)
        XCTAssertEqual(ElecraftProtocol.parseDT("DT1;"), .afskA)
        XCTAssertNil(ElecraftProtocol.parseDT("DT4;"))
        XCTAssertNil(ElecraftProtocol.parseDT("DT;"))
        XCTAssertNil(ElecraftProtocol.parseDT("TB000;"))
    }

    func testTheTextCommandsAreTheReferencesBytes() {
        XCTAssertEqual(ElecraftProtocol.cmdPollText, "TB;")
        XCTAssertEqual(ElecraftProtocol.cmdPollTransmit, "TQ;")
        // "^D (EOT, ASCII 04) Quickly terminates transmission".
        XCTAssertEqual(Array(ElecraftProtocol.cmdEndOfText.utf8), [0x4B, 0x59, 0x20, 0x04, 0x3B])
        XCTAssertEqual(ElecraftProtocol.cmdSendText("CQ TEST"), "KY CQ TEST;")
        XCTAssertEqual(ElecraftProtocol.cmdPollBuffer, "KY;")
        XCTAssertEqual(ElecraftProtocol.parseKY("KY0;"), false)
        XCTAssertEqual(ElecraftProtocol.parseKY("KY1;"), true)
        XCTAssertNil(ElecraftProtocol.parseKY("KY;"), "the bare query is never an answer")
    }

    /// Text for the modem: upper case, and nothing `KY` reads as a command —
    /// `<` "Puts the K3 into TX TEST mode", `>`, `@`, the six prosign
    /// characters, a semicolon that would end the packet, a control
    /// character (EOT among them) — so a message can never switch the radio
    /// into TX TEST, end itself early, or run into the next command.
    func testModemTextNeverCarriesTestModeOrASemicolon() {
        XCTAssertEqual(ElecraftProtocol.modemText("cq ru <de> ke5cw; @k ( + = % * !"), "CQ RU DE KE5CW K      ")
        XCTAssertEqual(ElecraftProtocol.modemText("A\u{04}B\rC\nD\tE"), "ABCDE")
        for forbidden in ["<", ">", "@", ";", "(", "+", "=", "%", "*", "!", "\u{04}"] {
            XCTAssertFalse(ElecraftProtocol.modemText("X\(forbidden)Y").contains(forbidden), forbidden)
        }
        XCTAssertEqual(ElecraftProtocol.modemText("599 TX 0123456789 /?-.,'"), "599 TX 0123456789 /?-.,'")
    }

    // MARK: Packets, from their new home

    /// `KY` packets are cut in `ElecraftProtocol` now, where the K3's modem can
    /// reach them; `KXProtocolTests`' chunk tests still pass unedited through
    /// the KX driver's name for the same function, so its packets — and its
    /// bytes on the wire — are the ones they were.
    func testThePacketsAreCutWhereBothDriversReachThem() {
        for text in ["CQ TEST", "CQ TEST DE KE5CW KE5CW TEST", String(repeating: "X", count: 60),
                     "A B C D E F G H I J K L M N O P", "  599 tx  ", ""] {
            XCTAssertEqual(ElecraftProtocol.kyChunks(for: text), ElecraftKXDriver.chunks(for: text), text)
        }
        XCTAssertEqual(ElecraftProtocol.maxTextCharacters, 24, "\"[text] is 0 to 24 characters\"")
        XCTAssertEqual(
            ElecraftProtocol.kyChunks(for: "CQ TEST DE KE5CW KE5CW TEST"),
            ["CQ TEST DE KE5CW KE5CW ", "TEST"]
        )
    }
}
