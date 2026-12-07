import XCTest
@testable import QSOPartyLogger

/// The decode list's contact line (`DigitalProgress`): what WSJT-X's own
/// reports — its Status, the decodes addressed to this station, the contacts
/// it logs — say about the contact in progress. The message shapes are
/// WSJT-X's `genStdMsgs`
/// (`docs/research/wsjtx/wsjtx_3_0_2_logging_and_status_excerpts.txt`).
final class DigitalProgressTests: XCTestCase {

    private func status(dxCall: String = "", txEnabled: Bool = false, transmitting: Bool = false,
                        txMessage: String = "", watchdog: Bool = false) -> WSJTXStatus {
        WSJTXStatus(id: "WSJT-X", dialFrequencyHz: 14_074_000, mode: "FT8", dxCall: dxCall,
                    report: "", txMode: "FT8", txEnabled: txEnabled, transmitting: transmitting,
                    decoding: false, rxDF: 1500, txDF: 1500, deCall: "KE5CW", deGrid: "EM10",
                    dxGrid: "", txWatchdog: watchdog, subMode: "", fastMode: false,
                    specialOperationMode: 0, frequencyTolerance: 0, trPeriod: 15,
                    configurationName: "Default", txMessage: txMessage)
    }

    private func decode(_ message: String, timeMs: UInt32 = 67_935_000) -> WSJTXDecode {
        WSJTXDecode(id: "WSJT-X", isNew: true, timeMs: timeMs, snr: -9, deltaTime: 0.1,
                    deltaFrequency: 1250, mode: "~", message: message, lowConfidence: false, offAir: false)
    }

    private func line(_ status: WSJTXStatus?, heard: [DigitalProgress.Heard] = [],
                      logged: DigitalProgress.Logged? = nil) -> DigitalProgress.Line? {
        DigitalProgress.line(status: status, heard: heard, logged: logged)
    }

    // MARK: The message WSJT-X is sending

    func testTheStandardMessagesAreNamed() {
        XCTAssertEqual(DigitalProgress.step(of: ""), .none)
        XCTAssertEqual(DigitalProgress.step(of: "   "), .none)
        XCTAssertEqual(DigitalProgress.step(of: "TUNE"), .tune)
        XCTAssertEqual(DigitalProgress.step(of: "CQ KE5CW EM10"), .cq)
        XCTAssertEqual(DigitalProgress.step(of: "CQ POTA KE5CW EM10"), .cq)
        XCTAssertEqual(DigitalProgress.step(of: "QRZ KE5CW"), .cq)
        XCTAssertEqual(DigitalProgress.step(of: "K1ABC KE5CW EM10"), .call("K1ABC"))
        XCTAssertEqual(DigitalProgress.step(of: "K1ABC KE5CW -12"), .report("K1ABC"))
        XCTAssertEqual(DigitalProgress.step(of: "K1ABC KE5CW +05"), .report("K1ABC"))
        XCTAssertEqual(DigitalProgress.step(of: "K1ABC KE5CW R-12"), .rogerReport("K1ABC"))
        XCTAssertEqual(DigitalProgress.step(of: "K1ABC KE5CW R+00"), .rogerReport("K1ABC"))
        XCTAssertEqual(DigitalProgress.step(of: "K1ABC KE5CW RR73"), .rogers("K1ABC"))
        XCTAssertEqual(DigitalProgress.step(of: "K1ABC KE5CW RRR"), .rogers("K1ABC"))
        XCTAssertEqual(DigitalProgress.step(of: "K1ABC KE5CW 73"), .signoff("K1ABC"))
        XCTAssertEqual(DigitalProgress.step(of: " k1abc  ke5cw 73  "), .signoff("K1ABC"))
    }

    /// A hashed call comes in angle brackets, on either side.
    func testAngleBracketsAreNotPartOfACall() {
        XCTAssertEqual(DigitalProgress.step(of: "<PJ4/K1ABC> KE5CW -12"), .report("PJ4/K1ABC"))
        XCTAssertEqual(DigitalProgress.step(of: "K1ABC <KE5CW/P> RR73"), .rogers("K1ABC"))
        XCTAssertEqual(DigitalProgress.step(of: "<PJ4/K1ABC> KE5CW"), .call("PJ4/K1ABC"))
        XCTAssertEqual(DigitalProgress.step(of: "PJ4/K1ABC 73"), .signoff("PJ4/K1ABC"))
    }

