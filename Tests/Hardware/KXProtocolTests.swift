import XCTest
@testable import QSOPartyLogger

/// The KX3/KX2 driver, on the wire, over a mock transport.
///
/// This radio is keyed through its **own** keyer, which is the opposite of
/// every other serial radio the app supports — and it is not a preference.
/// A KX's CAT jack (ACC) is tip = RX data, ring 1 = TX data, ring 2 = key
/// *out* for amplifiers: no key line reaches the app, so Article 11's
/// `InternalKeyerDriver` arm is the only one available. `CW KEY1 = HAND` makes
/// the KEY jack accept a computer, but that is a second wire this app cannot
/// assume. See `docs/research/kx_cw_keying.md`.
///
/// Every byte asserted here is quoted from the **Programmer's Reference G5**
/// (Article 12): `KY *[text];` with 0–24 characters and a blank rather than
/// `W`; `KYn;` where n is 0 (buffer not full) or 1 (full); `RX;` terminating
/// transmit in all modes; `SWT`/`SWH` Table 8A for the KX2 and Table 8 for the
/// KX3.
final class KXProtocolTests: XCTestCase {

    // MARK: Harness

    /// Bring a driver up as the given model and clear the start-up writes.
    /// Stopped at teardown so its poll timer cannot outlive the case.
    private func startedRadio(om: String) -> (ElecraftKXDriver, MockSerialTransport) {
        let driver = ElecraftKXDriver()
        let transport = MockSerialTransport()
        driver.start(transport: transport)
        addTeardownBlock { driver.stop() }
        transport.inject(om)
        transport.clearWritten()
        return (driver, transport)
    }

    /// A KX2 — `OM` product identifier `01`.
    private func startedKX2() -> (ElecraftKXDriver, MockSerialTransport) {
        startedRadio(om: "OM A-F-------01;")
    }

    /// A KX3 — product identifier `02`.
    private func startedKX3() -> (ElecraftKXDriver, MockSerialTransport) {
        startedRadio(om: "OM A-F-------02;")
    }

    // MARK: Article 11 — this radio has exactly one way to send CW

    func testDriverKeysThroughTheRadiosOwnKeyer() {
        // Asked through `any RadioDriver`, which is how `RadioController` holds
        // it — and the question is only meaningful there. Asking the concrete
        // type is something the compiler answers statically, which is a warning
        // rather than a test.
        let driver: any RadioDriver = ElecraftKXDriver()
        XCTAssertTrue(
            driver is any InternalKeyerDriver,
            "a KX's CAT jack carries no key line, so its driver must offer the internal-keyer path"
        )
    }

    func testRegistryOffersTheKXAndDoesNotClaimDirectKeying() throws {
        let descriptor = try XCTUnwrap(RadioRegistry.descriptor(id: "elecraft-kx"))
        XCTAssertFalse(
            descriptor.supportsDirectKeying,
            "a KX cannot be keyed from the CAT port's control lines"
        )
        XCTAssertEqual(descriptor.connection, .serial)
        XCTAssertEqual(descriptor.baudRates, ElecraftProtocol.baudRates)
    }

    /// The K3 keeps direct keying, and keeps its own id so a saved setting
    /// still resolves.
    func testTheK3KeepsItsIdAndItsDirectKeying() throws {
        let k3 = try XCTUnwrap(RadioRegistry.descriptor(id: "elecraft-k3"))
        XCTAssertTrue(k3.supportsDirectKeying)
        XCTAssertEqual(RadioRegistry.defaultRadioID, "elecraft-k3")
    }

    // MARK: OM — which model answered

    func testOMIdentifiesBothKXModelsWithTwoMemories() throws {
        nonisolated(unsafe) var reported: [VoiceKeyerStatus] = []
        let driver = ElecraftKXDriver()
        let transport = MockSerialTransport()
        driver.onVoiceKeyerStatusChange = { reported.append($0) }
        driver.start(transport: transport)
        addTeardownBlock { driver.stop() }

        transport.inject("OM A-F-------01;")
        XCTAssertEqual(reported, [.available(count: 2)], "a KX2 has two voice memories")
    }

    /// A K3 answering on this descriptor is not claimed: this driver cannot
    /// play a K3's banked memories, and saying it could is how the wrong
    /// recording reaches the air.
    func testAK3AnsweringHereIsNotClaimed() {
        let (driver, transport) = startedRadio(om: "OM APXSDFfLVR--;")
        driver.playVoiceMessage(memory: 1)
        XCTAssertEqual(transport.writtenExcludingPolls, "",
                       "a K3's memories are the K3 driver's business")
    }

    // MARK: KY — text to the radio's own keyer

    /// `KY *[text];` — "`*` is normally a BLANK and `[text]` is 0 to 24
    /// characters" (Pgmrs Ref G5). A message that fits goes in one packet, and
    /// no buffer query follows it because there is nothing waiting behind it.
    func testAShortMessageGoesOutInOnePacket() {
        let (driver, transport) = startedKX2()
        driver.sendInternalKeyerText("CQ TEST")
        XCTAssertEqual(transport.writtenExcludingPolls, "KY CQ TEST;")
    }

    /// Longer than 24 characters, so it is split — and the second chunk must
    /// **not** be written until the radio says its buffer has room.
    func testALongMessageIsSplitAndTheSecondChunkWaitsForTheBuffer() {
        let (driver, transport) = startedKX2()
        driver.sendInternalKeyerText("CQ TEST DE KE5CW KE5CW TEST")

        XCTAssertEqual(
            transport.writtenExcludingPolls, "KY CQ TEST DE KE5CW KE5CW ;KY;",
            "the split falls on the last space inside 24 characters, so the word gap survives, "
                + "and KY; asks whether there is room for the rest"
        )

        transport.clearWritten()
        transport.inject("KY1;")           // buffer full
        XCTAssertEqual(transport.writtenExcludingPolls, "",
                       "nothing may be pushed into a buffer the radio says is full")

        transport.inject("KY0;")           // room now
        XCTAssertEqual(transport.writtenExcludingPolls, "KY TEST;",
                       "and the tail follows, with no further query behind it")
    }

    /// The splitter is a pure function and gets its own assertions: never over
    /// 24 characters, never losing a character, and preferring a word gap.
    func testChunkingNeverExceedsTwentyFourCharactersAndLosesNothing() {
        for text in ["CQ TEST", "CQ TEST DE KE5CW KE5CW TEST",
                     String(repeating: "X", count: 60), "A B C D E F G H I J K L M N O P"] {
            let chunks = ElecraftKXDriver.chunks(for: text)
            XCTAssertEqual(chunks.joined(), text.uppercased(), "text lost splitting '\(text)'")
            for chunk in chunks {
                XCTAssertLessThanOrEqual(chunk.count, 24, "chunk too long in '\(text)': '\(chunk)'")
                XCTAssertFalse(chunk.isEmpty, "empty chunk from '\(text)'")
            }
        }
    }

    /// A word longer than the packet has to be cut somewhere; it is cut at 24
    /// rather than dropped.
    func testAWordLongerThanOnePacketIsHardSplit() {
        XCTAssertEqual(
            ElecraftKXDriver.chunks(for: String(repeating: "X", count: 30)),
            [String(repeating: "X", count: 24), String(repeating: "X", count: 6)]
        )
    }

    // MARK: Abort

    /// `RX;` — "Terminates transmit in all modes, including message play and
    /// repeating messages" (Pgmrs Ref G5). Everything still queued here is
    /// dropped too, so nothing follows the abort onto the air.
    func testStopWritesRXAndDropsWhatWasQueued() {
        let (driver, transport) = startedKX2()
        driver.sendInternalKeyerText("CQ TEST DE KE5CW KE5CW TEST")
        transport.clearWritten()

        driver.stopInternalKeyer()
        XCTAssertEqual(transport.writtenExcludingPolls, "RX;")

        transport.clearWritten()
        transport.inject("KY0;")
        XCTAssertEqual(transport.writtenExcludingPolls, "",
                       "an aborted message must not resume when the buffer drains")
    }

    // MARK: Speed — Article 13 requires this proved per path

    /// The blank `KY` form is chosen precisely so a following `KS` is *not*
    /// deferred: G5 says the `W` form delays "any following host commands …
    /// e.g., KS (keyer speed)". So the speed change goes out immediately, in
    /// the middle of a message, and reaches it.
    func testSpeedGoesOutImmediatelyMidMessage() {
        let (driver, transport) = startedKX2()
        driver.sendInternalKeyerText("CQ TEST DE KE5CW KE5CW TEST")
        transport.clearWritten()

        driver.setKeyerSpeed(wpm: 32)
        XCTAssertEqual(transport.writtenExcludingPolls, "KS032;")
    }

