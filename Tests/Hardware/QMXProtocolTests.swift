import XCTest
@testable import QSOPartyLogger

/// QRP Labs QMX+ / QMX CAT protocol. Byte strings quoted from the **QMX CAT
/// programming manual, firmware 1_04_004** (23-Jul-2026) unless a test says
/// otherwise; the `KY` buffer arithmetic and the DTR keying story come from the
/// **QMX operating manual, firmware 1_04_004** (Article 12).
///
/// `MockSerialTransport` is shared with `K3ProtocolTests`.
final class QMXProtocolTests: XCTestCase {

    /// Build a spec-exact IF response from the CAT manual's field list:
    /// 11-digit frequency, five spaces, ±4-digit RIT, RIT, XIT, memory bank,
    /// 2-digit memory channel, TX, mode, receive VFO, scan, split, tone, tone
    /// number, one trailing space.
    func ifResponse(freqHz: Int, tx: Bool = false, modeDigit: Character = "3") -> String {
        String(format: "IF%011d", freqHz)   // [0-12]
            + "     "                        // [13-17] 5 spaces
            + "+0000"                        // [18-22] RIT sign+offset
            + "0"                            // [23] RIT off
            + "0"                            // [24] XIT — always 0 on a QMX
            + "0"                            // [25] memory bank — always 0
            + "00"                           // [26-27] memory channel — always 00
            + (tx ? "1" : "0")               // [28] transceiver status
            + String(modeDigit)              // [29] operating mode
            + "0"                            // [30] receive VFO A
            + "0"                            // [31] scan — always 0
            + "0"                            // [32] split
            + "0"                            // [33] tone — always 0
            + "0"                            // [34] tone number — always 0
            + " ;"                           // [35-36]
    }

    func testIFResponseLength() {
        XCTAssertEqual(
            ifResponse(freqHz: 14_042_000).count, 37,
            "the manual's IF field list totals 37 characters including the terminator"
        )
    }

    // MARK: IF

    func testParseIF() throws {
        let state = try XCTUnwrap(QRPLabsQMXDriver.parseIF(ifResponse(freqHz: 14_042_000)))
        XCTAssertEqual(state.frequencyHz, 14_042_000)
        XCTAssertEqual(state.frequencyKHz, 14042)
        XCTAssertEqual(state.rawMode, "CW")
        XCTAssertEqual(state.band, .m20)
        XCTAssertFalse(state.isTransmitting)
    }

    func testParseIFTransmitAndModes() throws {
        let tx = try XCTUnwrap(QRPLabsQMXDriver.parseIF(ifResponse(freqHz: 7_040_000, tx: true)))
        XCTAssertTrue(tx.isTransmitting)
        XCTAssertEqual(tx.band, .m40)

        let lsb = try XCTUnwrap(QRPLabsQMXDriver.parseIF(ifResponse(freqHz: 3_860_000, modeDigit: "1")))
        XCTAssertEqual(lsb.rawMode, "LSB")
        XCTAssertEqual(lsb.modeClass, .phone)

        let usb = try XCTUnwrap(QRPLabsQMXDriver.parseIF(ifResponse(freqHz: 14_240_000, modeDigit: "2")))
        XCTAssertEqual(usb.rawMode, "USB")
        XCTAssertEqual(usb.modeClass, .phone)

        let fsk = try XCTUnwrap(QRPLabsQMXDriver.parseIF(ifResponse(freqHz: 14_080_000, modeDigit: "6")))
        XCTAssertEqual(fsk.modeClass, .digital)

        let cwr = try XCTUnwrap(QRPLabsQMXDriver.parseIF(ifResponse(freqHz: 14_042_000, modeDigit: "7")))
        XCTAssertEqual(cwr.rawMode, "CW", "CW-Reverse is still a CW QSO")

        let fskr = try XCTUnwrap(QRPLabsQMXDriver.parseIF(ifResponse(freqHz: 14_080_000, modeDigit: "9")))
        XCTAssertEqual(fskr.rawMode, "RTTY")

        let am = try XCTUnwrap(QRPLabsQMXDriver.parseIF(ifResponse(freqHz: 3_885_000, modeDigit: "5")))
        XCTAssertEqual(am.rawMode, "AM")
    }

    /// MD8 "activates SWR Tune mode" — a transmission, not a mode. Letting it
    /// through would classify as digital (`ModeClass.classify` defaults there)
    /// and stamp "SWR" on whatever QSO was open while the operator tuned up.
    func testParseIFRejectsSWRTuneAsAMode() {
        XCTAssertNil(QRPLabsQMXDriver.parseIF(ifResponse(freqHz: 14_042_000, modeDigit: "8")))
        XCTAssertNil(QMXMode.swrTune.rawMode)
        XCTAssertNil(QMXMode.swrTune.modeClass)
    }

    /// A QMX has no FM, so MD4 does not exist. An unknown digit is dropped
    /// rather than guessed.
    func testParseIFRejectsUndefinedModeDigits() {
        XCTAssertNil(QRPLabsQMXDriver.parseIF(ifResponse(freqHz: 29_600_000, modeDigit: "4")))
        XCTAssertNil(QRPLabsQMXDriver.parseIF(ifResponse(freqHz: 14_042_000, modeDigit: "0")))
    }

    /// Radios send partial lines. Every one of these must return nil, not trap.
    func testParseIFRejectsGarbageAndTruncation() {
        XCTAssertNil(QRPLabsQMXDriver.parseIF("FA00014042000;"))
        XCTAssertNil(QRPLabsQMXDriver.parseIF("IF123"))
        XCTAssertNil(QRPLabsQMXDriver.parseIF(""))
        XCTAssertNil(QRPLabsQMXDriver.parseIF("?;"))
        // Cut one character short of the mode digit.
        let full = ifResponse(freqHz: 14_042_000)
        XCTAssertNil(QRPLabsQMXDriver.parseIF(String(full.prefix(29))))
        // Frequency field full of spaces (a QMX still booting its display).
        XCTAssertNil(QRPLabsQMXDriver.parseIF("IF           " + String(full.dropFirst(13))))
    }

    /// Everything the app logs sits at or before index 29, so a line clipped
    /// after the mode digit is still usable.
    func testParseIFAcceptsALineClippedAfterTheModeDigit() throws {
        let clipped = String(ifResponse(freqHz: 14_042_000).prefix(30))
        let state = try XCTUnwrap(QRPLabsQMXDriver.parseIF(clipped))
        XCTAssertEqual(state.frequencyHz, 14_042_000)
        XCTAssertEqual(state.rawMode, "CW")
    }

