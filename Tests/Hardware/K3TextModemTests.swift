import XCTest
@testable import QSOPartyLogger

/// The K3's own RTTY modem over CAT (`TextModemCapable`), beside the app's
/// modem (`RTTYTonesCapable`, `K3ProtocolTests`): DATA, sub-mode FSK D, the
/// text handed over as `KY` packets and the decode read with `TB` (Pgmrs Ref
/// G5). The KX's modem (`KXTextModemTests`) is the worked example; what
/// differs is that a K3 reads its sub-mode from `IF`'s field `d` under `K31`
/// (G5 `IF`), so no `DT;` is polled, and that it has no CW queue of its own to
/// share the buffer with — the app keys its CW on a line.
final class K3TextModemTests: XCTestCase {

    /// Work the driver asks to have run later, held until a test runs it.
    private final class Later: @unchecked Sendable {
        private let lock = NSLock()
        private var _jobs: [(delay: TimeInterval, work: @Sendable () -> Void)] = []
        var delays: [TimeInterval] { lock.withLock { _jobs.map(\.delay) } }
        var count: Int { lock.withLock { _jobs.count } }
        func add(_ delay: TimeInterval, _ work: @escaping @Sendable () -> Void) {
            lock.withLock { _jobs.append((delay, work)) }
        }
        func run(delay: TimeInterval) {
            let due = lock.withLock { _jobs.filter { abs($0.delay - delay) < 0.000_1 } }
            due.forEach { $0.work() }
        }
        func run(_ range: Range<Int>) {
            let due = lock.withLock { Array(_jobs[range]) }
            due.forEach { $0.work() }
        }
        /// The jobs of `delay` among those armed in `range`, in order.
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
        var events: [(play: Int, event: TransmitAudioEvent)] { lock.withLock { _events } }
        var text: [String] { lock.withLock { _text } }
        func add(_ play: Int, _ event: TransmitAudioEvent) { lock.withLock { _events.append((play, event)) } }
        func add(_ text: String) { lock.withLock { _text.append(text) } }
    }

    private func startedK3() -> (ElecraftK3Driver, MockSerialTransport, Later, Heard) {
        let later = Later()
        let heard = Heard()
        // No poll timer: each poll is written by the test (`pollNow`), so
        // which replies answer which queries is the test's to say.
        let driver = ElecraftK3Driver(after: { later.add($0, $1) }, polls: false)
        let transport = MockSerialTransport()
        driver.onTextSendEvent = { heard.add($0, $1) }
        driver.onTextReceived = { heard.add($0) }
        driver.start(transport: transport)
        addTeardownBlock { driver.stop() }
        transport.inject("OM APXSDFfLVR--;")
        transport.clearWritten()
        return (driver, transport, later, heard)
    }

    /// A spec-exact 38-character `IF` reply (G5 `IF`:
    /// `IF[f]*****+yyyyrx*00tmvspbd1*;`): 14.080 MHz, `mode`, sub-mode `d`.
    private func ifReply(mode: Character, subMode: Character = "2", transmitting: Bool = false) -> String {
        String(format: "IF%011d", 14_080_000) + "     " + "+0000" + "0" + "0" + " 00"
            + (transmitting ? "1" : "0") + String(mode) + "0000" + String(subMode) + "1" + " ;"
    }

    /// DATA in `subMode`; the `K31;OM;` the first `IF` asks again is cleared.
    private func put(_ transport: MockSerialTransport, inData subMode: Character = "2") {
        transport.inject(ifReply(mode: "6", subMode: subMode))
        transport.clearWritten()
    }

    private func inCW(_ transport: MockSerialTransport) {
        transport.inject(ifReply(mode: "3", subMode: "0"))
        transport.clearWritten()
    }

    /// The radio's answers to `IF;KY;` — what each packet waits for — in its
    /// order: still DATA, still FSK D, room in the buffer.
    private func release(_ transport: MockSerialTransport) {
        transport.inject(ifReply(mode: "6"))
        transport.inject("KY0;")
    }

    /// The packets written, in order — `KY` and a space, which the bare
    /// `KY;` query never is.
    private func packets(_ written: String) -> [String] {
        written.components(separatedBy: ";").filter { $0.hasPrefix("KY ") }.map { String($0.dropFirst(3)) }
    }

    private let sixtyCharacters = "CQ TEST CQ TEST DE KE5CW KE5CW KE5CW TEST CQ TEST KE5CW KE5"

    // MARK: Which road RTTY selects

    /// Design call 9: the radio's own modem is the road until the operator
    /// chooses otherwise. "FSK D is identical to AFSK A, except that Direct
    /// modulation is used, via FSK IN, ASCII, or the keyer paddle" (D10);
    /// `MD6;` first — "Use DT only when the transceiver is in DATA mode" (G5).
    func testRTTYSelectsDataThenFSKDWhenTheRadiosModemIsChosen() {
        let (driver, transport, _, _) = startedK3()
        driver.setMode(rawMode: "RTTY")
        XCTAssertEqual(transport.writtenExcludingPolls, "MD6;DT2;MD6;", "before any choice")
        transport.clearWritten()
        driver.selectTextModem(true)
        driver.setMode(rawMode: "RTTY")
        XCTAssertEqual(transport.writtenExcludingPolls, "MD6;DT2;MD6;")
    }