    /// The other half of the same rule: `KYW` must never appear on the wire,
    /// because it is the deferred-side-effect form Article 11 forbids.
    func testDriverNeverSendsTheDeferringKYWForm() {
        let (driver, transport) = startedKX2()
        driver.sendInternalKeyerText("CQ TEST DE KE5CW KE5CW TEST")
        driver.setKeyerSpeed(wpm: 32)
        transport.inject("KY0;")
        driver.sendInternalKeyerText("TU")
        driver.stopInternalKeyer()
        Thread.sleep(forTimeInterval: 1.2)   // two poll cycles

        XCTAssertFalse(transport.allWritten.contains("KYW"), "wrote: \(transport.allWritten)")
    }

    // MARK: Voice memories — Tables 8 and 8A

    /// "tap MSG, then tap the digit". Codes 19 and 27 are digits 1 and 2 on
    /// both models, which is what lets one driver serve them.
    func testVoiceMemoriesTapMSGThenTheDigit() {
        let (kx2, kx2Transport) = startedKX2()
        kx2.playVoiceMessage(memory: 1)
        XCTAssertEqual(kx2Transport.writtenExcludingPolls, "SWT11;SWT19;")

        let (kx3, kx3Transport) = startedKX3()
        kx3.playVoiceMessage(memory: 2)
        XCTAssertEqual(kx3Transport.writtenExcludingPolls, "SWT11;SWT27;")
    }

    /// A KX has two memories. A third is ignored, never clamped onto a
    /// neighbour — wrong audio on the air is worse than silence.
    func testAThirdMemoryTransmitsNothing() {
        let (driver, transport) = startedKX2()
        for memory in [0, 3, 9, -1] {
            driver.playVoiceMessage(memory: memory)
        }
        XCTAssertEqual(transport.writtenExcludingPolls, "")
    }

    /// A KX has no message banks, so the bank-select command must never be
    /// emitted at one.
    func testTheBankCommandIsNeverSentToAKX() {
        let (driver, transport) = startedKX2()
        driver.playVoiceMessage(memory: 1)
        driver.playVoiceMessage(memory: 2)
        driver.stopVoiceMessage()
        XCTAssertFalse(transport.allWritten.contains("SWH37;"))
    }

    func testStopVoiceMessageSendsRX() {
        let (driver, transport) = startedKX2()
        driver.stopVoiceMessage()
        XCTAssertEqual(transport.writtenExcludingPolls, "RX;")
    }

    // MARK: Transmit control for recordings played through a sound card

    func testSetTransmitWritesTXAndRX() {
        let (driver, transport) = startedKX2()
        driver.setTransmit(true)
        driver.setTransmit(false)
        XCTAssertEqual(transport.writtenExcludingPolls, "TX;RX;")
    }

    func testDriverKeysOverCATAndDoesNotStream() {
        let driver: any RadioDriver = ElecraftKXDriver()
        XCTAssertNotNil(driver as? any TransmitControlCapable)
        XCTAssertNil(driver as? any AudioStreamTransmitCapable)
    }

    // MARK: State, speed sync, and malformed input

    /// Spec-exact `IF[f]*****+yyyyrx*00tmvspbd1*;`, built field by field rather
    /// than written out, because the two fields that matter sit at offsets 28
    /// and 29 and a hand-counted literal gets them wrong.
    private func ifResponse(freqHz: Int, modeDigit: Character = "3") -> String {
        String(format: "IF%011d", freqHz) + "     " + "+0000" + "0" + "0" + " 00"
            + "0" + String(modeDigit) + "00000" + "1" + " ;"
    }

    func testFrequencyModeAndSpeedAreReported() {
        let (driver, transport) = startedKX2()
        nonisolated(unsafe) var states: [RadioState] = []
        nonisolated(unsafe) var speeds: [Int] = []
        driver.onStateChange = { states.append($0) }
        driver.onKeyerSpeedChange = { speeds.append($0) }

        XCTAssertEqual(ifResponse(freqHz: 14_042_000).count, 38, "spec-exact IF is 38 chars")
        transport.inject(ifResponse(freqHz: 14_042_000))
        transport.inject("KS028;")

        XCTAssertEqual(states.first?.frequencyHz, 14_042_000)
        XCTAssertEqual(states.first?.rawMode, "CW")
        XCTAssertEqual(speeds, [28])
    }

    /// G5's `MD` entry: "FM mode does not apply to the KX2." So a KX2 is never
    /// sent `MD4`, while a KX3 still is.
    func testAKX2IsNeverSentFM() {
        let (kx2, kx2Transport) = startedKX2()
        kx2.setMode(rawMode: "FM")
        XCTAssertEqual(kx2Transport.writtenExcludingPolls, "")

        let (kx3, kx3Transport) = startedKX3()
        kx3.setMode(rawMode: "FM")
        XCTAssertEqual(kx3Transport.writtenExcludingPolls, "MD4;")
    }

    /// Radios do send partial lines; a driver that traps on one takes the app
    /// down mid-contest (Article 13).
    func testMalformedResponsesAreSurvived() {
        let (driver, transport) = startedKX2()
        for junk in ["OM APX;", "IF123", "?;", "KY;", "KS;", ";", "IC\u{80};", ""] {
            transport.inject(junk)
        }
        driver.playVoiceMessage(memory: 1)
        XCTAssertEqual(transport.writtenExcludingPolls, "SWT11;SWT19;",
                       "the driver still works after being fed rubbish")
    }

    func testPollAsksForTheBufferStateSoAStalledMessageRecovers() {
        XCTAssertTrue(ElecraftKXDriver.pollCommands.contains("KY;"))
        XCTAssertTrue(ElecraftKXDriver.pollCommands.contains("IF;"))
        XCTAssertTrue(ElecraftKXDriver.pollCommands.contains("KS;"))
    }
}

// MARK: - The radio's own RTTY modem (Task 13)

/// A KX's own modem, read and fed over the one CAT cable: `MD6;DT2;` selects
/// FSK D, `KY` packets carry the text, `TB` reads the decode, `TQ` says
/// whether it is keyed. Every byte is the Programmer's Reference Rev. G5's;
/// what G5 and the owner's manuals leave open is named in
/// `docs/research/kx_rtty.md`, and the driver takes the conservative side.
final class KXTextModemTests: XCTestCase {

    /// Work the driver asks to have run later, held until a test runs it.
    private final class Later: @unchecked Sendable {
        private let lock = NSLock()
        private var _jobs: [(delay: TimeInterval, work: @Sendable () -> Void)] = []
        var delays: [TimeInterval] { lock.withLock { _jobs.map(\.delay) } }
        var count: Int { lock.withLock { _jobs.count } }
        func add(_ delay: TimeInterval, _ work: @escaping @Sendable () -> Void) {
            lock.withLock { _jobs.append((delay, work)) }
        }
        /// Runs the jobs asked for with this delay, in order.
        func run(delay: TimeInterval) {
            let due = lock.withLock { _jobs.filter { abs($0.delay - delay) < 0.000_1 } }
            due.forEach { $0.work() }
        }
        /// Runs the jobs asked for at these places in the order they were asked for.
        func run(_ range: Range<Int>) {
            let due = lock.withLock { Array(_jobs[range]) }
            due.forEach { $0.work() }
        }
        /// The jobs of `delay` among those asked for at these places, in order.
        func run(delay: TimeInterval, in range: Range<Int>) {
            let due = lock.withLock { _jobs[range].filter { abs($0.delay - delay) < 0.000_1 } }
            due.forEach { $0.work() }
        }
        func runAll() {
            let all = lock.withLock { _jobs }
            all.forEach { $0.work() }
        }
    }

    /// Every send event and every piece of received text.
    private final class Heard: @unchecked Sendable {
        private let lock = NSLock()
        private var _events: [(play: Int, event: TransmitAudioEvent)] = []
        private var _text: [String] = []
        private var _states = 0
        var events: [(play: Int, event: TransmitAudioEvent)] { lock.withLock { _events } }
        var text: [String] { lock.withLock { _text } }
        var states: Int { lock.withLock { _states } }
        func add(_ play: Int, _ event: TransmitAudioEvent) { lock.withLock { _events.append((play, event)) } }
        func add(_ text: String) { lock.withLock { _text.append(text) } }
        func addState() { lock.withLock { _states += 1 } }
    }