    // MARK: Simple responses

    func testParseSimpleResponses() {
        XCTAssertEqual(QRPLabsQMXDriver.parseFA("FA00007030000;"), 7_030_000)
        XCTAssertNil(QRPLabsQMXDriver.parseFA("FA;"))
        XCTAssertEqual(QRPLabsQMXDriver.parseMD("MD3;"), .cw)
        XCTAssertEqual(QRPLabsQMXDriver.parseMD("MD8;"), .swrTune)
        XCTAssertNil(QRPLabsQMXDriver.parseMD("MD4;"), "no FM on a QMX")
    }

    /// The CAT manual documents KS's value but never its width, so both the
    /// TS-480 three-digit form it subsets and a bare one answer parse.
    func testParseKSAcceptsAnyDocumentedWidth() {
        XCTAssertEqual(QRPLabsQMXDriver.parseKS("KS028;"), 28)
        XCTAssertEqual(QRPLabsQMXDriver.parseKS("KS28;"), 28)
        XCTAssertEqual(QRPLabsQMXDriver.parseKS("KS8;"), 8)
        XCTAssertNil(QRPLabsQMXDriver.parseKS("KS;"))
        XCTAssertNil(QRPLabsQMXDriver.parseKS("KY0;"), "KY is not a speed report")
    }

    // MARK: Command builders

    func testCommandBuilders() {
        XCTAssertEqual(QRPLabsQMXDriver.cmdSetFrequency(hz: 7_030_000), "FA00007030000;")
        XCTAssertEqual(QRPLabsQMXDriver.cmdSetFrequency(hz: 14_042_000), "FA00014042000;")
        XCTAssertEqual(QRPLabsQMXDriver.cmdSetKeyerSpeed(wpm: 28), "KS028;")
        XCTAssertEqual(QRPLabsQMXDriver.cmdSetKeyerSpeed(wpm: 99), "KS050;", "clamped to 50")
        XCTAssertEqual(QRPLabsQMXDriver.cmdSetKeyerSpeed(wpm: 1), "KS008;", "clamped to 8")
    }

    func testCmdSetMode() {
        XCTAssertEqual(QRPLabsQMXDriver.cmdSetMode(rawMode: "CW", frequencyHz: 7_040_000), "MD3;")
        XCTAssertEqual(
            QRPLabsQMXDriver.cmdSetMode(rawMode: "SSB", frequencyHz: 14_200_000), "MD2;",
            "SSB above 10 MHz is USB"
        )
        XCTAssertEqual(
            QRPLabsQMXDriver.cmdSetMode(rawMode: "SSB", frequencyHz: 3_860_000), "MD1;",
            "SSB below 10 MHz is LSB"
        )
        XCTAssertEqual(QRPLabsQMXDriver.cmdSetMode(rawMode: "USB", frequencyHz: 7_200_000), "MD2;")
        XCTAssertEqual(QRPLabsQMXDriver.cmdSetMode(rawMode: "LSB", frequencyHz: 14_200_000), "MD1;")
        XCTAssertEqual(QRPLabsQMXDriver.cmdSetMode(rawMode: "RTTY", frequencyHz: 14_080_000), "MD6;")
        XCTAssertEqual(QRPLabsQMXDriver.cmdSetMode(rawMode: "AM", frequencyHz: 3_885_000), "MD5;")
        XCTAssertNil(QRPLabsQMXDriver.cmdSetMode(rawMode: "FM", frequencyHz: 29_600_000), "no FM digit")
        XCTAssertNil(QRPLabsQMXDriver.cmdSetMode(rawMode: "???", frequencyHz: 14_000_000))
    }

    /// The one command that must never be built. MD8 is SWR Tune: it keys the
    /// transmitter, and nothing an operator can type into the mode field is
    /// allowed to reach it.
    func testNoAppModeEverResolvesToSWRTune() {
        let modes = ["CW", "SSB", "USB", "LSB", "RTTY", "DIGI", "AM", "FM", "PSK", "SWR", "8", "", "???"]
        let frequencies = [1_800_000, 3_860_000, 7_040_000, 14_042_000, 28_060_000, 50_313_000]
        for mode in modes {
            for hz in frequencies {
                XCTAssertNotEqual(
                    QRPLabsQMXDriver.cmdSetMode(rawMode: mode, frequencyHz: hz), "MD8;",
                    "'\(mode)' at \(hz) Hz resolved to SWR Tune"
                )
            }
        }
    }

    // MARK: Driver behaviour over a mock transport

    func testDriverStartSendsSetupAndPolls() {
        let mock = MockSerialTransport()
        let driver = QRPLabsQMXDriver()
        driver.start(transport: mock)
        XCTAssertTrue(mock.allWritten.contains("AI0;"), "auto-info off, so every IF is one we asked for")

        let expectation = expectation(description: "poll happens")
        DispatchQueue.global().asyncAfter(deadline: .now() + 0.4) {
            if mock.allWritten.contains("IF;") && mock.allWritten.contains("KS;") {
                expectation.fulfill()
            }
        }
        wait(for: [expectation], timeout: 2.0)
        driver.stop()
    }

    /// A carriage return switches the QMX's serial port into terminal mode and
    /// it stops answering CAT — so nothing this driver can emit may contain one.
    func testNoCommandContainsACarriageReturn() {
        let emitted = [
            QRPLabsQMXDriver.cmdPollIF,
            QRPLabsQMXDriver.cmdPollKS,
            QRPLabsQMXDriver.cmdPollSideband,
            QRPLabsQMXDriver.cmdAutoInfoOff,
            QRPLabsQMXDriver.cmdSetFrequency(hz: 14_042_000),
            QRPLabsQMXDriver.cmdSetKeyerSpeed(wpm: 28),
            QRPLabsQMXDriver.cmdSetMode(rawMode: "CW", frequencyHz: 14_042_000) ?? "",
        ]

        for command in emitted {
            XCTAssertFalse(command.contains("\r"), "carriage return in '\(command)'")
            XCTAssertFalse(command.contains("\n"), "newline in '\(command)'")
            XCTAssertTrue(command.hasSuffix(";"), "'\(command)' is not ';'-terminated")
        }
    }