    /// The app's modem is c0d5782's road, with `MD6;` after the sub-mode
    /// (below); the choice itself writes nothing, and `DIGI` is DATA A on
    /// either road.
    func testWithTheAppsModemChosenRTTYStillSelectsAFSKA() {
        let (driver, transport, _, _) = startedK3()
        driver.selectTextModem(false)
        XCTAssertEqual(transport.writtenExcludingPolls, "", "the choice commands no mode")
        driver.setMode(rawMode: "RTTY")
        XCTAssertEqual(transport.writtenExcludingPolls, "MD6;DT1;MD6;")
        transport.clearWritten()
        driver.setMode(rawMode: "DIGI")
        XCTAssertEqual(transport.writtenExcludingPolls, "MD6;DT0;MD6;")
        transport.clearWritten()
        driver.selectTextModem(true)
        driver.setMode(rawMode: "DIGI")
        XCTAssertEqual(transport.writtenExcludingPolls, "MD6;DT0;MD6;")
        transport.clearWritten()
        driver.setMode(rawMode: "RTTY")
        XCTAssertEqual(transport.writtenExcludingPolls, "MD6;DT2;MD6;")
    }

    // MARK: A lost `K31;` — the sub-mode asked for again (review Minor 1)

    /// G5 `IF`, field `d`: "Basic RSP format: always 0; K3 Extended RSP
    /// format (K31): DATA sub-mode". So an `IF` asked after `MD6;DT1;` that
    /// still reads DATA with `d` 0 may be a radio in AFSK A whose `K31;` was
    /// lost. `K31;` — a reply format, keying nothing — is written again, at
    /// most twice, and meanwhile the reason says what is known.
    func testAfterRTTYADataReplyWithoutTheSubModeAsksForTheExtendedFormatAgain() {
        let (driver, transport, _, _) = startedK3()
        driver.selectTextModem(false)
        inCW(transport)
        driver.setMode(rawMode: "RTTY")
        transport.clearWritten()

        driver.pollNow()
        transport.inject(ifReply(mode: "6", subMode: "0"))
        XCTAssertEqual(transport.writtenExcludingPolls, "K31;")
        XCTAssertEqual(driver.rttyUnreadyReason, ElecraftK3Driver.subModeAskedAgainReason(.afskA))
        XCTAssertNil(driver.rttyDialRelation)

        driver.pollNow()
        transport.inject(ifReply(mode: "6", subMode: "0"))
        XCTAssertEqual(transport.writtenExcludingPolls, "K31;K31;")

        driver.pollNow()
        transport.inject(ifReply(mode: "6", subMode: "0"))
        XCTAssertEqual(transport.writtenExcludingPolls, "K31;K31;", "twice, and no more")
        XCTAssertEqual(driver.rttyUnreadyReason, ElecraftK3Driver.subModeStillUnsaidReason(.afskA))
        XCTAssertNil(driver.rttyDialRelation)

        driver.pollNow()
        transport.inject(ifReply(mode: "6", subMode: "1"))
        XCTAssertNil(driver.rttyUnreadyReason)
        XCTAssertEqual(driver.rttyDialRelation, .markIsDial(audio: .lower))
        XCTAssertEqual(transport.writtenExcludingPolls, "K31;K31;")
    }

    /// The same on the radio's own road, where RTTY asks for FSK D.
    func testOnTheRadiosRoadTheSameIsAskedAgainForFSKD() {
        let (driver, transport, _, _) = startedK3()
        inCW(transport)
        driver.setMode(rawMode: "RTTY")
        transport.clearWritten()
        driver.pollNow()
        transport.inject(ifReply(mode: "6", subMode: "0"))
        XCTAssertEqual(transport.writtenExcludingPolls, "K31;")
        XCTAssertEqual(driver.textModemUnreadyReason, ElecraftK3Driver.subModeAskedAgainReason(.fskD))
        driver.pollNow()
        transport.inject(ifReply(mode: "6", subMode: "2"))
        XCTAssertNil(driver.textModemUnreadyReason)
    }

    /// Only an `IF` asked after the sub-mode was written is evidence: one
    /// on its way before it reads the radio as it was, and asks nothing
    /// again. `DIGI` asks for DATA A, whose `d` is 0 in either format; and
    /// nothing is asked again without a mode asked for — not on connect.
    func testOnlyAReplyAfterTheSubModeWasAskedForIsDoubted() {
        let (driver, transport, _, _) = startedK3()
        driver.selectTextModem(false)
        inCW(transport)
        driver.pollNow()                                    // on its way before RTTY
        driver.setMode(rawMode: "RTTY")
        transport.clearWritten()
        transport.inject(ifReply(mode: "6", subMode: "0"))
        XCTAssertEqual(transport.writtenExcludingPolls, "", "a reply asked before MD6;DT1; is not evidence")
        XCTAssertEqual(driver.rttyUnreadyReason, ElecraftK3Driver.rttyNeedsAFSKAReason)

        driver.setMode(rawMode: "DIGI")
        transport.clearWritten()
        driver.pollNow()
        transport.inject(ifReply(mode: "6", subMode: "0"))
        XCTAssertEqual(transport.writtenExcludingPolls, "", "DATA A is what DIGI asked for")

        let (_, fresh, _, _) = startedK3()
        fresh.inject(ifReply(mode: "6", subMode: "0"))      // the first IF asks K31;OM; as before
        fresh.clearWritten()
        fresh.inject(ifReply(mode: "6", subMode: "0"))
        XCTAssertEqual(fresh.writtenExcludingPolls, "", "nothing is asked again unless a mode was asked for")
    }