    private func startedKX2() -> (ElecraftKXDriver, MockSerialTransport, Later, Heard) {
        let later = Later()
        let heard = Heard()
        // No poll timer: each poll is written by the test (`pollNow`), so
        // which replies answer which queries is the test's to say.
        let driver = ElecraftKXDriver(after: { later.add($0, $1) }, polls: false)
        let transport = MockSerialTransport()
        driver.onTextSendEvent = { heard.add($0, $1) }
        driver.onTextReceived = { heard.add($0) }
        driver.onStateChange = { _ in heard.addState() }
        driver.start(transport: transport)
        addTeardownBlock { driver.stop() }
        transport.inject("OM A-F-------01;")
        transport.clearWritten()
        return (driver, transport, later, heard)
    }

    /// A spec-exact 38-character `IF` reply: 14.080 MHz, `mode`, receive.
    private func ifReply(mode: Character, transmitting: Bool = false) -> String {
        String(format: "IF%011d", 14_080_000) + "     " + "+0000" + "0" + "0" + " 00"
            + (transmitting ? "1" : "0") + String(mode) + "00000" + "1" + " ;"
    }

    /// DATA, then the sub-mode the radio answers `DT;` with; the `OM;` the
    /// first `IF` asks again is cleared away.
    private func put(_ transport: MockSerialTransport, inData subMode: Character = "2") {
        transport.inject(ifReply(mode: "6"))
        transport.inject("DT\(subMode);")
        transport.clearWritten()
    }

    private func inCW(_ transport: MockSerialTransport) {
        transport.inject(ifReply(mode: "3"))
        transport.clearWritten()
    }

    /// The radio's answers to `IF;DT;KY;` — what a message's first packet,
    /// and each one after it, waits for — in the order it gives them: still
    /// in DATA, still FSK D, room in the buffer.
    private func release(_ transport: MockSerialTransport) {
        transport.inject(ifReply(mode: "6"))
        transport.inject("DT2;")
        transport.inject("KY0;")
    }

    /// The packets written, in order — `KY` followed by a space, which the
    /// poll's bare `KY;` never is.
    private func packets(_ written: String) -> [String] {
        written.components(separatedBy: ";").filter { $0.hasPrefix("KY ") }.map { String($0.dropFirst(3)) }
    }

    private let sixtyCharacters = "CQ TEST CQ TEST DE KE5CW KE5CW KE5CW TEST CQ TEST KE5CW KE5"

    // MARK: Selecting the mode

    func testRTTYSelectsDataThenFSKD() {
        let (driver, transport, _, _) = startedKX2()
        driver.setMode(rawMode: "RTTY")
        XCTAssertEqual(transport.writtenExcludingPolls, "MD6;DT2;")
    }

    /// WSJT-X's `DIGI` asks for the data mode it is already set up for; the
    /// sub-mode it uses is the operator's, never this driver's to change.
    func testTheLinkedProgramsDataModeIsUnchanged() {
        let (driver, transport, _, _) = startedKX2()
        driver.setMode(rawMode: "DIGI")
        XCTAssertEqual(transport.writtenExcludingPolls, "MD6;")
    }

    /// The choice of road writes nothing; it decides the sub-mode the next
    /// `RTTY` selects — AFSK A for this app's tones (G5 `DT`: "1 (AFSK A)"),
    /// FSK D for the radio's own modem, which is the road until told
    /// otherwise.
    func testTheRoadChosenDecidesTheSubModeRTTYSelects() {
        let (driver, transport, _, _) = startedKX2()
        put(transport)
        driver.selectTextModem(false)
        XCTAssertEqual(transport.writtenExcludingPolls, "", "choosing commands nothing")
        driver.setMode(rawMode: "RTTY")
        XCTAssertEqual(transport.writtenExcludingPolls, "MD6;DT1;")
        transport.clearWritten()
        driver.selectTextModem(true)
        XCTAssertEqual(transport.writtenExcludingPolls, "")
        driver.setMode(rawMode: "RTTY")
        XCTAssertEqual(transport.writtenExcludingPolls, "MD6;DT2;")
    }

    /// The road is the operator's and outlives a connection.
    func testTheRoadChosenOutlivesAReconnect() {
        let (driver, transport, _, _) = startedKX2()
        driver.selectTextModem(false)
        driver.stop()
        driver.start(transport: transport)
        transport.clearWritten()
        driver.setMode(rawMode: "RTTY")
        XCTAssertEqual(transport.writtenExcludingPolls, "MD6;DT1;")
    }

    // MARK: This app's tones, in AFSK A (RTTYTonesCapable)

    /// KX2 B2 and KX3 C5: "For audio-based RTTY, you can also use AFSK A
    /// mode … The VFO is tuned to the mark frequency. Lower sideband is the
    /// default." The mark tone is the one the manual gives for the radio's
    /// RTTY filter — "In FSK-D mode (RTTY), the mark tone is 915 Hz (fixed)"
    /// (KX2 B2, MENU:PITCH), AFSK A having "Like FSK D … a dual-passband
    /// RTTY filter" — with the manual's 170 Hz shift above it in the audio.
    func testInAFSKATheFrequencyShownIsTheMarkAndTheTonesAreTheRadiosOwn() {
        let (driver, transport, _, _) = startedKX2()
        put(transport, inData: "1")
        XCTAssertEqual(driver.rttyDialRelation, .markIsDial(audio: .lower))
        XCTAssertEqual(driver.rttyTones, RTTYTones(mark: 915, space: 1085))
        XCTAssertNil(driver.rttyUnreadyReason)
        XCTAssertNil(driver.textModemDialRelation, "AFSK A is not the radio's modem's mode")
    }

    /// G5 `TX`: "Applies to all modes except direct data, i.e. FSK-D and
    /// PSK-D" — tones would be played into a radio in receive; in DATA A
    /// "Upper sideband is the default" and the dial is not the mark.
    func testOutsideAFSKATheAppsTonesAreWithheldWithTheReason() {
        let (driver, transport, _, _) = startedKX2()
        for subMode: Character in ["2", "0", "3"] {
            put(transport, inData: subMode)
            XCTAssertNil(driver.rttyDialRelation, "DT\(subMode)")
            XCTAssertEqual(driver.rttyUnreadyReason, ElecraftKXDriver.rttyNeedsAFSKAReason, "DT\(subMode)")
        }
        XCTAssertEqual(
            ElecraftKXDriver.rttyNeedsAFSKAReason,
            "This app's RTTY tones need the radio's AFSK A data mode. Type RTTY in the call field to select it."
        )
    }

    /// In DATA before `DT` has answered, the sub-mode is not known: nothing
    /// is stated.
    func testInDataBeforeTheSubModeIsSaidNothingIsStated() {
        let (driver, transport, _, _) = startedKX2()
        transport.inject(ifReply(mode: "6"))
        XCTAssertNil(driver.rttyDialRelation)
        XCTAssertEqual(driver.rttyUnreadyReason, ElecraftKXDriver.rttyNeedsAFSKAReason)
    }

    /// KX2 B2, MENU:ALT MD: "AFSK A and FSK D use LSB. ALT selects the other
    /// sideband (data reverse)". G5 `MD`: "9 (DATA-REV)".
    func testInDataRevTheAppsTonesAreWithheld() {
        let (driver, transport, _, _) = startedKX2()
        transport.inject(ifReply(mode: "9"))
        transport.inject("DT1;")
        XCTAssertNil(driver.rttyDialRelation)
        XCTAssertEqual(driver.rttyUnreadyReason, ElecraftKXDriver.rttyDataReverseReason)
        XCTAssertTrue(ElecraftKXDriver.rttyDataReverseReason.contains("ALT MD"))
    }

    func testOutsideDataTheTonesStateNothingAndGiveNoReason() {
        let (driver, transport, _, _) = startedKX2()
        XCTAssertNil(driver.rttyDialRelation, "nothing read yet")
        XCTAssertNil(driver.rttyUnreadyReason)
        inCW(transport)
        XCTAssertNil(driver.rttyDialRelation)
        XCTAssertNil(driver.rttyUnreadyReason)
    }

    /// The radio's own turn of OFS/B from FSK D to AFSK A is followed: the
    /// tones' relation comes, the modem's goes, and the app hears of it.
    func testTheTonesRelationFollowsTheRadio() {
        let (driver, transport, _, heard) = startedKX2()
        put(transport, inData: "2")
        XCTAssertNil(driver.rttyDialRelation)
        let before = heard.states
        transport.inject("DT1;")
        XCTAssertEqual(heard.states, before + 1)
        XCTAssertEqual(driver.rttyDialRelation, .markIsDial(audio: .lower))
        XCTAssertNil(driver.textModemDialRelation)
    }