    /// Everything the driver actually puts on the wire during a normal session,
    /// checked the same way — the builders above are only half the story.
    func testNothingWrittenToTheTransportContainsACarriageReturn() {
        let mock = MockSerialTransport()
        let driver = QRPLabsQMXDriver()
        driver.start(transport: mock)
        driver.setFrequency(hz: 7_030_000)
        driver.setMode(rawMode: "CW")
        driver.setKeyerSpeed(wpm: 28)
        Thread.sleep(forTimeInterval: 0.05)
        XCTAssertFalse(mock.allWritten.contains("\r"))
        XCTAssertFalse(mock.allWritten.contains("\n"))
        driver.stop()
    }

    func testDriverEmitsExactBytesForQSYModeAndSpeed() {
        let mock = MockSerialTransport()
        let driver = QRPLabsQMXDriver()
        driver.start(transport: mock)

        driver.setFrequency(hz: 7_030_000)
        XCTAssertTrue(mock.allWritten.contains("FA00007030000;"))

        // No IF seen yet, so setMode falls back to 14 MHz — USB territory.
        driver.setMode(rawMode: "SSB")
        XCTAssertTrue(mock.allWritten.contains("MD2;"))

        driver.setKeyerSpeed(wpm: 32)
        XCTAssertTrue(mock.allWritten.contains("KS032;"))
        driver.stop()
    }

    /// `setMode("SSB")` resolves against the frequency the radio last reported,
    /// not the one the app last asked for — the driver owns the band plan.
    func testSetModeResolvesSSBAgainstTheReportedFrequency() {
        let mock = MockSerialTransport()
        let driver = QRPLabsQMXDriver()
        let got = expectation(description: "state delivered")
        driver.onStateChange = { _ in got.fulfill() }
        driver.start(transport: mock)
        mock.inject(ifResponse(freqHz: 3_860_000, modeDigit: "1"))
        wait(for: [got], timeout: 2.0)

        driver.setMode(rawMode: "SSB")
        XCTAssertTrue(mock.allWritten.contains("MD1;"), "80 m SSB is LSB")
        driver.stop()
    }

    func testDriverParsesFragmentedResponses() {
        let mock = MockSerialTransport()
        let driver = QRPLabsQMXDriver()

        let got = expectation(description: "state delivered")
        nonisolated(unsafe) var received: RadioState?
        driver.onStateChange = { state in
            received = state
            got.fulfill()
        }
        driver.start(transport: mock)

        let full = ifResponse(freqHz: 7_030_000)
        let mid = full.index(full.startIndex, offsetBy: 9)
        mock.inject(String(full[..<mid]))
        mock.inject(String(full[mid...]))

        wait(for: [got], timeout: 2.0)
        XCTAssertEqual(received?.frequencyKHz, 7030)
        XCTAssertEqual(received?.rawMode, "CW")
        driver.stop()
    }

    func testDriverDeduplicatesUnchangedState() {
        let mock = MockSerialTransport()
        let driver = QRPLabsQMXDriver()
        nonisolated(unsafe) var count = 0
        let first = expectation(description: "first state")
        driver.onStateChange = { _ in
            count += 1
            if count == 1 { first.fulfill() }
        }
        driver.start(transport: mock)
        mock.inject(ifResponse(freqHz: 7_030_000))
        mock.inject(ifResponse(freqHz: 7_030_000))
        mock.inject(ifResponse(freqHz: 7_030_000))
        wait(for: [first], timeout: 2.0)
        Thread.sleep(forTimeInterval: 0.1)
        XCTAssertEqual(count, 1)
        driver.stop()
    }

    /// Front-panel speed changes reach the app, and only on a change.
    func testKeyerSpeedChangesAreReportedOnce() {
        let mock = MockSerialTransport()
        let driver = QRPLabsQMXDriver()
        nonisolated(unsafe) var reported: [Int] = []
        let got = expectation(description: "speed reported")
        got.expectedFulfillmentCount = 2
        driver.onKeyerSpeedChange = { wpm in
            reported.append(wpm)
            got.fulfill()
        }
        driver.start(transport: mock)
        mock.inject("KS022;")
        mock.inject("KS022;")
        mock.inject("KS025;")
        wait(for: [got], timeout: 2.0)
        XCTAssertEqual(reported, [22, 25])
        driver.stop()
    }

    // MARK: The keyer this driver does not use

    /// A QMX keys from DTR, so it is keyed directly and only directly
    /// (Article 11) — the driver has no internal-keyer path at all. Asserted
    /// on the wire rather than by reading the source: nothing the driver does
    /// in a full session may put a `KY` on the port.
    func testDriverNeverSendsKY() {
        let mock = MockSerialTransport()
        let driver = QRPLabsQMXDriver()
        driver.start(transport: mock)
        driver.setFrequency(hz: 7_030_000)
        driver.setMode(rawMode: "CW")
        driver.setKeyerSpeed(wpm: 28)
        // Two poll cycles, so the poll loop gets its chance to ask as well.
        Thread.sleep(forTimeInterval: 1.2)
        driver.stop()

        XCTAssertFalse(mock.allWritten.contains("KY"), "wrote: \(mock.allWritten)")
    }

    /// The type system carries the same rule: a driver only declares
    /// `InternalKeyerDriver` when the radio has no key lines to use instead.
    func testDriverIsNotAnInternalKeyerDriver() {
        XCTAssertFalse(
            QRPLabsQMXDriver() is any InternalKeyerDriver,
            "a QMX is keyed from DTR — it must not offer an internal-keyer path"
        )
    }

    /// Commands issued after `stop()` go nowhere rather than to a dead port.
    func testCommandsAfterStopAreDropped() {
        let mock = MockSerialTransport()
        let driver = QRPLabsQMXDriver()
        driver.start(transport: mock)
        driver.stop()
        let before = mock.allWritten
        driver.setFrequency(hz: 7_030_000)
        driver.setMode(rawMode: "CW")
        driver.setKeyerSpeed(wpm: 28)
        XCTAssertEqual(mock.allWritten, before)
    }

    // MARK: The CAT key (TransmitControlCapable)

    /// The writes that are exactly a key or an unkey, in order. The poll's
    /// `IF;KS;Q1;` and the setup's `AI0;` are other writes and never match.
    private func keying(_ mock: MockSerialTransport) -> [String] {
        mock.written.filter { $0 == "TX;" || $0 == "RX;" }
    }