    /// Review Minor 2. G5 `MD`, note 2 (k3_programmers_reference_g5.txt,
    /// lines 713–717): "DATA and DATA-REV select the data sub-mode that was
    /// last in effect on the present band. … The norm/rev conditions for the
    /// K3's data sub-modes are handled in two pairs at present: DATA A/PSK
    /// D, and AFSK A/FSK D. E.g., if the radio is set up for DATA A mode,
    /// alternating between MD6 and MD9 will cause both DATA A and PSK D to
    /// be set to the same normal/reverse condition." So `MD6;` sets normal
    /// the pair of the sub-mode in effect when it lands: the first `MD6;`
    /// that of whatever the band was last in (DATA A after FT8), not RTTY's.
    /// After `DT1;`/`DT2;` the sub-mode in effect is RTTY's own, so a
    /// second `MD6;` sets the AFSK A/FSK D pair normal — on both roads.
    func testRTTYEndsWithDataAgainSoItsOwnPairIsNormal() {
        for radioModem in [false, true] {
            let bytes = ElecraftK3Driver.cmdSetMode(rawMode: "RTTY", frequencyHz: 14_080_000, radioModem: radioModem)
            XCTAssertEqual(bytes, radioModem ? "MD6;DT2;MD6;" : "MD6;DT1;MD6;")
            XCTAssertTrue(bytes?.hasPrefix("MD6;") ?? false, "DT only in DATA: the mode goes first")
            XCTAssertTrue(bytes?.hasSuffix("MD6;") ?? false, "DATA again, after the sub-mode")
        }
        XCTAssertEqual(ElecraftK3Driver.cmdSetMode(rawMode: "DIGI", frequencyHz: 14_074_000), "MD6;DT0;MD6;",
                       "the linked program's DATA A ends the same way (below)")
    }

    /// Fix 6 review, Minor 3: `DIGI` on the same G5 grounds as RTTY. G5
    /// `MD`, note 2 (k3_programmers_reference_g5.txt, lines 713–717): "DATA
    /// and DATA-REV select the data sub-mode that was last in effect on the
    /// present band. … The norm/rev conditions for the K3's data sub-modes
    /// are handled in two pairs at present: DATA A/PSK D, and AFSK A/FSK D.
    /// E.g., if the radio is set up for DATA A mode, alternating between MD6
    /// and MD9 will cause both DATA A and PSK D to be set to the same
    /// normal/reverse condition." After RTTY the first `MD6;` sets normal
    /// the AFSK A/FSK D pair, the band's last; `DT0;` then brings DATA A up
    /// in whatever sense that pair was last left — reversed, FT8 would be
    /// sent and heard inverted. The second `MD6;` sets DATA A/PSK D normal.
    func testDIGIEndsWithDataAgainSoDataAsPairIsNormal() {
        for radioModem in [false, true] {
            let bytes = ElecraftK3Driver.cmdSetMode(rawMode: "DIGI", frequencyHz: 14_074_000, radioModem: radioModem)
            XCTAssertEqual(bytes, "MD6;DT0;MD6;", "the same on either road")
        }
        let (driver, transport, _, _) = startedK3()
        driver.setMode(rawMode: "RTTY")
        transport.clearWritten()
        driver.setMode(rawMode: "DIGI")
        XCTAssertEqual(transport.writtenExcludingPolls, "MD6;DT0;MD6;", "FT8 after RTTY")
    }

    /// Fix 6 review, Minor 2: an `IF` too short to carry `d` says nothing
    /// of DATA A, so the doubt's words claim only what is true either way:
    /// the radio has not said the sub-mode RTTY asked for.
    func testTheDoubtNeverClaimsDataAWhenTheSubModeWasNotSaid() {
        let (driver, transport, _, _) = startedK3()
        driver.selectTextModem(false)
        inCW(transport)
        driver.setMode(rawMode: "RTTY")
        transport.clearWritten()
        let shortIF = String(ifReply(mode: "6").prefix(33)) + ";"
        driver.pollNow()
        transport.inject(shortIF)
        XCTAssertEqual(transport.writtenExcludingPolls, "K31;")
        let asked = driver.rttyUnreadyReason ?? ""
        XCTAssertEqual(asked, ElecraftK3Driver.subModeAskedAgainReason(.afskA))
        driver.pollNow()
        transport.inject(shortIF)
        driver.pollNow()
        transport.inject(shortIF)
        let unsaid = driver.rttyUnreadyReason ?? ""
        XCTAssertEqual(unsaid, ElecraftK3Driver.subModeStillUnsaidReason(.afskA))
        for words in [asked, unsaid] {
            XCTAssertFalse(words.contains("reads DATA A"), words)
            XCTAssertTrue(words.hasPrefix("The K3 has not said it is in AFSK A"), words)
        }
    }

    // MARK: Article 11 — nothing on connect

    func testConnectingTouchesNothingOfTheModem() {
        let driver = ElecraftK3Driver(after: { _, _ in })
        let transport = MockSerialTransport()
        driver.start(transport: transport)
        addTeardownBlock { driver.stop() }
        XCTAssertEqual(transport.allWritten, ElecraftProtocol.setupCommands)
        XCTAssertEqual(driver.pollString, ElecraftProtocol.pollCommands)
    }

    /// G5 `TT`: "TB must be used rather than TT if a P3 panadapter is
    /// attached between the computer and K3" — `TT1;` is never written.
    func testNothingIsPolledForTextUntilAsked() {
        let (driver, transport, _, _) = startedK3()
        put(transport)
        XCTAssertEqual(driver.pollString, ElecraftProtocol.pollCommands)
        driver.startTextReceive()
        XCTAssertEqual(driver.pollString, ElecraftProtocol.pollCommands + "TB;")
        XCTAssertEqual(transport.writtenExcludingPolls, "", "reading the decode writes nothing of its own")
        driver.stopTextReceive()
        XCTAssertEqual(driver.pollString, ElecraftProtocol.pollCommands)
        XCTAssertFalse(transport.allWritten.contains("TT"), transport.allWritten)
    }