    /// AFSK A's receive filter is the radio's narrow RTTY filter, so no wide
    /// passband is stated; and the radio is driven by the tones' level, so
    /// the level stays the operator's.
    func testNoWidePassbandAndNoLevelOfItsOwnAreStated() {
        let (driver, _, _, _) = startedKX2()
        XCTAssertNil(driver.rttyReceivePassbandHz)
        XCTAssertNil(driver.rttyToneLevel)
        XCTAssertNil(driver.rttySendRefusal)
    }

    /// The radio's own modem is never handed text in AFSK A, whichever road
    /// is chosen: its mode is FSK D alone.
    func testTheRadiosModemIsNotHandedTextInAFSKA() {
        let (driver, transport, _, heard) = startedKX2()
        driver.selectTextModem(false)
        put(transport, inData: "1")
        driver.sendText("CQ TEST", play: 7)
        XCTAssertFalse(transport.allWritten.contains("KY "), transport.allWritten)
        guard case .failed = heard.events.last?.event else { return XCTFail("\(heard.events)") }
    }

    /// Tones are keyed by `TX;` and unkeyed by `RX;` (G5 `TX`: "Same as
    /// activating PTT"), which AFSK A obeys; nothing of the modem is written.
    func testInAFSKATheRadioIsKeyedByTXAndRX() {
        let (driver, transport, _, _) = startedKX2()
        put(transport, inData: "1")
        driver.setTransmit(true)
        driver.setTransmit(false)
        XCTAssertEqual(transport.writtenExcludingPolls, "TX;RX;")
    }

    // MARK: Article 11 — nothing on connect

    /// A guard: connecting writes the family's setup and its poll, nothing of
    /// the modem — no mode, no `DT`, no `TB`, no `KY` packet, no `TX`.
    func testConnectingTouchesNothingOfTheModem() {
        let driver = ElecraftKXDriver(after: { _, _ in })
        let transport = MockSerialTransport()
        driver.start(transport: transport)
        addTeardownBlock { driver.stop() }
        XCTAssertEqual(transport.allWritten, ElecraftProtocol.setupCommands)
        XCTAssertEqual(driver.pollString, ElecraftKXDriver.pollCommands)
    }

    /// G5: "Use DT only when the transceiver is in DATA mode; otherwise, the
    /// returned value may not be valid." Whether a KX's `IF` carries the
    /// sub-mode is not settled by the banked text, so `DT;` asks.
    func testTheSubModeIsAskedForOnlyInData() {
        let (driver, transport, _, _) = startedKX2()
        inCW(transport)
        XCTAssertFalse(driver.pollString.contains("DT;"))
        transport.inject(ifReply(mode: "6"))
        XCTAssertTrue(driver.pollString.contains("DT;"), driver.pollString)
        transport.inject(ifReply(mode: "3"))
        XCTAssertFalse(driver.pollString.contains("DT;"), driver.pollString)
    }

    /// Review Focus 4: in DATA the poll asks the sub-mode *before* the
    /// buffer, so the "room" it reads always follows a fresh mode and
    /// sub-mode. Outside DATA the poll is the one the driver always had.
    func testThePollReadsTheSubModeBeforeTheBuffer() {
        let (driver, transport, _, _) = startedKX2()
        inCW(transport)
        XCTAssertEqual(driver.pollString, "IF;KS;IC;KY;")
        put(transport)
        XCTAssertEqual(driver.pollString, "IF;KS;IC;DT;KY;")
        driver.startTextReceive()
        XCTAssertEqual(driver.pollString, "IF;KS;IC;DT;KY;TB;")
    }

    func testNothingIsPolledForTextUntilAsked() {
        let (driver, transport, _, _) = startedKX2()
        put(transport)
        XCTAssertFalse(driver.pollString.contains("TB;"))
        driver.startTextReceive()
        XCTAssertTrue(driver.pollString.contains("TB;"), driver.pollString)
        XCTAssertEqual(transport.writtenExcludingPolls, "", "reading the modem writes nothing of its own")
        driver.stopTextReceive()
        XCTAssertFalse(driver.pollString.contains("TB;"), driver.pollString)
        XCTAssertFalse(transport.allWritten.contains("TT1;"))
    }

    // MARK: The relation

    func testInFSKDTheModemStatesTheMarkIsTheDial() {
        let (driver, transport, _, _) = startedKX2()
        put(transport, inData: "2")
        XCTAssertEqual(driver.textModemDialRelation, .markIsDial(audio: nil))
        XCTAssertNil(driver.textModemUnreadyReason)
    }

    func testOutsideFSKDTheModemIsWithheldWithTheReason() {
        let (driver, transport, _, _) = startedKX2()
        put(transport, inData: "1")
        XCTAssertNil(driver.textModemDialRelation)
        XCTAssertTrue(driver.textModemUnreadyReason?.contains("FSK D") ?? false,
                      driver.textModemUnreadyReason ?? "nil")
        inCW(transport)
        XCTAssertNil(driver.textModemDialRelation)
        XCTAssertTrue(driver.textModemUnreadyReason?.contains("FSK D") ?? false,
                      driver.textModemUnreadyReason ?? "nil")
    }

    /// G5 `MD`: "9 (DATA-REV)", which `IF`'s mode digit reports; the
    /// reversed pair is AFSK A/FSK D. FSK D there sends and reads turned
    /// over, so the modem is withheld with words saying what to change, and
    /// no text is handed over.
    func testDataRevIsNotTheModemsModeAndNothingIsSent() {
        let (driver, transport, _, heard) = startedKX2()
        transport.inject(ifReply(mode: "9"))
        transport.inject("DT2;")
        transport.clearWritten()
        XCTAssertNil(driver.textModemDialRelation)
        XCTAssertEqual(driver.textModemUnreadyReason, ElecraftKXDriver.textModemReversed)
        XCTAssertTrue(ElecraftKXDriver.textModemReversed.contains("ALT MD"))
        driver.sendText("CQ TEST", play: 50)
        XCTAssertFalse(transport.allWritten.contains("KY "), transport.allWritten)
        guard case .failed(let words) = heard.events.last?.event else { return XCTFail("\(heard.events)") }
        XCTAssertTrue(words.contains("DATA REV"), words)
    }

    /// DATA and DATA-REV are both `RTTY` in the state; a change between them
    /// is still reported, so the app reads the relation again.
    func testAChangeToDataRevIsReported() {
        let (_, transport, _, heard) = startedKX2()
        put(transport)
        let before = heard.states
        transport.inject(ifReply(mode: "9"))
        XCTAssertEqual(heard.states, before + 1)
    }

    /// The relation follows `DT`, which is not part of the state; a change of
    /// sub-mode is reported as a state so the app reads the relation again.
    func testAChangeOfSubModeIsReported() {
        let (_, transport, _, heard) = startedKX2()
        put(transport, inData: "1")
        let before = heard.states
        transport.inject("DT2;")
        XCTAssertEqual(heard.states, before + 1)
        transport.inject("DT2;")
        XCTAssertEqual(heard.states, before + 1, "the same sub-mode again is not news")
    }

    // MARK: Receiving

    /// The decode is asked for when the pane shows. The first reply after
    /// that holds whatever the radio decoded before (`TB` clears only when
    /// read, G5), and is dropped.
    func testReceivedTextIsDelivered() {
        let (driver, transport, _, heard) = startedKX2()
        put(transport)
        driver.startTextReceive()
        transport.inject("TB000;")
        transport.inject("TB005CQ RU;")
        transport.inject("TB000;")
        XCTAssertEqual(heard.text, ["CQ RU"])
    }

    /// Review M5: text left in the radio's buffer from before the pane showed
    /// is not shown as new — each time the pane comes back.
    func testTextLeftFromBeforeThePaneIsNotShownAsNew() {
        let (driver, transport, _, heard) = startedKX2()
        put(transport)
        driver.startTextReceive()
        transport.inject("TB005OLD X;")
        XCTAssertEqual(heard.text, [])
        transport.inject("TB003NEW;")
        XCTAssertEqual(heard.text, ["NEW"])
        driver.stopTextReceive()
        driver.startTextReceive()
        transport.inject("TB003AGO;")
        transport.inject("TB003NOW;")
        XCTAssertEqual(heard.text, ["NEW", "NOW"])
    }

    func testATruncatedTextReplyIsSurvived() {
        let (driver, transport, _, heard) = startedKX2()
        put(transport)
        driver.startTextReceive()
        transport.inject("TB000;")
        transport.inject("TB005CQ")
        XCTAssertEqual(heard.text, [])
        transport.inject(" RU;" + ifReply(mode: "6"))
        XCTAssertEqual(heard.text, ["CQ RU"])
        XCTAssertEqual(driver.textModemDialRelation, .markIsDial(audio: nil), "the IF after it still reads")
    }