    /// A contest exchange or free text is sent, never named: nothing is
    /// guessed about a message `genStdMsgs` does not make for a plain contact.
    func testAnythingElseIsLeftUnnamed() {
        XCTAssertEqual(DigitalProgress.step(of: "K1ABC KE5CW R 1A STX"), .other("K1ABC"))
        XCTAssertEqual(DigitalProgress.step(of: "K1ABC KE5CW 579 TX"), .other("K1ABC"))
        XCTAssertEqual(DigitalProgress.step(of: "K1ABC KE5CW R EM10"), .other("K1ABC"))
        XCTAssertEqual(DigitalProgress.step(of: "K1ABC TNX 73"), .other("K1ABC"))
        XCTAssertEqual(DigitalProgress.step(of: "K1ABC KE5CW -1"), .other("K1ABC"))
        XCTAssertEqual(DigitalProgress.step(of: "TNX FER QSO GL"), .other(nil))
        XCTAssertEqual(DigitalProgress.step(of: "73"), .other(nil))
    }

    // MARK: What was said to this station

    func testADecodeAddressedToThisStationNamesItsSender() {
        XCTAssertEqual(DigitalProgress.heard(decode("KE5CW K1ABC -09"), myCall: "ke5cw "),
                       DigitalProgress.Heard(from: "K1ABC", timeMs: 67_935_000, message: "KE5CW K1ABC -09"))
        XCTAssertEqual(DigitalProgress.heard(decode("<KE5CW> PJ4/K1ABC RR73"), myCall: "KE5CW")?.from,
                       "PJ4/K1ABC")
        XCTAssertEqual(DigitalProgress.heard(decode("KE5CW K1ABC FN42"), myCall: "KE5CW/P")?.from, "K1ABC",
                       "a compound call is answered by its base call")
    }

    func testOtherTrafficIsNotAddressedToThisStation() {
        XCTAssertNil(DigitalProgress.heard(decode("CQ K1ABC FN42"), myCall: "KE5CW"))
        XCTAssertNil(DigitalProgress.heard(decode("W1AW K1ABC -09"), myCall: "KE5CW"))
        XCTAssertNil(DigitalProgress.heard(decode("K1ABC KE5CW -09"), myCall: "KE5CW"), "this station's own")
        XCTAssertNil(DigitalProgress.heard(decode("KE5CW"), myCall: "KE5CW"))
        XCTAssertNil(DigitalProgress.heard(decode("KE5CW TNX 73"), myCall: "KE5CW"), "no sender named")
        XCTAssertNil(DigitalProgress.heard(decode("KE5CW K1ABC -09"), myCall: ""))
        XCTAssertNil(DigitalProgress.heard(decode(""), myCall: "KE5CW"))
    }

    func testALongMessageIsCutToAStandardMessagesLength() {
        let long = "KE5CW K1ABC " + String(repeating: "X", count: 200)
        XCTAssertEqual(DigitalProgress.heard(decode(long), myCall: "KE5CW")?.message.count, 40)
    }

    // MARK: The line

    func testNothingIsSaidBeforeWSJTXReports() {
        XCTAssertNil(line(nil))
    }

    func testWithNothingGoingOnItSaysSo() {
        XCTAssertEqual(line(status()),
                       DigitalProgress.Line(text: "No contact in progress", tone: .idle))
    }