    /// The buffer's `KY;` rides on the poll only while a message is out, so
    /// a K3 that never sends text never sees a `KY` at all
    /// (`K3ProtocolTests.testDriverNeverSendsKY`).
    func testTheBufferIsPolledOnlyWhileAMessageIsOut() {
        let (driver, transport, _, _) = startedK3()
        put(transport)
        driver.sendText("CQ", play: 1)
        XCTAssertEqual(driver.pollString, ElecraftProtocol.pollCommands + "KY;TB;TQ;")
        driver.stopText()
        XCTAssertEqual(driver.pollString, ElecraftProtocol.pollCommands)
    }

    // MARK: The relation

    /// FSK D "is identical to AFSK A, except that Direct modulation is used"
    /// and in AFSK A "The VFO displays the RTTY mark frequency" (D10).
    func testInFSKDTheModemStatesTheMarkIsTheDial() {
        let (driver, transport, _, _) = startedK3()
        put(transport, inData: "2")
        XCTAssertEqual(driver.textModemDialRelation, .markIsDial(audio: nil))
        XCTAssertNil(driver.textModemUnreadyReason)
    }

    func testInAFSKATheModemIsWithheldWithTheReason() {
        let (driver, transport, _, _) = startedK3()
        XCTAssertEqual(
            ElecraftK3Driver.textModemNeedsFSKDReason,
            "The radio's own modem sends RTTY in FSK D. Type RTTY in the call field to select it."
        )
        for subMode: Character in ["1", "0", "3"] {
            put(transport, inData: subMode)
            XCTAssertNil(driver.textModemDialRelation, "d = \(subMode)")
            XCTAssertEqual(driver.textModemUnreadyReason, ElecraftK3Driver.textModemNeedsFSKDReason, "d = \(subMode)")
        }
        inCW(transport)
        XCTAssertNil(driver.textModemDialRelation)
        XCTAssertEqual(driver.textModemUnreadyReason, ElecraftK3Driver.textModemNeedsFSKDReason)
        let short = String(ifReply(mode: "6").prefix(33)) + ";"
        transport.inject(short)
        XCTAssertNil(driver.textModemDialRelation, "a sub-mode not read is not FSK D")
        XCTAssertNotNil(driver.textModemUnreadyReason)
    }

    /// The sub-mode decides, so the two roads never both state a relation;
    /// and in DATA, the one that is withheld says why.
    func testTheTwoRelationsAreNeverBothStated() {
        let (driver, transport, _, _) = startedK3()
        for mode: Character in ["1", "2", "3", "4", "5", "6", "7", "9"] {
            for subMode: Character in ["0", "1", "2", "3"] {
                transport.inject(ifReply(mode: mode, subMode: subMode))
                let tones = driver.rttyDialRelation
                let modem = driver.textModemDialRelation
                XCTAssertFalse(tones != nil && modem != nil, "MD\(mode) DT\(subMode)")
                if mode == "6" || mode == "9" {
                    if tones == nil { XCTAssertNotNil(driver.rttyUnreadyReason, "MD\(mode) DT\(subMode)") }
                    if modem == nil { XCTAssertNotNil(driver.textModemUnreadyReason, "MD\(mode) DT\(subMode)") }
                }
            }
        }
    }

    /// G5 `MD`: "9 (DATA-REV)", and "The norm/rev conditions … are handled
    /// in two pairs at present: … AFSK A/FSK D". FSK D in DATA-REV sends
    /// turned over; it is refused, with words saying what to change.
    func testDataRevIsNotTheModemsModeAndNothingIsSent() {
        let (driver, transport, _, heard) = startedK3()
        transport.inject(ifReply(mode: "9", subMode: "2"))
        transport.clearWritten()
        XCTAssertNil(driver.textModemDialRelation)
        XCTAssertEqual(driver.textModemUnreadyReason, ElecraftK3Driver.textModemDataReverseReason)
        XCTAssertTrue(ElecraftK3Driver.textModemDataReverseReason.contains("DATA REV"))
        XCTAssertTrue(ElecraftK3Driver.textModemDataReverseReason.contains("Type RTTY"))
        driver.sendText("CQ TEST", play: 50)
        XCTAssertFalse(transport.allWritten.contains("KY"), transport.allWritten)
        guard case .failed(let words) = heard.events.last?.event else { return XCTFail("\(heard.events)") }
        XCTAssertTrue(words.contains("DATA REV"), words)
    }

    // MARK: Receiving

    /// G5 `TB`: "After the K3 responds to a TB command, it clears the RX
    /// count to zero" — the first reply after the pane asks holds what was
    /// decoded before, and is dropped; each time the pane comes back.
    func testReceivedTextIsDelivered() {
        let (driver, transport, _, heard) = startedK3()
        put(transport)
        driver.startTextReceive()
        transport.inject("TB005OLD X;")
        XCTAssertEqual(heard.text, [])
        transport.inject("TB005CQ RU;")
        transport.inject("TB000;")
        XCTAssertEqual(heard.text, ["CQ RU"])
        driver.stopTextReceive()
        driver.startTextReceive()
        transport.inject("TB003AGO;")
        transport.inject("TB003NOW;")
        XCTAssertEqual(heard.text, ["CQ RU", "NOW"])
    }

    /// G5 `TB`: "semicolons … can appear in the text string", so the reply is
    /// cut by its count; one split across reads still arrives whole.
    func testATruncatedTextReplyIsSurvived() {
        let (driver, transport, _, heard) = startedK3()
        put(transport)
        driver.startTextReceive()
        transport.inject("TB000;")
        transport.inject("TB005CQ")
        XCTAssertEqual(heard.text, [])
        transport.inject(" RU;" + ifReply(mode: "6"))
        XCTAssertEqual(heard.text, ["CQ RU"])
        XCTAssertEqual(driver.textModemDialRelation, .markIsDial(audio: nil), "the IF after it still reads")
    }