    /// Whether `TB` returns this station's own text while it sends is open;
    /// nothing read while keyed is taken as received.
    func testTextReadWhileTransmittingIsNotTakenAsReceived() {
        let (driver, transport, _, heard) = startedKX2()
        put(transport)
        driver.startTextReceive()
        transport.inject("TB000;")
        transport.inject("TQ1;")
        transport.inject("TB003ABC;")
        XCTAssertEqual(heard.text, [])
        transport.inject("TQ0;")
        transport.inject("TB002DE;")
        XCTAssertEqual(heard.text, ["DE"])
    }

    /// In CW, `TB` is the CW decode — not RTTY, and not for the RTTY pane.
    func testTextOutsideFSKDIsNotTakenAsRTTY() {
        let (driver, transport, _, heard) = startedKX2()
        inCW(transport)
        driver.startTextReceive()
        transport.inject("TB000;")
        transport.inject("TB003ABC;")
        XCTAssertEqual(heard.text, [])
        put(transport, inData: "1")
        transport.inject("TB003DEF;")
        XCTAssertEqual(heard.text, [], "AFSK A is not the modem's mode either")
        put(transport)
        transport.inject("TB003GHI;")
        XCTAssertEqual(heard.text, ["GHI"])
    }

    /// Review Important 1: a message ended by Esc, by its bound, or by the
    /// radio leaving the mode, while the last `TQ` read keyed, must not leave
    /// the decode silent — `TQ;` leaves the poll with the message.
    func testTextIsDeliveredAgainAfterEsc() {
        let (driver, transport, later, heard) = startedKX2()
        put(transport)
        driver.startTextReceive()
        transport.inject("TB000;")

        driver.sendText("CQ KE5CW", play: 30)
        release(transport)
        transport.inject("TQ1;")
        driver.stopText()
        transport.inject("TB005CQ RU;")
        XCTAssertEqual(heard.text, ["CQ RU"], "after Esc")

        driver.sendText("CQ", play: 31)
        release(transport)
        transport.inject("TQ1;")
        later.runAll()
        guard case .failed = heard.events.last?.event else { return XCTFail("\(heard.events)") }
        transport.inject("TB002DE;")
        XCTAssertEqual(heard.text, ["CQ RU", "DE"], "after the bound")

        driver.sendText("TU", play: 32)
        release(transport)
        transport.inject("TQ1;")
        inCW(transport)
        put(transport)
        transport.inject("TB0025N;")
        XCTAssertEqual(heard.text, ["CQ RU", "DE", "5N"], "after leaving the mode")
    }

    // MARK: Sending