    /// CAT manual, `TX`: "Command TX; immediately puts the radio into
    /// transmit mode. It is equivalent to TQ1;" `RX`: "Command RX;
    /// immediately puts the radio into receive mode. It is equivalent to
    /// TQ0;". One key serves a recording or RTTY tones played into the
    /// radio's USB sound card, and a linked program's transmit.
    func testSetTransmitWritesTXAndRX() {
        XCTAssertEqual(QRPLabsQMXDriver.cmdTransmit, "TX;")
        XCTAssertEqual(QRPLabsQMXDriver.cmdReceive, "RX;")

        let mock = MockSerialTransport()
        let driver = QRPLabsQMXDriver()
        driver.start(transport: mock)
        driver.setTransmit(true)
        XCTAssertEqual(keying(mock), ["TX;"])
        driver.setTransmit(false)
        XCTAssertEqual(keying(mock), ["TX;", "RX;"])
        driver.stop()
        XCTAssertEqual(keying(mock), ["TX;", "RX;"], "nothing held, so stopping sends no second unkey")
    }

    /// Article 11: never key on connect. Two poll cycles pass with the port
    /// open and nothing asks for the key — and nothing asks for receive
    /// either, which would cut off a transmission the operator began at the
    /// radio.
    func testConnectingNeitherKeysNorUnkeys() {
        let mock = MockSerialTransport()
        let driver = QRPLabsQMXDriver()
        driver.start(transport: mock)
        driver.setFrequency(hz: 14_074_000)
        driver.setMode(rawMode: "DIGI")
        Thread.sleep(forTimeInterval: 1.2)
        driver.stop()
        XCTAssertEqual(keying(mock), [])
        XCTAssertFalse(mock.allWritten.contains("TX"), "wrote: \(mock.allWritten)")
        XCTAssertFalse(mock.allWritten.contains("RX"), "wrote: \(mock.allWritten)")
    }

    func testKeyingWhileKeyedSendsNothing() {
        let mock = MockSerialTransport()
        let driver = QRPLabsQMXDriver()
        driver.start(transport: mock)
        driver.setTransmit(true)
        driver.setTransmit(true)
        XCTAssertEqual(keying(mock), ["TX;"])
        driver.stop()
    }

    /// Every path that wants the radio in receive can say so freely: with no
    /// key of this driver's held, `RX;` is not sent — it would end a
    /// transmission that is not this driver's to end.
    func testUnkeyingWithNothingHeldSendsNothing() {
        let mock = MockSerialTransport()
        let driver = QRPLabsQMXDriver()
        driver.start(transport: mock)
        driver.setTransmit(false)
        driver.setTransmit(true)
        driver.setTransmit(false)
        driver.setTransmit(false)
        XCTAssertEqual(keying(mock), ["TX;", "RX;"])
        driver.stop()
    }

    /// The port is about to be closed with the radio transmitting — a
    /// message whose player has not yet unkeyed, or a program that can no
    /// longer reach it: the unkey is the last thing written, and it is
    /// written once.
    func testStoppingWhileKeyedUnkeysBeforeThePortGoes() {
        let mock = MockSerialTransport()
        let driver = QRPLabsQMXDriver()
        driver.start(transport: mock)
        driver.setTransmit(true)
        driver.stop()
        XCTAssertEqual(keying(mock), ["TX;", "RX;"])
        XCTAssertEqual(mock.written.last, "RX;")
        driver.stop()
        XCTAssertEqual(keying(mock), ["TX;", "RX;"])
    }

    /// A key that outlived its port is not carried to the next one.
    func testAKeyIsNotCarriedIntoTheNextConnection() {
        let first = MockSerialTransport()
        let driver = QRPLabsQMXDriver()
        driver.start(transport: first)
        driver.setTransmit(true)
        driver.stop()

        let second = MockSerialTransport()
        driver.start(transport: second)
        driver.setTransmit(false)
        XCTAssertEqual(keying(second), [], "nothing held on this port")
        driver.setTransmit(true)
        XCTAssertEqual(keying(second), ["TX;"], "and a new key is a new TX")
        driver.stop()
    }

    /// With no port there is nothing to key: nothing is written and nothing
    /// is held, so the next port is not unkeyed for it.
    func testAKeyWithNoPortIsNotHeld() {
        let driver = QRPLabsQMXDriver()
        driver.setTransmit(true)

        let mock = MockSerialTransport()
        driver.start(transport: mock)
        driver.setTransmit(false)
        XCTAssertEqual(keying(mock), [], "the key asked for with no port was never held")
        driver.stop()
    }

    /// A stray CR takes the port out of CAT, and a keyed radio that has
    /// stopped listening cannot be unkeyed — so the keying bytes are held to
    /// the same rule as every other command.
    func testTheKeyingCommandsCarryNoCarriageReturn() {
        for command in [QRPLabsQMXDriver.cmdTransmit, QRPLabsQMXDriver.cmdReceive] {
            XCTAssertFalse(command.contains("\r"), "carriage return in '\(command)'")
            XCTAssertFalse(command.contains("\n"), "newline in '\(command)'")
            XCTAssertTrue(command.hasSuffix(";"), "'\(command)' is not ';'-terminated")
        }
    }

    /// Rewritten on purpose (plan Task 7b). It was
    /// `testTheDriverIsKeyedForAProgramAndOffersNoPathForARecording`: keyed
    /// for a program and nothing more, because a CAT key for a sound-card
    /// message was "a phone-message path nobody has benched on a QMX". On
    /// 2026-12-17 the operator asked for both — "both for QMX": the CAT key
    /// serves RTTY tones and phone recordings played into the radio's USB
    /// sound card. Neither is tried on the air yet (`qmx_rtty.md`, verified:
    /// partial). The linked program is keyed through the same key
    /// (Article 11: `TransmitControlCapable` where the radio has it), so the
    /// program's own key goes: one key, one path for a recording, no stream
    /// and no memories.
    func testTheDriverIsKeyedOverCATForARecordingTonesAndAProgram() {
        // As the registry hands it out, so each check is made at run time.
        let driver: any RadioDriver = QRPLabsQMXDriver()
        XCTAssertTrue(driver is any TransmitControlCapable)
        XCTAssertFalse(driver is any ProgramTransmitCapable,
                       "a radio keyed over CAT is keyed for a linked program through that (Article 13)")
        XCTAssertFalse(driver is any AudioStreamTransmitCapable)
        XCTAssertFalse(driver is any VoiceMessageCapable)
    }