    /// Whether `TB` returns this station's own text while it sends is open
    /// (k3_rtty.md); nothing read while keyed is taken as heard.
    func testTextReadWhileTransmittingIsNotTakenAsReceived() {
        let (driver, transport, _, heard) = startedK3()
        put(transport)
        driver.startTextReceive()
        transport.inject("TB000;")
        transport.inject(ifReply(mode: "6", transmitting: true))
        transport.inject("TB003ABC;")
        XCTAssertEqual(heard.text, [])
        transport.inject(ifReply(mode: "6"))
        transport.inject("TB002DE;")
        XCTAssertEqual(heard.text, ["DE"])

        driver.sendText("CQ KE5CW", play: 2)
        release(transport)
        transport.inject("TB803CQ ;")
        XCTAssertEqual(heard.text, ["DE"], "nothing read while a message of ours is out")
    }

    /// In CW, `TB` is the CW decode; in AFSK A the app's modem hears — so
    /// neither is the radio's RTTY.
    func testTextOutsideFSKDIsNotTakenAsRTTY() {
        let (driver, transport, _, heard) = startedK3()
        inCW(transport)
        driver.startTextReceive()
        transport.inject("TB000;")
        transport.inject("TB003ABC;")
        XCTAssertEqual(heard.text, [])
        put(transport, inData: "1")
        transport.inject("TB003DEF;")
        XCTAssertEqual(heard.text, [])
        put(transport)
        transport.inject("TB003GHI;")
        XCTAssertEqual(heard.text, ["GHI"])
    }