    func testAMessageGoesOutInPacketsOfTwentyFourAsTheBufferDrains() {
        let (driver, transport, _, _) = startedKX2()
        put(transport)
        XCTAssertEqual(sixtyCharacters.count, 59)
        driver.sendText(sixtyCharacters, play: 3)
        release(transport)
        XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 1)
        XCTAssertTrue(transport.writtenExcludingPolls.hasSuffix("IF;DT;KY;"), "asks the mode, then the buffer")
        transport.inject(ifReply(mode: "6"))
        transport.inject("DT2;")
        transport.inject("KY1;")
        XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 1, "a full buffer waits")
        // The poll, as the radio answers it: IF, KS, IC, DT, then KY.
        driver.pollNow()
        transport.inject(ifReply(mode: "6"))
        transport.inject("KS020;")
        transport.inject("DT2;")
        transport.inject("KY0;")
        XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 2)
        release(transport)
        let all = packets(transport.writtenExcludingPolls)
        XCTAssertEqual(all.count, 3)
        XCTAssertTrue(all.allSatisfy { $0.count <= 24 }, "\(all)")
        XCTAssertEqual(all.joined(), sixtyCharacters)
        XCTAssertFalse(transport.writtenExcludingPolls.hasSuffix("KY;"), "nothing waits behind the last packet")
    }

    /// Review Important 4: each packet — the first among them — waits for a
    /// mode read newer than the packet before it. A `KY0;` with no `IF` and
    /// `DT` read before it (theirs lost on the way) releases nothing, and a
    /// mode change read before the room stops the message.
    func testEachPacketWaitsForAModeReadNewerThanTheLast() {
        let (driver, transport, _, heard) = startedKX2()
        put(transport)
        driver.sendText(sixtyCharacters, play: 40)
        XCTAssertEqual(transport.writtenExcludingPolls, "IF;DT;KY;", "nothing is handed over on an old reading")
        transport.inject("KY0;")
        XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 0, "room alone is not a mode read")
        driver.pollNow()                                    // the IF and DT before that room were lost: the next poll
        release(transport)
        XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 1)
        transport.inject("KY0;")
        XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 1, "a stale room releases nothing")
        transport.inject("DT2;")
        transport.inject("KY0;")
        XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 1, "a sub-mode with no mode before it")
        // The operator taps MODE: the next poll's answers say CW.
        driver.pollNow()
        transport.inject(ifReply(mode: "3"))
        transport.inject("DT2;")
        transport.inject("KY0;")
        XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 1, transport.writtenExcludingPolls)
        XCTAssertTrue(transport.writtenExcludingPolls.hasSuffix("RX;"), transport.writtenExcludingPolls)
        guard case .failed(let words) = heard.events.last?.event else { return XCTFail("\(heard.events)") }
        XCTAssertTrue(words.contains("mode"), words)
    }

    func testTextIsRefusedOutsideTheModemsModeAndNoKYIsWritten() {
        let (driver, transport, _, heard) = startedKX2()
        inCW(transport)
        driver.sendText("CQ TEST", play: 4)
        put(transport, inData: "1")
        driver.sendText("CQ TEST", play: 5)
        XCTAssertFalse(transport.allWritten.contains("KY "), transport.allWritten)
        XCTAssertEqual(heard.events.map(\.play), [4, 5])
        for (_, event) in heard.events {
            guard case .failed(let words) = event else { return XCTFail("\(event)") }
            XCTAssertFalse(words.isEmpty)
        }
    }

    /// Review Focus 4: the operator turns the band switch to CW mid-message.
    /// What is still queued here would go out as CW; it is dropped instead,
    /// the radio is told to receive, and the send says why it failed.
    /// Replies are fed in the order the radio gives them. What the radio
    /// already holds is open (kx_rtty.md).
    ///
    /// Only `RX;`, never the terminate `KY ^D;` Esc writes: the radio has
    /// left FSK D, and the driver writes modem `KY` only while the radio
    /// reports FSK D. G5 calls `KY` "CW or CW-to-DATA Keying from Text" and
    /// says of `^D` only "Quickly terminates transmission; use with
    /// CW-to-DATA" — nothing of what a `KY` holding it does in CW mode, where
    /// a KX keys `KY` text as CW. `RX;` "Terminates transmit in all modes"
    /// (G5).
    func testLeavingTheModeMidMessageDropsTheRestAndWritesNoKY() {
        let (driver, transport, _, heard) = startedKX2()
        put(transport)
        driver.sendText(sixtyCharacters, play: 6)
        release(transport)
        transport.inject("TQ1;")
        let beforeLeaving = transport.writtenExcludingPolls
        // The poll: IF (now CW), KS, IC, then KY — no DT outside DATA.
        transport.inject(ifReply(mode: "3"))
        transport.inject("KS020;")
        transport.inject("KY0;")
        transport.inject("KY0;")
        XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 1, transport.writtenExcludingPolls)
        XCTAssertEqual(String(transport.writtenExcludingPolls.dropFirst(beforeLeaving.count)), "RX;",
                       "RX; alone")
        XCTAssertFalse(transport.allWritten.contains("\u{04}"), "no terminate in a KY")
        XCTAssertEqual(heard.events.map(\.play), [6, 6])
        guard case .failed(let words) = heard.events.last?.event else { return XCTFail("\(heard.events)") }
        XCTAssertTrue(words.contains("mode"), words)
        // What the app did, not what the radio sent: what it holds is open.
        XCTAssertTrue(words.hasSuffix("nothing more was handed to it."), words)
    }

    /// The same, when the sub-mode changes and the mode does not — in the
    /// poll's own order, where `DT` now comes before `KY`.
    func testLeavingFSKDMidMessageDropsTheRest() {
        let (driver, transport, _, heard) = startedKX2()
        put(transport)
        driver.sendText(sixtyCharacters, play: 7)
        release(transport)
        transport.inject(ifReply(mode: "6"))
        transport.inject("KS020;")
        transport.inject("DT1;")
        transport.inject("KY0;")
        XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 1)
        guard case .failed = heard.events.last?.event else { return XCTFail("\(heard.events)") }
    }

    /// The same, when the radio goes to DATA-REV.
    func testGoingToDataRevMidMessageDropsTheRest() {
        let (driver, transport, _, heard) = startedKX2()
        put(transport)
        driver.sendText(sixtyCharacters, play: 8)
        release(transport)
        transport.inject(ifReply(mode: "9"))
        transport.inject("DT2;")
        transport.inject("KY0;")
        XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 1)
        XCTAssertTrue(transport.writtenExcludingPolls.hasSuffix("RX;"), transport.writtenExcludingPolls)
        guard case .failed(let words) = heard.events.last?.event else { return XCTFail("\(heard.events)") }
        XCTAssertTrue(words.contains("DATA REV"), words)
    }

    /// One queue: CW is refused while modem text is on its way, and modem
    /// text is refused while CW is, so the two never share the radio's buffer.
    func testAModemMessageAndCWNeverInterleave() {
        let (driver, transport, _, heard) = startedKX2()
        put(transport)
        driver.sendText(sixtyCharacters, play: 8)
        driver.sendInternalKeyerText("CW WORDS")
        release(transport)
        release(transport)
        release(transport)
        XCTAssertFalse(packets(transport.writtenExcludingPolls).joined().contains("CW WORDS"))
        XCTAssertEqual(packets(transport.writtenExcludingPolls).joined(), sixtyCharacters)

        XCTAssertEqual(heard.events.count, 0, "\(heard.events)")

        // CW part-sent when the mode turns to DATA: the CW left here is
        // dropped there and then, so the modem's packets go out alone.
        let (cwDriver, cwTransport, _, _) = startedKX2()
        inCW(cwTransport)
        cwDriver.sendInternalKeyerText(sixtyCharacters)
        put(cwTransport)
        cwDriver.sendText("RTTY WORDS", play: 9)
        release(cwTransport)
        release(cwTransport)
        XCTAssertEqual(packets(cwTransport.writtenExcludingPolls), ["RTTY WORDS"])
    }

    /// In DATA, a `KY` packet goes out as data ("use with CW-to-DATA"): the
    /// CW keys must never put text on the air as RTTY, nor a CW message left
    /// queued when the mode changes.
    func testCWIsNeverSentInTheDataMode() {
        let (driver, transport, _, _) = startedKX2()
        put(transport)
        driver.sendInternalKeyerText("TEST")
        XCTAssertEqual(transport.writtenExcludingPolls, "")

        inCW(transport)
        driver.sendInternalKeyerText(sixtyCharacters)
        XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 1)
        transport.inject(ifReply(mode: "6"))
        transport.inject("KY0;")
        XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 1, transport.writtenExcludingPolls)
        XCTAssertTrue(transport.writtenExcludingPolls.hasSuffix("RX;"), transport.writtenExcludingPolls)
    }

    /// Final review Minor 10: the CW the driver will not hand over in DATA
    /// is refused in words the app shows, never dropped without one; out of
    /// DATA, and before the radio has said its mode, nothing is refused.
    func testCWAskedForInTheDataModeIsRefusedInWords() {
        let (driver, transport, _, _) = startedKX2()
        XCTAssertNil(driver.internalKeyerSendRefusal, "the mode not yet known")
        put(transport)
        XCTAssertEqual(driver.internalKeyerSendRefusal, ElecraftKXDriver.cwInDataRefusal)
        XCTAssertEqual(ElecraftKXDriver.cwInDataRefusal,
                       "The radio is in DATA, where its keyer sends text as data, not CW. Change its mode to CW.")
        inCW(transport)
        XCTAssertNil(driver.internalKeyerSendRefusal)
    }

    /// G5's `TX`: "TX command is ignored in these modes" (FSK D, PSK D).
    func testTXIsNeverWrittenForText() {
        let (driver, transport, later, _) = startedKX2()
        put(transport)
        driver.sendText(sixtyCharacters, play: 10)
        release(transport)
        transport.inject("TQ1;")
        driver.stopText()
        later.runAll()
        XCTAssertFalse(transport.allWritten.contains("TX;"), transport.allWritten)
    }

    // MARK: The end of a message

    func testTheMessageEndsWhenTheCountIsZeroAndTheRadioIsInReceive() {
        let (driver, transport, _, heard) = startedKX2()
        put(transport)
        driver.sendText("CQ KE5CW", play: 11)
        release(transport)
        transport.inject("TQ1;")
        XCTAssertEqual(heard.events.map(\.event), [.started])
        driver.pollNow()
        transport.inject("TB000;")
        transport.inject("TQ0;")
        XCTAssertEqual(heard.events.map(\.event), [.started, .finished])
        XCTAssertEqual(heard.events.map(\.play), [11, 11])
    }

    func testACountAboveZeroIsAStart() {
        let (driver, transport, _, heard) = startedKX2()
        put(transport)
        driver.sendText("CQ KE5CW", play: 12)
        release(transport)
        transport.inject("TB300;")
        XCTAssertEqual(heard.events.map(\.event), [.started])
    }

    /// Replies to a poll written before the text was handed over say nothing
    /// about the text: an empty buffer read before the start is not the
    /// empty buffer that ends it.
    func testAPollAnsweredBeforeTheTextDoesNotEndTheMessage() {
        let (driver, transport, _, heard) = startedKX2()
        put(transport)
        driver.sendText("CQ KE5CW", play: 13)
        release(transport)
        transport.inject("TB000;")
        transport.inject("TQ0;")
        XCTAssertEqual(heard.events.count, 0, "\(heard.events)")
        transport.inject("TQ1;")
        transport.inject("TQ0;")
        XCTAssertEqual(heard.events.map(\.event), [.started],
                       "the TB000 read before the start does not count once it starts")
        driver.pollNow()
        transport.inject("TB000;")
        transport.inject("TQ0;")
        XCTAssertEqual(heard.events.map(\.event), [.started, .finished])
    }

    /// A KX adds "a 4-second 'idle time' … each time you stop sending": the
    /// buffer is empty but the radio is still keyed.
    func testACountOfZeroWhileStillKeyedIsNotTheEnd() {
        let (driver, transport, _, heard) = startedKX2()
        put(transport)
        driver.sendText("CQ KE5CW", play: 14)
        release(transport)
        transport.inject("TQ1;")
        driver.pollNow()
        transport.inject("TB000;")
        transport.inject("TQ1;")
        XCTAssertEqual(heard.events.map(\.event), [.started])
        driver.pollNow()
        transport.inject("TB000;")
        transport.inject("TQ0;")
        XCTAssertEqual(heard.events.map(\.event), [.started, .finished])
    }

    /// While packets are still queued here, an empty buffer is not the end.
    func testAnEmptyBufferWithPacketsStillHereIsNotTheEnd() {
        let (driver, transport, _, heard) = startedKX2()
        put(transport)
        driver.sendText(sixtyCharacters, play: 15)
        release(transport)
        transport.inject("TQ1;")
        transport.inject("TB000;")
        transport.inject("TQ0;")
        XCTAssertEqual(heard.events.map(\.event), [.started])
    }

    func testAMessageThatNeverStartsFailsAndUnkeys() {
        let (driver, transport, later, heard) = startedKX2()
        put(transport)
        driver.sendText("CQ KE5CW", play: 16)
        release(transport)
        XCTAssertTrue(later.delays.contains(ElecraftKXDriver.textStartDeadline), "\(later.delays)")
        later.run(delay: ElecraftKXDriver.textStartDeadline)
        XCTAssertTrue(transport.writtenExcludingPolls.hasSuffix("RX;"), transport.writtenExcludingPolls)
        XCTAssertEqual(heard.events.map(\.play), [16])
        XCTAssertEqual(heard.events.last?.event, .failed("The radio took the text and did not transmit."))
    }

    /// The radio never answers the mode read the first packet waits for:
    /// nothing is handed over, and the send fails saying so.
    func testAMessageTheRadioNeverConfirmsFailsWithNothingSent() {
        let (driver, transport, later, heard) = startedKX2()
        put(transport)
        driver.sendText("CQ KE5CW", play: 17)
        later.run(delay: ElecraftKXDriver.textStartDeadline)
        XCTAssertEqual(packets(transport.allWritten), [])
        guard case .failed(let words) = heard.events.last?.event else { return XCTFail("\(heard.events)") }
        XCTAssertTrue(words.contains("nothing was sent"), words)
    }

    func testAStartedMessageIsNotFailedByTheStartDeadline() {
        let (driver, transport, later, heard) = startedKX2()
        put(transport)
        driver.sendText("CQ KE5CW", play: 17)
        release(transport)
        transport.inject("TQ1;")
        transport.clearWritten()
        later.run(delay: ElecraftKXDriver.textStartDeadline)
        XCTAssertEqual(transport.writtenExcludingPolls, "")
        XCTAssertEqual(heard.events.map(\.event), [.started])
    }

    /// The K3 review's K2: "never started" is four polls of the first
    /// packet, not of the key. A first packet handed over late is not failed
    /// by a deadline armed before it went; the one armed when it went still
    /// fails a radio that never keys.
    func testTheStartDeadlineRunsFromTheFirstPacket() {
        let (driver, transport, later, heard) = startedKX2()
        put(transport)
        driver.sendText("CQ KE5CW", play: 18)
        let armedAtTheKey = 0..<later.count
        release(transport)
        XCTAssertEqual(packets(transport.allWritten), ["CQ KE5CW"])
        let afterThePacket = transport.writtenExcludingPolls
        later.run(delay: ElecraftKXDriver.textStartDeadline, in: armedAtTheKey)
        XCTAssertEqual(heard.events.map(\.event), [], "the packet went after that deadline was armed")
        XCTAssertEqual(transport.writtenExcludingPolls, afterThePacket, "and nothing was written")
        let armedAtThePacket = armedAtTheKey.upperBound..<later.count
        later.run(delay: ElecraftKXDriver.textStartDeadline, in: armedAtThePacket)
        XCTAssertEqual(heard.events.map(\.play), [18])
        XCTAssertEqual(heard.events.last?.event, .failed("The radio took the text and did not transmit."))
        XCTAssertTrue(transport.writtenExcludingPolls.hasSuffix("RX;"), transport.writtenExcludingPolls)
    }

    /// The K3 review's K2: before the first packet the reason says what the
    /// radio did say — its buffer full, FSK D with no room said, or no fresh
    /// mode read (an `IF` and a `DT` after it) at all.
    func testANeverStartedMessageSaysWhatTheRadioSaid() {
        for (replies, reason) in [
            ([ifReply(mode: "6"), "DT2;", "KY1;"], "The radio's text buffer stayed full; nothing was sent."),
            ([ifReply(mode: "6"), "DT2;"],
             "The radio was in FSK D but did not say it had room for the text; nothing was sent."),
            ([], "The radio did not confirm it was in FSK D; nothing was sent."),
        ] {
            let (driver, transport, later, heard) = startedKX2()
            put(transport)
            driver.sendText("CQ KE5CW", play: 19)
            replies.forEach { transport.inject($0) }
            later.run(delay: ElecraftKXDriver.textStartDeadline)
            XCTAssertEqual(packets(transport.allWritten), [], reason)
            XCTAssertEqual(heard.events.map(\.event), [.failed(reason)])
        }
    }

    /// Review Important 2: the bound is the larger of the code's own time —
    /// FIGS and LTRS shifts counted — and the keyer's time at the speed the
    /// radio reports, because G5 calls `KY` "CW-to-DATA" and which of the two
    /// the radio keeps is open. An unknown speed is the slowest `KS` takes.
    func testTheBoundAllowsForShiftsAndTheKeyerSpeed() {
        let margin = ElecraftKXDriver.textEndMargin
        let shifted = "KE5CW 599 TX"
        let codes = Baudot.encode(shifted).count
        XCTAssertGreaterThan(codes, shifted.count, "the shifts are characters on the air too")
        XCTAssertGreaterThanOrEqual(ElecraftKXDriver.textBound(remaining: shifted, wpm: 50),
                                    Double(codes) * 7.5 / 45.45 + margin)
        let cwSeconds = KeyerTiming.totalDurationMs(text: sixtyCharacters, wpm: 20) / 1000
        XCTAssertGreaterThan(cwSeconds, 2 * Double(sixtyCharacters.count) * 7.5 / 45.45,
                             "59 characters at 20 WPM take more than twice their time at 45.45 baud")
        XCTAssertEqual(ElecraftKXDriver.textBound(remaining: sixtyCharacters, wpm: 20), cwSeconds + margin,
                       accuracy: 0.000_1)
        XCTAssertEqual(ElecraftKXDriver.textBound(remaining: sixtyCharacters, wpm: nil),
                       ElecraftKXDriver.textBound(remaining: sixtyCharacters, wpm: ElecraftKXDriver.slowestKeyerSpeed))
        XCTAssertEqual(ElecraftKXDriver.slowestKeyerSpeed, 8)
        XCTAssertGreaterThan(margin, 4, "covers the radio's 4-second idle time")
    }

    /// Review Important 2: the bound is armed again from now each time the
    /// message is seen to move — a packet handed over, the radio's count
    /// falling — so a long message is never cut while it is still going
    /// out; an earlier arming does nothing.
    func testTheBoundIsArmedAgainAsTheMessageProgresses() {
        let (driver, transport, later, heard) = startedKX2()
        put(transport)
        transport.inject("KS020;")
        driver.sendText(sixtyCharacters, play: 18)
        XCTAssertEqual(later.delays.last ?? 0,
                       ElecraftKXDriver.textBound(remaining: sixtyCharacters, wpm: 20), accuracy: 0.000_1)
        release(transport)
        transport.inject("TQ1;")
        let armedOnHandOver = later.count
        driver.pollNow()
        transport.inject("TB900;")
        XCTAssertEqual(later.count, armedOnHandOver, "nine or more is not news while it holds more")
        driver.pollNow()
        transport.inject("TB500;")
        XCTAssertEqual(later.count, armedOnHandOver + 1, "the count fell")
        later.run(0..<(later.count - 1))
        XCTAssertEqual(heard.events.map(\.event), [.started], "an earlier arming ends nothing")
        later.run((later.count - 1)..<later.count)
        guard case .failed(let words) = heard.events.last?.event else { return XCTFail("\(heard.events)") }
        XCTAssertFalse(words.isEmpty)
    }

    // MARK: Replies made before the last packet reached the radio

    /// The radio's answers to the poll in DATA, `IF;KS;IC;DT;KY;TB;TQ;`, in
    /// its order (no `IC`: its reply is binary, and nothing here reads it).
    private func answerPoll(_ transport: MockSerialTransport, room: Bool = true, tb: String, tq: String) {
        transport.inject(ifReply(mode: "6"))
        transport.inject("KS012;")
        transport.inject("DT2;")
        transport.inject(room ? "KY0;" : "KY1;")
        transport.inject(tb)
        transport.inject(tq)
    }

    /// Wire order, keyer speed 12, 59 characters (the review's case): the
    /// second packet's tail says the buffer is full; a poll written after
    /// that packet then finds room, and its `KY0;` hands over the last
    /// packet. That poll's `TB800;` (eight to send) was answered *before* the last packet
    /// reached the radio, so it says nothing of it: the bound still covers
    /// the eight characters and the packet after them. Only a `TB` asked
    /// after the packet may lower it.
    func testATBAnsweredBeforeTheLastPacketNeverShortensTheBound() {
        let (driver, transport, later, _) = startedKX2()
        put(transport)
        transport.inject("KS012;")
        driver.sendText(sixtyCharacters, play: 30)
        release(transport)                                  // packet 1, then IF;DT;KY;
        transport.inject("TQ1;")
        release(transport)                                  // packet 2, then IF;DT;KY;
        driver.pollNow()                                    // asked after packet 2
        transport.inject(ifReply(mode: "6"))                // packet 2's tail: full
        transport.inject("DT2;")
        transport.inject("KY1;")
        XCTAssertEqual(packets(transport.allWritten).count, 2)
        transport.inject(ifReply(mode: "6"))                // the poll: room, the last packet goes…
        transport.inject("KS012;")
        transport.inject("DT2;")
        transport.inject("KY0;")
        let sent = packets(transport.allWritten)
        XCTAssertEqual(sent.count, 3)
        transport.inject("TB800;")                          // …and then its TB, asked before it
        transport.inject("TQ1;")
        let held = String(sixtyCharacters.suffix(8 + (sent.last?.count ?? 0)))
        let needed = ElecraftKXDriver.textBound(remaining: held, wpm: 12)
        XCTAssertGreaterThanOrEqual(later.delays.last ?? 0, needed,
                                    "a TB asked before the last packet cannot shorten the bound below the packet")

        driver.pollNow()                                    // asked after the last packet
        answerPoll(transport, tb: "TB900;", tq: "TQ1;")
        XCTAssertGreaterThanOrEqual(later.delays.last ?? 0, needed, "nine or more is not news")

        driver.pollNow()
        answerPoll(transport, tb: "TB500;", tq: "TQ1;")
        XCTAssertEqual(later.delays.last ?? 0,
                       ElecraftKXDriver.textBound(remaining: String(sixtyCharacters.suffix(5)), wpm: 12),
                       accuracy: 0.000_1, "a TB asked after the last packet is progress")
    }

    /// The same order, with the radio dropped between packets: the poll's
    /// `TB000;` and `TQ0;` were answered before the last packet reached the
    /// radio, so they cannot end the message while that packet is in it.
    /// The `TB000;` and `TQ0;` of a poll asked after it do.
    func testAnEndReadBeforeTheLastPacketDoesNotEndTheMessage() {
        let (driver, transport, _, heard) = startedKX2()
        put(transport)
        transport.inject("KS012;")
        driver.sendText(sixtyCharacters, play: 31)
        release(transport)
        transport.inject("TQ1;")
        release(transport)
        driver.pollNow()
        transport.inject(ifReply(mode: "6"))
        transport.inject("DT2;")
        transport.inject("KY1;")
        answerPoll(transport, tb: "TB000;", tq: "TQ0;")   // the last packet goes on its KY0;
        XCTAssertEqual(packets(transport.allWritten).count, 3)
        XCTAssertEqual(heard.events.map(\.event), [.started],
                       "an empty buffer read before the last packet is not the end of it")

        driver.pollNow()
        answerPoll(transport, tb: "TB500;", tq: "TQ1;")
        XCTAssertEqual(heard.events.map(\.event), [.started])
        driver.pollNow()
        answerPoll(transport, tb: "TB000;", tq: "TQ0;")
        XCTAssertEqual(heard.events.map(\.event), [.started, .finished])
        XCTAssertFalse(transport.allWritten.contains("\u{04}"), "the terminate is never written")
    }

    /// Review Minor 3: a poll written after packet 1 but before packet 2 is
    /// answered after packet 2 went; its `IF;DT;KY0;` say nothing of the
    /// mode or the room after packet 2, so they release nothing. Packet 2's
    /// own tail does.
    func testAPollAskedBeforeAPacketReleasesNothingAfterIt() {
        let (driver, transport, _, _) = startedKX2()
        put(transport)
        driver.sendText(sixtyCharacters, play: 32)
        release(transport)                                  // packet 1, then IF;DT;KY;
        driver.pollNow()                                    // asked after packet 1
        release(transport)                                  // packet 1's tail: packet 2 goes
        XCTAssertEqual(packets(transport.allWritten).count, 2)
        answerPoll(transport, tb: "TB500;", tq: "TQ1;")     // the poll, answered after packet 2
        XCTAssertEqual(packets(transport.allWritten).count, 2,
                       "a mode read asked before packet 2 does not release packet 3")
        release(transport)                                  // packet 2's tail
        XCTAssertEqual(packets(transport.allWritten).count, 3)
    }

    /// Fix 6 review, Minor 1: a `KY0;` that answers nothing owed — a
    /// duplicate, or a stray — is never fresh. Packet 1's tail says the
    /// buffer is full; a second `KY0;` behind it releases nothing. The
    /// next poll's own answers do.
    func testARoomNothingAskedForReleasesNothing() {
        let (driver, transport, _, _) = startedKX2()
        put(transport)
        driver.sendText(sixtyCharacters, play: 33)
        release(transport)                                  // packet 1, then IF;DT;KY;
        transport.inject(ifReply(mode: "6"))                // its tail: FSK D, full
        transport.inject("DT2;")
        transport.inject("KY1;")
        transport.inject("KY0;")                            // no KY owed
        XCTAssertEqual(packets(transport.allWritten).count, 1, "a room nothing asked for releases nothing")
        driver.pollNow()
        transport.inject(ifReply(mode: "6"))
        transport.inject("KS012;")
        transport.inject("DT2;")
        transport.inject("KY0;")
        XCTAssertEqual(packets(transport.allWritten).count, 2)
    }

    /// Review Focus 5: a message that never ends is ended by the bound —
    /// the radio's own terminate, and the send fails with words.
    func testAMessageThatNeverLeavesTransmitIsTerminatedAndFails() {
        let (driver, transport, later, heard) = startedKX2()
        put(transport)
        driver.sendText(sixtyCharacters, play: 18)
        release(transport)
        transport.inject("TQ1;")
        transport.clearWritten()
        later.runAll()
        XCTAssertEqual(transport.writtenExcludingPolls, "KY \u{04};RX;")
        XCTAssertEqual(heard.events.map(\.play), [18, 18])
        guard case .failed(let words) = heard.events.last?.event else { return XCTFail("\(heard.events)") }
        XCTAssertFalse(words.isEmpty)
        release(transport)
        XCTAssertEqual(transport.writtenExcludingPolls, "KY \u{04};RX;", "nothing more is handed over")
    }

    func testAFinishedMessageIsNotFailedByItsBound() {
        let (driver, transport, later, heard) = startedKX2()
        put(transport)
        driver.sendText("CQ", play: 19)
        release(transport)
        transport.inject("TQ1;")
        driver.pollNow()
        transport.inject("TB000;")
        transport.inject("TQ0;")
        transport.clearWritten()
        later.runAll()
        XCTAssertEqual(transport.writtenExcludingPolls, "")
        XCTAssertEqual(heard.events.map(\.event), [.started, .finished])
    }

    /// Review M1: a message ends once, whatever ends it; and a timer of an
    /// earlier message never ends a later one — even under the same number,
    /// so it is the message the timer belongs to, not its number, that holds.
    func testAMessageEndsOnceAndItsTimersNeverEndTheNext() {
        let (driver, transport, later, heard) = startedKX2()
        put(transport)
        driver.sendText("CQ KE5CW", play: 60)
        release(transport)
        transport.inject("TQ1;")
        driver.stopText()
        driver.stopText()
        transport.inject("TB000;")
        transport.inject("TQ0;")
        let firstsTimers = later.count
        later.runAll()
        XCTAssertEqual(heard.events.map(\.event), [.started, .stopped])

        driver.sendText("TU", play: 60)
        release(transport)
        transport.inject("TQ1;")
        transport.clearWritten()
        later.run(0..<firstsTimers)
        XCTAssertEqual(heard.events.map(\.event), [.started, .stopped, .started])
        XCTAssertEqual(transport.writtenExcludingPolls, "", "the first message's timers wrote nothing")
    }

    // MARK: Esc

    func testStopDropsTheQueueAndWritesEndOfTextThenRX() {
        let (driver, transport, later, heard) = startedKX2()
        put(transport)
        driver.sendText(sixtyCharacters, play: 20)
        release(transport)
        transport.inject("TQ1;")
        transport.clearWritten()
        driver.stopText()
        XCTAssertEqual(transport.writtenExcludingPolls, "KY \u{04};RX;")
        driver.stopText()
        release(transport)
        later.runAll()
        transport.inject("TB000;")
        transport.inject("TQ0;")
        XCTAssertEqual(transport.writtenExcludingPolls, "KY \u{04};RX;")
        XCTAssertEqual(heard.events.map(\.event), [.started, .stopped])
        XCTAssertEqual(heard.events.map(\.play), [20, 20])
    }

    /// One at a time: a message asked for while another is on the air is
    /// refused under its own number, and the one on the air goes on.
    func testAPlayArrivingWhileOneIsOnTheAirIsRefusedUnderItsOwnNumber() {
        let (driver, transport, _, heard) = startedKX2()
        put(transport)
        driver.sendText("CQ KE5CW", play: 21)
        driver.sendText("TU", play: 22)
        XCTAssertEqual(heard.events.map(\.play), [22])
        guard case .failed = heard.events.last?.event else { return XCTFail("\(heard.events)") }
        release(transport)
        transport.inject("TQ1;")
        driver.pollNow()
        transport.inject("TB000;")
        transport.inject("TQ0;")
        XCTAssertEqual(heard.events.map(\.play), [22, 21, 21])
        XCTAssertFalse(packets(transport.allWritten).joined().contains("TU"))
    }

    // MARK: What the modem is handed

    /// Which characters `KY` sends in RTTY is open; the modem is handed only
    /// letters, figures, the space and five marks both CW and Baudot carry.
    func testTheModemIsHandedOnlyCharactersItCertainlySends() {
        let (driver, transport, _, _) = startedKX2()
        XCTAssertEqual(driver.textModemUnsendable(in: "cq de ke5cw/p 5nn? 1.5, -"), [])
        XCTAssertEqual(driver.textModemUnsendable(in: "CQ! #1 (TEST) ;@<>"), ["!", "#", "(", ")", ";", "@", "<", ">"])
        put(transport)
        driver.sendText("CQ! #TEST", play: 23)
        release(transport)
        XCTAssertEqual(packets(transport.writtenExcludingPolls), ["CQ TEST"])
    }
}