    func testTransmittingSaysWhatIsBeingSentAndToWhom() {
        XCTAssertEqual(
            line(status(dxCall: "K1ABC", txEnabled: true, transmitting: true, txMessage: "K1ABC KE5CW -12")),
            DigitalProgress.Line(text: "TRANSMITTING  ·  sending K1ABC a report  ·  K1ABC KE5CW -12",
                                 tone: .transmitting))
        XCTAssertEqual(
            line(status(txEnabled: true, transmitting: true, txMessage: "CQ KE5CW EM10"))?.text,
            "TRANSMITTING  ·  calling CQ  ·  CQ KE5CW EM10")
        XCTAssertEqual(line(status(transmitting: true, txMessage: "TUNE"))?.text, "TRANSMITTING  ·  tuning")
        XCTAssertEqual(line(status(transmitting: true))?.text, "TRANSMITTING")
        XCTAssertEqual(
            line(status(dxCall: "K1ABC", transmitting: true, txMessage: "K1ABC KE5CW R 1A STX"))?.text,
            "TRANSMITTING  ·  sending to K1ABC  ·  K1ABC KE5CW R 1A STX")
    }

    func testBetweenTransmissionsItSaysWhatWasSentAndWhatCameBack() {
        let sent = status(dxCall: "K1ABC", txEnabled: true, txMessage: "K1ABC KE5CW -12")
        XCTAssertEqual(line(sent),
                       DigitalProgress.Line(
                        text: "Receiving  ·  sent K1ABC a report  ·  no reply from K1ABC yet", tone: .receiving))
        let heard = [
            DigitalProgress.Heard(from: "K1ABC", timeMs: 67_920_000, message: "KE5CW K1ABC FN42"),
            DigitalProgress.Heard(from: "W1AW", timeMs: 67_935_000, message: "KE5CW W1AW FN31"),
            DigitalProgress.Heard(from: "K1ABC", timeMs: 67_935_000, message: "KE5CW K1ABC R-09"),
        ]
        XCTAssertEqual(line(sent, heard: heard)?.text,
                       "Receiving  ·  sent K1ABC a report  ·  heard 1852:15: KE5CW K1ABC R-09",
                       "the DX call's newest message, not another caller's")
        XCTAssertEqual(
            line(status(dxCall: "K1ABC", txEnabled: true, txMessage: "K1ABC KE5CW R 1A STX"))?.text,
            "Receiving  ·  sent to K1ABC: K1ABC KE5CW R 1A STX  ·  no reply from K1ABC yet")
    }

    func testAfterACQItListensForACaller() {
        XCTAssertEqual(line(status(txEnabled: true, txMessage: "CQ KE5CW EM10"))?.text,
                       "Receiving  ·  called CQ — listening for a caller")
        XCTAssertEqual(line(status(txEnabled: true))?.text, "Receiving  ·  Tx enabled")
    }

    /// A station just chosen: the message last sent was to someone else (or a
    /// CQ), so nothing is claimed about what was sent to this one.
    func testAStationJustChosenIsNextNotAlreadyCalled() {
        XCTAssertEqual(
            line(status(dxCall: "K1ABC", txEnabled: true, txMessage: "CQ KE5CW EM10"))?.text,
            "Receiving  ·  K1ABC is next — Tx enabled")
        XCTAssertEqual(
            line(status(dxCall: "K1ABC", txEnabled: true, txMessage: "W1AW KE5CW 73"),
                 heard: [.init(from: "K1ABC", timeMs: 67_920_000, message: "KE5CW K1ABC FN42")])?.text,
            "Receiving  ·  K1ABC is next — Tx enabled  ·  heard 1852: KE5CW K1ABC FN42")
    }

    func testWithTxOffItSaysSoAndNamesTheDXCall() {
        XCTAssertEqual(line(status(dxCall: "K1ABC", txMessage: "K1ABC KE5CW -12")),
                       DigitalProgress.Line(text: "Tx off  ·  DX call K1ABC", tone: .idle))
        XCTAssertEqual(
            line(status(dxCall: "k1abc"),
                 heard: [.init(from: "K1ABC", timeMs: 67_920_000, message: "KE5CW K1ABC 73")])?.text,
            "Tx off  ·  DX call K1ABC  ·  heard 1852: KE5CW K1ABC 73")
    }