    // MARK: RTTY — heard through the radio's sound card, the mark stated

    /// A driver connected to a mock, with every state report collected.
    private final class Reports: @unchecked Sendable {
        private let lock = NSLock()
        private var _states: [RadioState] = []
        var states: [RadioState] { lock.withLock { _states } }
        func add(_ s: RadioState) { lock.withLock { _states.append(s) } }
    }

    private func connected() -> (QRPLabsQMXDriver, MockSerialTransport, Reports) {
        let mock = MockSerialTransport()
        let driver = QRPLabsQMXDriver()
        let reports = Reports()
        driver.onStateChange = { reports.add($0) }
        driver.start(transport: mock)
        addTeardownBlock { driver.stop() }
        return (driver, mock, reports)
    }

    /// The mock delivers on its own queue; wait for the driver to catch up.
    private func settle(_ condition: () -> Bool) {
        for _ in 0..<100 where !condition() { Thread.sleep(forTimeInterval: 0.01) }
    }

    /// Manual 1_04_004: Rise threshold 80 % of maximum keys the transmitter,
    /// and a flashing 'E' says the PC volume is insufficient — seen at the
    /// operator's 50 %, 2026-12-17. The driver states a level above the
    /// threshold, below full scale.
    func testTheTonesLevelIsAboveTheRiseThreshold() {
        let (driver, _, _) = connected()
        XCTAssertEqual(driver.rttyToneLevel, 0.95)
        XCTAssertGreaterThan(QRPLabsQMXDriver.rttyToneLevel, 0.80)
        XCTAssertLessThan(QRPLabsQMXDriver.rttyToneLevel, 1)
    }

    /// Operating manual 1_04_004: in Digi mode the receive filter is "the
    /// default 150-3200Hz wide filter used for Digital modes". The driver
    /// states it, so the app shows the whole of it and finds the signals in
    /// it — bench, 2026-12-18: "It's hard to dial in on a signal."
    func testTheDigiPassbandIsStatedWholeAndHoldsTheTones() {
        let (driver, _, _) = connected()
        XCTAssertEqual(driver.rttyReceivePassbandHz, 150.0...3200.0)
        XCTAssertTrue(QRPLabsQMXDriver.rttyReceivePassbandHz.contains(driver.rttyTones.mark))
        XCTAssertTrue(QRPLabsQMXDriver.rttyReceivePassbandHz.contains(driver.rttyTones.space))
    }

    /// Design 2026-12-09: "QMX: upper sideband, so the mark is the higher
    /// tone and mark = dial + mark tone". CAT manual, `TA`: "The actual
    /// transmission RF frequency is the USB Dial frequency plus the
    /// specified audio frequency"; `Q1` "Get sideband; 0 = USB, 1 = LSB".
    func testInDigiOnTheUpperSidebandTheMarkIsAboveTheDial() {
        let (driver, mock, reports) = connected()
        mock.inject(ifResponse(freqHz: 14_080_000, modeDigit: "6"))
        mock.inject("Q10;")
        settle { reports.states.last?.dataSideband == .upper }
        XCTAssertEqual(driver.rttyTones, RTTYTones(mark: 2295, space: 2125))
        XCTAssertEqual(driver.rttyDialRelation, .markAboveDial(hz: 2295))
        XCTAssertNil(driver.rttyUnreadyReason)
        XCTAssertEqual(reports.states.last?.rawMode, "RTTY")
        XCTAssertEqual(reports.states.last?.dataSideband, .upper,
                       "the sideband is reported, so the app reads the relation again")
        XCTAssertEqual(RadioController.markHz(dialHz: 14_080_000, relation: .markAboveDial(hz: 2295)), 14_082_295)
    }

    /// The relation is stated only in Digi mode: CW, USB, LSB and AM state
    /// nothing, whatever the sideband reads.
    func testOutsideDigiNothingIsStated() {
        let (driver, mock, reports) = connected()
        mock.inject("Q10;")
        for (n, digit) in (["1", "2", "3", "5", "7"] as [Character]).enumerated() {
            let hz = 14_080_000 + n * 1000
            mock.inject(ifResponse(freqHz: hz, modeDigit: digit))
            settle { reports.states.last?.frequencyHz == hz }
            XCTAssertEqual(reports.states.last?.frequencyHz, hz, "mode \(digit) reported")
            XCTAssertNil(driver.rttyDialRelation, "mode \(digit)")
            XCTAssertNil(driver.rttyUnreadyReason, "mode \(digit)")
            XCTAssertNil(reports.states.last?.dataSideband, "mode \(digit)")
        }
    }

    func testTheSidebandIsAskedFor() {
        let (_, mock, _) = connected()
        settle { mock.allWritten.contains("Q1;") }
        XCTAssertTrue(mock.allWritten.contains("IF;KS;Q1;"), "Q1 rides the poll")
        XCTAssertEqual(QRPLabsQMXDriver.cmdPollSideband, "Q1;")
        XCTAssertFalse(mock.allWritten.contains("\r"))
        XCTAssertFalse(mock.allWritten.contains("\n"))
    }

    /// Lower sideband, or the radio's FSK Reverse (`MD` "9 (FSR/FSK
    /// Reverse)"): the relation is withheld and the operator is told what to
    /// set, in the operating manual's menu words (Digi menu, "Sideband").
    func testOnTheLowerSidebandNothingIsStated() {
        let (driver, mock, reports) = connected()
        mock.inject(ifResponse(freqHz: 7_080_000, modeDigit: "6"))
        mock.inject("Q11;")
        settle { reports.states.last?.dataSideband == .lower }
        XCTAssertNil(driver.rttyDialRelation)
        XCTAssertEqual(driver.rttyUnreadyReason, QRPLabsQMXDriver.rttyUpperSidebandReason)
        XCTAssertTrue(QRPLabsQMXDriver.rttyUpperSidebandReason.hasPrefix(
            "This app's RTTY uses the radio's Digi mode on the upper sideband."))
        XCTAssertTrue(QRPLabsQMXDriver.rttyUpperSidebandReason.contains("Sideband"))

        // Back to the upper sideband: stated again, and reported.
        mock.inject("Q10;")
        settle { reports.states.last?.dataSideband == .upper }
        XCTAssertEqual(driver.rttyDialRelation, .markAboveDial(hz: 2295))

        // FSK Reverse, on either sideband: withheld.
        mock.inject(ifResponse(freqHz: 7_080_000, modeDigit: "9"))
        settle { driver.rttyDialRelation == nil }
        XCTAssertNil(driver.rttyDialRelation)
        XCTAssertEqual(driver.rttyUnreadyReason, QRPLabsQMXDriver.rttyUpperSidebandReason)
    }