    /// The KX review's Important 1, not repeated: a message ended by Esc,
    /// by its bound, or by the radio leaving the mode while the last `TQ`
    /// read keyed must not leave the decode silent.
    func testTextIsDeliveredAgainAfterEsc() {
        let (driver, transport, later, heard) = startedK3()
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

    /// G5 `KY`: "[text] is 0 to 24 characters"; "KYn; where n is 0 (CW text
    /// buffer not full) or 1 (buffer full)". Each packet with more behind it
    /// asks the mode, then the room.
    func testAMessageGoesOutInPacketsOfTwentyFourAsTheBufferDrains() {
        let (driver, transport, _, _) = startedK3()
        put(transport)
        driver.sendText(sixtyCharacters, play: 3)
        XCTAssertEqual(transport.writtenExcludingPolls, "IF;KY;", "nothing goes on an old reading")
        release(transport)
        XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 1)
        XCTAssertTrue(transport.writtenExcludingPolls.hasSuffix("IF;KY;"), transport.writtenExcludingPolls)
        transport.inject(ifReply(mode: "6"))
        transport.inject("KY1;")
        XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 1, "a full buffer waits")
        // The poll, as the radio answers it: IF, KS, IC, then KY.
        driver.pollNow()
        transport.inject(ifReply(mode: "6"))
        transport.inject("KS020;")
        transport.inject("KY0;")
        XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 2)
        release(transport)
        let all = packets(transport.writtenExcludingPolls)
        XCTAssertEqual(all.count, 3)
        XCTAssertTrue(all.allSatisfy { $0.count <= 24 }, "\(all)")
        XCTAssertEqual(all.joined(), sixtyCharacters)
        XCTAssertFalse(transport.writtenExcludingPolls.hasSuffix("KY;"), "nothing waits behind the last packet")
    }

    /// The KX review's Important 4, not repeated: each packet — the first
    /// among them — waits for an `IF` newer than the packet before it, and
    /// goes only if that `IF` says FSK D.
    func testEachPacketWaitsForAModeReadNewerThanTheLast() {
        let (driver, transport, _, heard) = startedK3()
        put(transport)
        driver.sendText(sixtyCharacters, play: 40)
        transport.inject("KY0;")
        XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 0, "room alone is not a mode read")
        driver.pollNow()                                    // the IF before that room was lost: the next poll
        release(transport)
        XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 1)
        transport.inject("KY0;")
        XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 1, "a stale room releases nothing")
        // The operator turns VFO B to AFSK A: the next poll's answers say so.
        driver.pollNow()
        transport.inject(ifReply(mode: "6", subMode: "1"))
        transport.inject("KY0;")
        XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 1, transport.writtenExcludingPolls)
        XCTAssertTrue(transport.writtenExcludingPolls.hasSuffix("RX;"), transport.writtenExcludingPolls)
        guard case .failed(let words) = heard.events.last?.event else { return XCTFail("\(heard.events)") }
        XCTAssertTrue(words.contains("FSK D"), words)
    }

    /// `KY` in CW is CW on the air ("CW or CW-to-DATA Keying from Text",
    /// G5), and in AFSK A it is not this road: no packet outside FSK D.
    func testTextIsRefusedOutsideTheModemsModeAndNoKYIsWritten() {
        let (driver, transport, _, heard) = startedK3()
        inCW(transport)
        driver.sendText("CQ TEST", play: 4)
        put(transport, inData: "1")
        driver.sendText("CQ TEST", play: 5)
        put(transport, inData: "0")
        driver.sendText("CQ TEST", play: 6)
        transport.inject(String(ifReply(mode: "6").prefix(33)) + ";")
        driver.sendText("CQ TEST", play: 7)
        XCTAssertFalse(transport.allWritten.contains("KY"), transport.allWritten)
        XCTAssertEqual(heard.events.map(\.play), [4, 5, 6, 7])
        for (_, event) in heard.events {
            guard case .failed(let words) = event else { return XCTFail("\(event)") }
            XCTAssertFalse(words.isEmpty)
        }
    }

    /// The operator taps MODE mid-message: what is still queued here would
    /// go out as CW. It is dropped, the radio is told to receive, and the
    /// send says why — the same for DATA-REV. What the radio already holds
    /// is open (k3_rtty.md, question 13).
    ///
    /// Only `RX;`, never the terminate `KY ^D;` Esc writes: the radio has
    /// left FSK D, and the driver writes `KY` only while the radio reports
    /// FSK D. G5 calls `KY` "CW or CW-to-DATA Keying from Text" and says of
    /// `^D` only "Quickly terminates transmission; use with CW-to-DATA" —
    /// nothing of what a `KY` packet holding it does in CW mode, where `KY`
    /// text is keyed as CW. `RX;` "Terminates transmit in all modes" (G5).
    func testLeavingTheModeMidMessageDropsTheRestAndWritesNoKY() {
        for (mode, subMode, word) in [("3", "0", "FSK D"), ("9", "2", "DATA REV"), ("6", "1", "FSK D")] {
            let (driver, transport, _, heard) = startedK3()
            put(transport)
            driver.sendText(sixtyCharacters, play: 6)
            release(transport)
            transport.inject("TQ1;")
            let beforeLeaving = transport.writtenExcludingPolls
            transport.inject(ifReply(mode: Character(mode), subMode: Character(subMode)))
            transport.inject("KS020;")
            transport.inject("KY0;")
            transport.inject("KY0;")
            XCTAssertEqual(packets(transport.writtenExcludingPolls).count, 1, "MD\(mode)")
            XCTAssertEqual(String(transport.writtenExcludingPolls.dropFirst(beforeLeaving.count)), "RX;",
                           "MD\(mode): RX; alone")
            XCTAssertFalse(transport.allWritten.contains("\u{04}"), "MD\(mode): no terminate in a KY")
            XCTAssertEqual(heard.events.map(\.play), [6, 6], "MD\(mode)")
            guard case .failed(let words) = heard.events.last?.event else { return XCTFail("\(heard.events)") }
            XCTAssertTrue(words.contains(word), words)
            // What the app did, not what the radio sent: what it holds is open.
            XCTAssertTrue(words.hasSuffix("nothing more was handed to it."), words)
        }
    }

    /// G5 `TX`: "Applies to all modes except direct data, i.e. FSK-D and
    /// PSK-D … the TX command is ignored in these modes."
    func testTXIsNeverWrittenForText() {
        let (driver, transport, later, _) = startedK3()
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
        let (driver, transport, _, heard) = startedK3()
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
        let (driver, transport, _, heard) = startedK3()
        put(transport)
        driver.sendText("CQ KE5CW", play: 12)
        release(transport)
        transport.inject("TB300;")
        XCTAssertEqual(heard.events.map(\.event), [.started])
    }

    func testAPollAnsweredBeforeTheTextDoesNotEndTheMessage() {
        let (driver, transport, _, heard) = startedK3()
        put(transport)
        driver.sendText("CQ KE5CW", play: 13)
        release(transport)
        transport.inject("TB000;")
        transport.inject("TQ0;")
        XCTAssertEqual(heard.events.count, 0, "\(heard.events)")
        transport.inject("TQ1;")
        transport.inject("TQ0;")
        XCTAssertEqual(heard.events.map(\.event), [.started])
        driver.pollNow()
        transport.inject("TB000;")
        transport.inject("TQ0;")
        XCTAssertEqual(heard.events.map(\.event), [.started, .finished])
    }

    /// D10: "Whenever you pause, the K3 will remain in a data idle state for
    /// about 4 seconds before dropping" — the buffer is empty, the radio is
    /// still keyed, and that is not the end.
    func testACountOfZeroWhileStillKeyedIsNotTheEnd() {
        let (driver, transport, _, heard) = startedK3()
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

    func testAnEmptyBufferWithPacketsStillHereIsNotTheEnd() {
        let (driver, transport, _, heard) = startedK3()
        put(transport)
        driver.sendText(sixtyCharacters, play: 15)
        release(transport)
        transport.inject("TQ1;")
        transport.inject("TB000;")
        transport.inject("TQ0;")
        XCTAssertEqual(heard.events.map(\.event), [.started])
    }

    func testAMessageThatNeverStartsFailsAndUnkeys() {
        let (driver, transport, later, heard) = startedK3()
        put(transport)
        driver.sendText("CQ KE5CW", play: 16)
        release(transport)
        XCTAssertTrue(later.delays.contains(ElecraftK3Driver.textStartDeadline), "\(later.delays)")
        later.run(delay: ElecraftK3Driver.textStartDeadline)
        XCTAssertTrue(transport.writtenExcludingPolls.hasSuffix("RX;"), transport.writtenExcludingPolls)
        XCTAssertEqual(heard.events.map(\.play), [16])
        XCTAssertEqual(heard.events.last?.event, .failed("The radio took the text and did not transmit."))
    }

    func testAMessageTheRadioNeverConfirmsFailsWithNothingSent() {
        let (driver, transport, later, heard) = startedK3()
        put(transport)
        driver.sendText("CQ KE5CW", play: 17)
        later.run(delay: ElecraftK3Driver.textStartDeadline)
        XCTAssertEqual(packets(transport.allWritten), [])
        guard case .failed(let words) = heard.events.last?.event else { return XCTFail("\(heard.events)") }
        XCTAssertTrue(words.contains("nothing was sent"), words)
        release(transport)
        XCTAssertEqual(packets(transport.allWritten), [], "a late room after the end releases nothing")
    }

    func testAStartedMessageIsNotFailedByTheStartDeadline() {
        let (driver, transport, later, heard) = startedK3()
        put(transport)
        driver.sendText("CQ KE5CW", play: 17)
        release(transport)
        transport.inject("TQ1;")
        transport.clearWritten()
        later.run(delay: ElecraftK3Driver.textStartDeadline)
        XCTAssertEqual(transport.writtenExcludingPolls, "")
        XCTAssertEqual(heard.events.map(\.event), [.started])
    }

    /// Review K2: "never started" is four polls of the first packet, not of
    /// the key. A first packet handed over late — the radio's room slow to
    /// come — is not failed by a deadline armed before it went; the one
    /// armed when it went still fails a radio that never keys.
    func testTheStartDeadlineRunsFromTheFirstPacket() {
        let (driver, transport, later, heard) = startedK3()
        put(transport)
        driver.sendText("CQ KE5CW", play: 18)
        let armedAtTheKey = 0..<later.count
        release(transport)
        XCTAssertEqual(packets(transport.allWritten), ["CQ KE5CW"])
        let afterThePacket = transport.writtenExcludingPolls
        later.run(delay: ElecraftK3Driver.textStartDeadline, in: armedAtTheKey)
        XCTAssertEqual(heard.events.map(\.event), [], "the packet went after that deadline was armed")
        XCTAssertEqual(transport.writtenExcludingPolls, afterThePacket, "and nothing was written")
        let armedAtThePacket = armedAtTheKey.upperBound..<later.count
        later.run(delay: ElecraftK3Driver.textStartDeadline, in: armedAtThePacket)
        XCTAssertEqual(heard.events.map(\.play), [18])
        XCTAssertEqual(heard.events.last?.event, .failed("The radio took the text and did not transmit."))
        XCTAssertTrue(transport.writtenExcludingPolls.hasSuffix("RX;"), transport.writtenExcludingPolls)
    }

    /// Review K2: before the first packet the reason says what the radio
    /// did say. In FSK D with its buffer full (a stopped message's text
    /// still in it, say) it is the buffer, not the mode; in FSK D with no
    /// room said, that; with no fresh mode read at all, the mode.
    func testANeverStartedMessageSaysWhatTheRadioSaid() {
        for (replies, reason) in [
            ([ifReply(mode: "6"), "KY1;"], "The radio's text buffer stayed full; nothing was sent."),
            ([ifReply(mode: "6")], "The radio was in FSK D but did not say it had room for the text; nothing was sent."),
            ([], "The radio did not confirm it was in FSK D; nothing was sent."),
        ] {
            let (driver, transport, later, heard) = startedK3()
            put(transport)
            driver.sendText("CQ KE5CW", play: 19)
            replies.forEach { transport.inject($0) }
            later.run(delay: ElecraftK3Driver.textStartDeadline)
            XCTAssertEqual(packets(transport.allWritten), [], reason)
            XCTAssertEqual(heard.events.map(\.event), [.failed(reason)])
        }
    }

    /// The KX review's Important 2, not repeated: the larger of the code's
    /// own time — shifts counted — and the keyer's time at the reported
    /// speed, since G5 calls `KY` "CW-to-DATA" and which the radio keeps is
    /// open; an unknown speed is the slowest `KS` takes ("008-050", G5).
    func testTheBoundAllowsForShiftsAndTheKeyerSpeed() {
        let margin = ElecraftK3Driver.textEndMargin
        let shifted = "KE5CW 599 TX"
        let codes = Baudot.encode(shifted).count
        XCTAssertGreaterThan(codes, shifted.count)
        XCTAssertGreaterThanOrEqual(ElecraftK3Driver.textBound(remaining: shifted, wpm: 50),
                                    Double(codes) * 7.5 / 45.45 + margin)
        let cwSeconds = KeyerTiming.totalDurationMs(text: sixtyCharacters, wpm: 20) / 1000
        XCTAssertEqual(ElecraftK3Driver.textBound(remaining: sixtyCharacters, wpm: 20), cwSeconds + margin,
                       accuracy: 0.000_1)
        XCTAssertEqual(ElecraftK3Driver.textBound(remaining: sixtyCharacters, wpm: nil),
                       ElecraftK3Driver.textBound(remaining: sixtyCharacters, wpm: 8))
        XCTAssertGreaterThan(margin, 4, "covers the K3's 4-second data idle (D10)")
    }

    /// Armed again from now each time the message is seen to move; an
    /// earlier arming ends nothing.
    func testTheBoundIsArmedAgainAsTheMessageProgresses() {
        let (driver, transport, later, heard) = startedK3()
        put(transport)
        transport.inject("KS020;")
        driver.sendText(sixtyCharacters, play: 18)
        XCTAssertEqual(later.delays.last ?? 0,
                       ElecraftK3Driver.textBound(remaining: sixtyCharacters, wpm: 20), accuracy: 0.000_1)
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

    /// The radio's answers to the poll while a message is out,
    /// `IF;KS;IC;KY;TB;TQ;`, in its order (no `IC`: its reply is binary,
    /// and nothing here reads it).
    private func answerPoll(_ transport: MockSerialTransport, room: Bool = true, tb: String, tq: String) {
        transport.inject(ifReply(mode: "6"))
        transport.inject("KS012;")
        transport.inject(room ? "KY0;" : "KY1;")
        transport.inject(tb)
        transport.inject(tq)
    }

    /// Wire order, keyer speed 12, 59 characters (the review's case, on
    /// the K3's copy of the KX machinery): packet 2's tail says the buffer
    /// is full; a poll written after packet 2 then finds room and its `KY0;`
    /// hands over the last packet. That poll's `TB800;` (eight to send) was
    /// answered before the last packet reached the radio, so it says
    /// nothing of it: the bound still covers the eight and the packet after
    /// them. Only a `TB` asked after the packet may lower it.
    func testATBAnsweredBeforeTheLastPacketNeverShortensTheBound() {
        let (driver, transport, later, _) = startedK3()
        put(transport)
        transport.inject("KS012;")
        driver.sendText(sixtyCharacters, play: 30)
        release(transport)                                  // packet 1, then IF;KY;
        transport.inject("TQ1;")
        release(transport)                                  // packet 2, then IF;KY;
        driver.pollNow()                                    // asked after packet 2
        transport.inject(ifReply(mode: "6"))                // packet 2's tail: full
        transport.inject("KY1;")
        XCTAssertEqual(packets(transport.allWritten).count, 2)
        transport.inject(ifReply(mode: "6"))                // the poll: room, the last packet goes…
        transport.inject("KS012;")
        transport.inject("KY0;")
        let sent = packets(transport.allWritten)
        XCTAssertEqual(sent.count, 3)
        transport.inject("TB800;")                          // …and then its TB, asked before it
        transport.inject("TQ1;")
        let held = String(sixtyCharacters.suffix(8 + (sent.last?.count ?? 0)))
        let needed = ElecraftK3Driver.textBound(remaining: held, wpm: 12)
        XCTAssertGreaterThanOrEqual(later.delays.last ?? 0, needed,
                                    "a TB asked before the last packet cannot shorten the bound below the packet")

        driver.pollNow()                                    // asked after the last packet
        answerPoll(transport, tb: "TB900;", tq: "TQ1;")
        XCTAssertGreaterThanOrEqual(later.delays.last ?? 0, needed, "nine or more is not news")

        driver.pollNow()
        answerPoll(transport, tb: "TB500;", tq: "TQ1;")
        XCTAssertEqual(later.delays.last ?? 0,
                       ElecraftK3Driver.textBound(remaining: String(sixtyCharacters.suffix(5)), wpm: 12),
                       accuracy: 0.000_1, "a TB asked after the last packet is progress")
    }

    /// The same order, with the radio dropped between packets: the poll's
    /// `TB000;` and `TQ0;` were answered before the last packet reached the
    /// radio, so they cannot end the message while that packet is in it.
    /// The `TB000;` and `TQ0;` of a poll asked after it do.
    func testAnEndReadBeforeTheLastPacketDoesNotEndTheMessage() {
        let (driver, transport, _, heard) = startedK3()
        put(transport)
        transport.inject("KS012;")
        driver.sendText(sixtyCharacters, play: 31)
        release(transport)
        transport.inject("TQ1;")
        release(transport)
        driver.pollNow()
        transport.inject(ifReply(mode: "6"))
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
    /// answered after packet 2 went; its `IF` and `KY0;` say nothing of the
    /// mode or the room after packet 2, so they release nothing. Packet 2's
    /// own tail does.
    func testAPollAskedBeforeAPacketReleasesNothingAfterIt() {
        let (driver, transport, _, _) = startedK3()
        put(transport)
        driver.sendText(sixtyCharacters, play: 32)
        release(transport)                                  // packet 1, then IF;KY;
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
        let (driver, transport, _, _) = startedK3()
        put(transport)
        driver.sendText(sixtyCharacters, play: 33)
        release(transport)                                  // packet 1, then IF;KY;
        transport.inject(ifReply(mode: "6"))                // its tail: FSK D, full
        transport.inject("KY1;")
        transport.inject("KY0;")                            // no KY owed
        XCTAssertEqual(packets(transport.allWritten).count, 1, "a room nothing asked for releases nothing")
        driver.pollNow()
        transport.inject(ifReply(mode: "6"))
        transport.inject("KS012;")
        transport.inject("KY0;")
        XCTAssertEqual(packets(transport.allWritten).count, 2)
    }

    /// Ended by the bound with the radio's own terminate — "^D (EOT, ASCII
    /// 04) Quickly terminates transmission; use with CW-to-DATA" — and `RX;`,
    /// "Terminates transmit in all modes" (G5).
    func testAMessageThatNeverLeavesTransmitIsTerminatedAndFails() {
        let (driver, transport, later, heard) = startedK3()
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
        let (driver, transport, later, heard) = startedK3()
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

    /// One terminal event, whatever ends it; a timer of an earlier message
    /// never ends a later one, even under the same number.
    func testAMessageEndsOnceAndItsTimersNeverEndTheNext() {
        let (driver, transport, later, heard) = startedK3()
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
        let (driver, transport, later, heard) = startedK3()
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

    func testAPlayArrivingWhileOneIsOnTheAirIsRefusedUnderItsOwnNumber() {
        let (driver, transport, _, heard) = startedK3()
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

    /// G5 `KY` maps `( + = % * !` to prosigns and gives `< > @` and `^D`
    /// meanings of their own; which characters `KY` sends in RTTY is open.
    /// Only letters, figures, the space and five marks both CW and Baudot
    /// carry are handed over.
    func testTheModemIsHandedOnlyCharactersItCertainlySends() {
        let (driver, transport, _, _) = startedK3()
        XCTAssertEqual(driver.textModemUnsendable(in: "cq de ke5cw/p 5nn? 1.5, -"), [])
        XCTAssertEqual(driver.textModemUnsendable(in: "CQ! #1 (TEST) ;@<>"), ["!", "#", "(", ")", ";", "@", "<", ">"])
        put(transport)
        driver.sendText("CQ! #TEST", play: 23)
        release(transport)
        XCTAssertEqual(packets(transport.writtenExcludingPolls), ["CQ TEST"])
    }

    /// The keyer speed is sent at once, mid-message too: the blank `KY` form
    /// is used, never `KYW`, which would delay "any following host commands
    /// … e.g., KS (keyer speed)" (G5).
    func testThePacketsNeverHoldBackTheKeyerSpeed() {
        let (driver, transport, _, _) = startedK3()
        put(transport)
        driver.sendText(sixtyCharacters, play: 24)
        release(transport)
        driver.setKeyerSpeed(wpm: 30)
        XCTAssertTrue(transport.writtenExcludingPolls.hasSuffix("KS030;"), transport.writtenExcludingPolls)
        XCTAssertFalse(transport.allWritten.contains("KYW"), transport.allWritten)
    }
}