    func testALoggedContactIsSaidAndWhereItWent() {
        let done = status(dxCall: "K1ABC", txMessage: "K1ABC KE5CW 73")
        XCTAssertEqual(line(done, logged: .init(call: "K1ABC", inLog: true)),
                       DigitalProgress.Line(text: "K1ABC logged  ·  Tx off", tone: .logged))
        XCTAssertEqual(line(done, logged: .init(call: "K1ABC", inLog: false)),
                       DigitalProgress.Line(
                        text: "K1ABC logged by WSJT-X — not in a log here  ·  Tx off", tone: .warning))
        var sending = done
        sending.transmitting = true
        sending.txEnabled = true
        XCTAssertEqual(line(sending, logged: .init(call: "K1ABC", inLog: true)),
                       DigitalProgress.Line(
                        text: "TRANSMITTING  ·  sending K1ABC 73  ·  K1ABC KE5CW 73  ·  K1ABC logged",
                        tone: .transmitting))
    }

    func testTheWatchdogIsSaidBeforeAnythingElse() {
        XCTAssertEqual(
            line(status(dxCall: "K1ABC", txEnabled: true, txMessage: "K1ABC KE5CW -12", watchdog: true),
                 logged: .init(call: "K1ABC", inLog: true)),
            DigitalProgress.Line(text: "WSJT-X's Tx watchdog stopped the transmitter", tone: .warning))
    }

    // MARK: When the logged note goes

    func testTheLoggedNoteLastsUntilWSJTXMovesOn() {
        let note = DigitalProgress.Logged(call: "K1ABC", inLog: true)
        let sending73 = status(dxCall: "K1ABC", txEnabled: true, transmitting: true, txMessage: "K1ABC KE5CW 73")
        let after73 = status(dxCall: "K1ABC", txMessage: "K1ABC KE5CW 73")
        let cq = status(txEnabled: true, transmitting: true, txMessage: "CQ KE5CW EM10")
        XCTAssertFalse(DigitalProgress.endsLoggedNote(note, from: sending73, to: sending73))
        XCTAssertFalse(DigitalProgress.endsLoggedNote(note, from: sending73, to: after73))
        XCTAssertFalse(DigitalProgress.endsLoggedNote(note, from: after73, to: sending73), "a second 73")
        XCTAssertFalse(DigitalProgress.endsLoggedNote(note, from: after73, to: status()), "the DX call cleared")
        XCTAssertTrue(DigitalProgress.endsLoggedNote(note, from: after73, to: cq), "the next CQ")
        XCTAssertTrue(DigitalProgress.endsLoggedNote(note, from: nil, to: cq))
        XCTAssertTrue(DigitalProgress.endsLoggedNote(note, from: after73, to: status(dxCall: "W1AW")),
                      "another station chosen")
        XCTAssertTrue(DigitalProgress.endsLoggedNote(
            note, from: sending73,
            to: status(txEnabled: true, transmitting: true, txMessage: "TUNE")), "a new message, not to them")
    }

    /// Logged from WSJT-X's Log QSO window while a CQ is already going out:
    /// the note outlasts that transmission and goes with the next one.
    func testANoteMadeDuringATransmissionOutlastsIt() {
        let note = DigitalProgress.Logged(call: "K1ABC", inLog: true)
        let cq = status(txEnabled: true, transmitting: true, txMessage: "CQ KE5CW EM10")
        let listening = status(txEnabled: true, txMessage: "CQ KE5CW EM10")
        XCTAssertFalse(DigitalProgress.endsLoggedNote(note, from: cq, to: cq))
        XCTAssertFalse(DigitalProgress.endsLoggedNote(note, from: cq, to: listening))
        XCTAssertTrue(DigitalProgress.endsLoggedNote(note, from: listening, to: cq))
    }

    func testTheTimeIsPrintedAsTheListPrintsIt() {
        XCTAssertEqual(DigitalProgress.utc(67_920_000), "1852")
        XCTAssertEqual(DigitalProgress.utc(67_935_000), "1852:15")
        XCTAssertEqual(DigitalProgress.utc(0), "0000")
        XCTAssertEqual(DigitalProgress.utc(.max), DigitalProgress.utc(UInt32.max % 86_400_000 / 1000 * 1000))
    }
}