    func testASidebandNeverReportedStatesNothing() {
        let (driver, mock, reports) = connected()
        mock.inject(ifResponse(freqHz: 14_080_000, modeDigit: "6"))
        settle { !reports.states.isEmpty }
        XCTAssertNil(driver.rttyDialRelation)
        XCTAssertNil(reports.states.last?.dataSideband)
        XCTAssertEqual(driver.rttyUnreadyReason, QRPLabsQMXDriver.rttySidebandUnknownReason)

        // A sideband read on one connection is not carried into the next.
        mock.inject("Q10;")
        settle { driver.rttyDialRelation != nil }
        driver.stop()
        let second = MockSerialTransport()
        driver.start(transport: second)
        second.inject(ifResponse(freqHz: 14_080_000, modeDigit: "6"))
        settle { driver.rttyUnreadyReason != nil }
        XCTAssertNil(driver.rttyDialRelation)
    }

    func testAMalformedSidebandReplyIsSurvived() {
        let (driver, mock, reports) = connected()
        mock.inject(ifResponse(freqHz: 14_080_000, modeDigit: "6"))
        for junk in ["Q1;", "Q12;", "Q1X;", "Q100;", "?;", "Q9" + "0;"] { mock.inject(junk) }
        mock.inject(ifResponse(freqHz: 14_081_000, modeDigit: "6"))
        settle { reports.states.last?.frequencyHz == 14_081_000 }
        XCTAssertNil(driver.rttyDialRelation, "nothing malformed is taken for a sideband")
        XCTAssertEqual(reports.states.last?.frequencyHz, 14_081_000, "the next IF is still read")
        mock.inject("Q10;")
        settle { driver.rttyDialRelation != nil }
        XCTAssertEqual(driver.rttyDialRelation, .markAboveDial(hz: 2295))
        XCTAssertEqual(QRPLabsQMXDriver.parseQ1("Q10;"), .upper)
        XCTAssertEqual(QRPLabsQMXDriver.parseQ1("Q11;"), .lower)
        for junk in ["Q1;", "Q12;", "Q1X;", "Q100;", "?;", "Q90;", "IF;", ""] {
            XCTAssertNil(QRPLabsQMXDriver.parseQ1(junk), junk)
        }
    }

    /// Asking the sideband does not let SWR Tune in: an `IF` reporting 8
    /// is still no state, and no RTTY relation.
    func testSWRTuneIsStillNeverAMode() {
        let (driver, mock, reports) = connected()
        mock.inject("Q10;")
        mock.inject(ifResponse(freqHz: 14_080_000, modeDigit: "8"))
        mock.inject(ifResponse(freqHz: 14_082_000, modeDigit: "3"))
        settle { reports.states.last?.frequencyHz == 14_082_000 }
        XCTAssertFalse(reports.states.contains { $0.frequencyHz == 14_080_000 })
        XCTAssertNil(driver.rttyDialRelation)
        XCTAssertNil(QRPLabsQMXDriver.parseIF(ifResponse(freqHz: 14_080_000, modeDigit: "8")))
    }

    /// Review Minor 6: SWR Tune from Digi mode on the upper sideband is not
    /// Digi mode. The relation goes at once — no SWR Tune IF is a mode to
    /// log, so the state reported is the last one, without its sideband,
    /// which is what makes the app read the relation again.
    func testSWRTuneWithdrawsTheRTTYRelation() {
        let (driver, mock, reports) = connected()
        mock.inject("Q10;")
        mock.inject(ifResponse(freqHz: 14_080_000, modeDigit: "6"))
        settle { reports.states.last?.dataSideband == .upper }
        XCTAssertNotNil(driver.rttyDialRelation, "precondition: stated in Digi mode")
        let before = reports.states.count
        mock.inject(ifResponse(freqHz: 14_081_000, tx: true, modeDigit: "8"))
        settle { reports.states.count > before }
        XCTAssertNil(driver.rttyDialRelation, "SWR Tune is not Digi mode")
        XCTAssertNil(driver.rttyUnreadyReason)
        XCTAssertEqual(reports.states.last?.frequencyHz, 14_080_000, "the last loggable state")
        XCTAssertNil(reports.states.last?.dataSideband)
        XCTAssertFalse(reports.states.contains { $0.frequencyHz == 14_081_000 }, "never a state of its own")
    }

    /// Rewritten on purpose (plan Task 7b): it was
    /// `testTonesAreRefusedUntilSendingIsTriedOnTheAir`. The operator asked
    /// on 2026-12-17 for tones and recordings through a QMX before the bench
    /// that would prove them, so the driver refuses no tones; the README and
    /// `qmx_rtty.md` say sending is untried on the air, and name the bench.
    func testTonesAreSentThoughUntriedOnTheAir() {
        let driver = QRPLabsQMXDriver()
        XCTAssertNil(driver.rttySendRefusal)
        XCTAssertFalse((driver as any RadioDriver) is any ReceiveAudioCapable,
                       "heard through the sound card the operator chooses, not a stream")
    }

    // MARK: Registry

    func testRegistryHasTheQMX() {
        let descriptor = RadioRegistry.descriptor(id: "qrplabs-qmx")
        XCTAssertNotNil(descriptor)
        XCTAssertEqual(descriptor?.connection, .serial)
        XCTAssertEqual(descriptor?.defaultBaud, 9600)
        XCTAssertEqual(descriptor?.baudRates, [4800, 9600, 19200, 38400, 115200])
    }

    /// A QMX keys from the DTR line of its own USB port ("Key from USB DTR" in
    /// the CW menu), so direct keying is how it is keyed — and, per Article 11,
    /// the only way it is keyed.
    func testQMXOffersDirectKeying() {
        XCTAssertEqual(RadioRegistry.descriptor(id: "qrplabs-qmx")?.supportsDirectKeying, true)
    }
}

/// A QMX keyed over CAT around a message this app plays into the radio's USB
/// sound card — RTTY tones or a phone recording (plan Task 7b; the operator,
/// 2026-12-17: "both for QMX"). Driven end to end: the controller, the real
/// `VoicePlayer` over a fake output and a hand-cranked clock, and the real
/// driver over a mock transport — so what is asserted is the bytes the radio
/// gets. Article 11: nothing keys on connect, `TX;` only around a message a
/// key asked for, and `RX;` on every way it can end. No audio device, no
/// serial port but `/dev/null`, which the driver never writes to.
@MainActor
final class QMXKeyedAroundAMessageTests: XCTestCase {

    typealias FakeOutput = VoicePlayerSequenceTests.FakeOutput
    typealias ManualScheduler = VoicePlayerSequenceTests.ManualScheduler

    /// The real driver, writing to a mock port instead of the transport the
    /// controller opens. Everything the controller asks is the driver's own.
    final class QMXOnAMock: TransmitControlCapable, RTTYTonesCapable, @unchecked Sendable {
        let inner = QRPLabsQMXDriver()
        let mock = MockSerialTransport()
        var onStateChange: (@Sendable (RadioState) -> Void)?
        var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
        func start(transport: any SerialTransport) { inner.start(transport: mock) }
        func stop() { inner.stop() }
        func setFrequency(hz: Int) { inner.setFrequency(hz: hz) }
        func setMode(rawMode: String) { inner.setMode(rawMode: rawMode) }
        func setKeyerSpeed(wpm: Int) { inner.setKeyerSpeed(wpm: wpm) }
        func setTransmit(_ on: Bool) { inner.setTransmit(on) }
        var rttyDialRelation: RTTYDialRelation? { inner.rttyDialRelation }
        var rttyTones: RTTYTones { inner.rttyTones }
        var rttyUnreadyReason: String? { inner.rttyUnreadyReason }
        var rttySendRefusal: String? { inner.rttySendRefusal }

        /// The writes that are exactly a key or an unkey, in order.
        var keying: [String] { mock.written.filter { $0 == "TX;" || $0 == "RX;" } }
    }

    private struct Rig {
        let radio: RadioController
        let settings: AppSettings
        let qmx: QMXOnAMock
        let out: FakeOutput
        let clock: ManualScheduler
        let watchdog: ManualScheduler
    }

    static let dial = 14_080_000

    /// An `IF` reply as the CAT manual lays it out (see
    /// `QMXProtocolTests.ifResponse`).
    private static func ifReply(modeDigit: Character) -> String {
        String(format: "IF%011d", dial) + "     " + "+0000" + "0" + "0" + "0" + "00" + "0"
            + String(modeDigit) + "0" + "0" + "0" + "0" + "0" + " ;"
    }

    /// Connected to a QMX in Digi mode on the upper sideband — as it says
    /// over CAT — the station in RTTY, an output chosen, PTT as given, a
    /// 120 ms lead. A scratch settings suite, never the operator's.
    private func rig(ptt: VoicePTTMode = .radioCommand) -> Rig {
        let suite = "QMXKeyedAroundAMessageTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let settings = AppSettings(defaults: defaults)
        settings.radioID = "qrplabs-qmx"
        settings.portPath = "/dev/null"
        settings.voiceOutputDeviceUID = "codec"
        settings.voicePTT = ptt
        settings.voicePTTLeadMs = 120
        settings.voiceLevel = 0.6
        settings.rttyLevel = 0.25

        let qmx = QMXOnAMock()
        let out = FakeOutput(), clock = ManualScheduler(), watchdog = ManualScheduler()
        let radio = RadioController()
        radio.makeDriver = { _ in qmx }
        radio.resolveOutputDevice = { $0 == "codec" ? "QMX USB audio" : nil }
        radio.audioInputDeviceID = { _ in nil }
        radio.watchAudioDevices = { _ in NSObject() }
        radio.makeVoicePlayer = { VoicePlayer(output: out, schedule: clock.schedule, watchdog: watchdog.schedule) }
        radio.rttyStore = RTTYStore()
        radio.connect(settings: settings)
        qmx.mock.inject(Self.ifReply(modeDigit: "6"))
        qmx.mock.inject("Q10;")
        radio.driverDidReportState(RadioState(frequencyHz: Self.dial, rawMode: "RTTY",
                                              isTransmitting: false, dataSideband: .upper))
        addTeardownBlock { @MainActor in radio.disconnect() }
        return Rig(radio: radio, settings: settings, qmx: qmx, out: out, clock: clock, watchdog: watchdog)
    }

    /// The player's events hop to the main actor through a Task.
    private func settle(until condition: @escaping @MainActor () -> Bool) async {
        for _ in 0..<50 where !condition() {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    /// Let the next scheduled block run — a failure, not a trap, when a
    /// message that should be under way scheduled nothing.
    private func fire(_ scheduler: ManualScheduler, file: StaticString = #filePath, line: UInt = #line) {
        guard !scheduler.pending.isEmpty else { return XCTFail("nothing was scheduled", file: file, line: line) }
        scheduler.fireNext()
    }

    // MARK: Nothing keys unasked

    func testNothingKeysOnConnectOrWhenThePaneShows() {
        let r = rig()
        XCTAssertEqual(r.radio.rttyDialRelation, .markAboveDial(hz: 2295), "precondition: the pane shows")
        XCTAssertEqual(r.radio.rttyStatus, .ready)
        XCTAssertEqual(r.radio.voicePathStatus, .readyOverDevice(name: "QMX USB audio"))
        XCTAssertEqual(r.qmx.keying, [])
        XCTAssertFalse(r.qmx.mock.allWritten.contains("TX"), "wrote: \(r.qmx.mock.allWritten)")
        XCTAssertTrue(r.out.started.isEmpty, "nothing played")
    }

    /// Off the upper sideband the tones' relation is withheld (7a), the keys
    /// are inert with the driver's words, and nothing is keyed.
    func testOnTheLowerSidebandNothingIsKeyed() {
        let r = rig()
        r.qmx.mock.inject("Q11;")
        r.radio.driverDidReportState(RadioState(frequencyHz: Self.dial, rawMode: "RTTY",
                                                isTransmitting: false, dataSideband: .lower))
        XCTAssertEqual(r.radio.rttyStatus, .notReady(reason: QRPLabsQMXDriver.rttyUpperSidebandReason))
        r.radio.sendRTTY("CQ TEST", settings: r.settings)
        XCTAssertEqual(r.qmx.keying, [])
        XCTAssertTrue(r.out.started.isEmpty)
    }

    // MARK: RTTY tones

    /// `TX;` at once, the lead, the tones — the mark above the space, as the
    /// upper sideband needs — the tail, then `RX;`.
    func testAnRTTYMessageIsKeyedWithTXAndEndsWithRX() async {
        let r = rig()
        r.radio.sendRTTY("CQ TEST", settings: r.settings)
        XCTAssertEqual(r.qmx.keying, ["TX;"], "keyed at once; the lead runs before the tones")
        XCTAssertEqual(r.clock.pending.first?.ms, 120)
        fire(r.clock)
        XCTAssertEqual(r.out.started.count, 1)
        XCTAssertEqual(r.out.started.first?.audio,
                       RTTYSender.clip(for: "CQ TEST", sampleRate: 48_000, tones: RTTYTones(mark: 2295, space: 2125))
                           .scaled(by: 0.25))
        r.out.completion?(true)
        XCTAssertEqual(r.qmx.keying, ["TX;"], "held through the tail")
        XCTAssertEqual(r.clock.pending.first?.ms, 100)
        fire(r.clock)
        XCTAssertEqual(r.qmx.keying, ["TX;", "RX;"])
        await settle { !r.radio.rttyIsSending }
        XCTAssertFalse(r.radio.rttyIsSending)
    }

    func testEscUnkeysAtOnce() {
        let r = rig()
        r.radio.sendRTTY("CQ TEST", settings: r.settings)
        fire(r.clock)
        r.radio.abortTransmission(settings: r.settings)
        XCTAssertEqual(r.qmx.keying, ["TX;", "RX;"])
        XCTAssertEqual(r.out.stops, 1)
        // Esc in the lead, before any tone: unkeyed too, and nothing played.
        r.radio.sendRTTY("CQ TEST", settings: r.settings)
        r.radio.abortTransmission(settings: r.settings)
        XCTAssertEqual(r.qmx.keying, ["TX;", "RX;", "TX;", "RX;"])
        XCTAssertEqual(r.out.started.count, 1)
    }

    func testAnOutputThatWillNotStartUnkeys() async {
        let r = rig()
        r.out.failStart = true
        r.radio.sendRTTY("CQ TEST", settings: r.settings)
        fire(r.clock)
        XCTAssertEqual(r.qmx.keying, ["TX;", "RX;"])
        await settle { !r.radio.rttyIsSending }
        XCTAssertFalse(r.radio.rttyIsSending)
    }

    /// An output that never says its last sample left: the player's watchdog
    /// ends the message, and the radio is unkeyed.
    func testTheWatchdogUnkeys() async {
        let r = rig()
        r.radio.sendRTTY("CQ TEST", settings: r.settings)
        fire(r.clock)
        XCTAssertEqual(r.qmx.keying, ["TX;"])
        fire(r.watchdog)
        XCTAssertEqual(r.qmx.keying, ["TX;", "RX;"])
        await settle { !r.radio.rttyIsSending }
        XCTAssertFalse(r.radio.rttyIsSending)
    }

    /// A disconnect mid-message unkeys before the port goes, once.
    func testADisconnectMidMessageUnkeysOnce() {
        let r = rig()
        r.radio.sendRTTY("CQ TEST", settings: r.settings)
        fire(r.clock)
        r.radio.disconnect()
        XCTAssertEqual(r.qmx.keying, ["TX;", "RX;"])
        XCTAssertEqual(r.qmx.mock.written.last, "RX;", "the unkey is the last thing written")
    }

    /// PTT on VOX: the app plays and keys nothing; the radio's own Digi VOX
    /// is the operator's to set.
    func testVOXKeysNothing() {
        let r = rig(ptt: .vox)
        XCTAssertEqual(r.radio.rttyStatus, .ready)
        r.radio.sendRTTY("CQ TEST", settings: r.settings)
        XCTAssertEqual(r.out.started.count, 1, "no lead without a key")
        r.out.completion?(true)
        RadioControllerRecordingTests.inAVoiceMode(r.radio)  // a recording keys only in a voice mode
        let writtenBefore = r.qmx.mock.written.count
        r.radio.playRecording(VoiceAudio(sampleRate: 48_000, samples: [0.1, 0.2]), caption: "CQ",
                              settings: r.settings)
        // The recording was played — VOX keys on the audio itself — and
        // nothing of it was written to the radio: no key, no unkey, no byte
        // but the session's own poll (`IF;…`), whose timer may fire meanwhile.
        XCTAssertEqual(r.out.started.count, 2, "the recording went to the output")
        XCTAssertEqual(r.qmx.mock.written.dropFirst(writtenBefore).filter { !$0.hasPrefix("IF;") }, [])
        XCTAssertEqual(r.qmx.keying, [])
    }

    // MARK: A phone recording

    func testARecordingIsKeyedWithTXAndEndsWithRX() async {
        let r = rig()
        RadioControllerRecordingTests.inAVoiceMode(r.radio)  // a recording keys only in a voice mode
        r.radio.playRecording(VoiceAudio(sampleRate: 48_000, samples: [0.1, 0.2]), caption: "CQ",
                              settings: r.settings)
        XCTAssertEqual(r.qmx.keying, ["TX;"])
        fire(r.clock)
        XCTAssertEqual(r.out.started.count, 1)
        r.out.completion?(true)
        fire(r.clock)
        XCTAssertEqual(r.qmx.keying, ["TX;", "RX;"])
        await settle { !r.radio.isVoicePlaying }
        XCTAssertFalse(r.radio.isVoicePlaying)
    }

    /// A linked program's key is the same `TX;` and `RX;`, through the same
    /// key (`RadioController.keyRelay`).
    func testALinkedProgramIsKeyedThroughTheSameKey() {
        let r = rig()
        XCTAssertTrue(r.radio.canRelayTransmit)
        XCTAssertTrue(r.radio.setRelayedTransmit(true, label: "WSJT-X"))
        XCTAssertEqual(r.qmx.keying, ["TX;"])
        r.radio.setRelayedTransmit(false, label: "WSJT-X")
        XCTAssertEqual(r.qmx.keying, ["TX;", "RX;"])
    }
}
