import XCTest
@testable import QSOPartyLogger

/// FlexRadio 6000-series SmartSDR TCP API: status parsing, command builders,
/// and the driver loop over a mock transport.
final class FlexRadioDriverTests: XCTestCase {

    // MARK: Status parsing (pure)

    func testParseSliceStatus() {
        let s = FlexRadioDriver.parseSlice("slice 0 in_use=1 RF_frequency=14.042000 mode=CW active=1")
        XCTAssertEqual(s?.index, 0)
        XCTAssertEqual(s?.frequencyHz, 14_042_000)
        XCTAssertEqual(s?.rawMode, "CW")
        XCTAssertEqual(s?.active, true)
    }

    func testParseSlicePartialUpdate() {
        // Flex sends deltas; absent keys must stay nil so the driver merges.
        let s = FlexRadioDriver.parseSlice("slice 0 RF_frequency=7.040000")
        XCTAssertEqual(s?.index, 0)
        XCTAssertEqual(s?.frequencyHz, 7_040_000)
        XCTAssertNil(s?.rawMode)
        XCTAssertNil(s?.active)
    }

    func testParseSliceRejectsOtherStatus() {
        XCTAssertNil(FlexRadioDriver.parseSlice("interlock state=READY"))
        XCTAssertNil(FlexRadioDriver.parseSlice(""))
    }

    func testParseInterlockState() {
        XCTAssertEqual(
            FlexRadioDriver.parseInterlockTransmitting("interlock state=TRANSMITTING reason= source="),
            true
        )
        XCTAssertEqual(FlexRadioDriver.parseInterlockTransmitting("interlock state=RECEIVE"), false)
        XCTAssertEqual(FlexRadioDriver.parseInterlockTransmitting("interlock state=READY tx_allowed=1"), false)
        XCTAssertNil(FlexRadioDriver.parseInterlockTransmitting("slice 0 mode=CW"))
    }

    func testParseCWXSpeed() {
        XCTAssertEqual(FlexRadioDriver.parseCWXSpeed("cwx delay=0 wpm=28 qsk_enabled=1"), 28)
        XCTAssertNil(FlexRadioDriver.parseCWXSpeed("cwx erase=1"))
        XCTAssertNil(FlexRadioDriver.parseCWXSpeed("slice 0 wpm=28"))
    }

    // MARK: Mode mapping

    func testFlexToAppModeMapping() {
        XCTAssertEqual(FlexRadioDriver.appRawMode(flexMode: "CW"), "CW")
        XCTAssertEqual(FlexRadioDriver.appRawMode(flexMode: "USB"), "USB")
        XCTAssertEqual(FlexRadioDriver.appRawMode(flexMode: "LSB"), "LSB")
        XCTAssertEqual(FlexRadioDriver.appRawMode(flexMode: "DIGU"), "RTTY")
        XCTAssertEqual(FlexRadioDriver.appRawMode(flexMode: "DIGL"), "RTTY")
        XCTAssertEqual(FlexRadioDriver.appRawMode(flexMode: "RTTY"), "RTTY")
        XCTAssertEqual(FlexRadioDriver.appRawMode(flexMode: "rtty"), "RTTY")
        XCTAssertEqual(FlexRadioDriver.appRawMode(flexMode: "AM"), "AM")
    }

    func testAppToFlexModeMapping() {
        // SSB resolves by frequency: USB at/above 10 MHz, LSB below.
        XCTAssertEqual(FlexRadioDriver.flexMode(forAppMode: "SSB", frequencyHz: 14_200_000), "USB")
        XCTAssertEqual(FlexRadioDriver.flexMode(forAppMode: "SSB", frequencyHz: 7_200_000), "LSB")
        XCTAssertEqual(FlexRadioDriver.flexMode(forAppMode: "CW", frequencyHz: 14_040_000), "CW")
        XCTAssertEqual(FlexRadioDriver.flexMode(forAppMode: "RTTY", frequencyHz: 14_080_000), "RTTY")
        XCTAssertEqual(FlexRadioDriver.flexMode(forAppMode: "DIGI", frequencyHz: 14_074_000), "DIGU")
        XCTAssertEqual(FlexRadioDriver.flexMode(forAppMode: "USB", frequencyHz: 7_200_000), "USB")
        XCTAssertNil(FlexRadioDriver.flexMode(forAppMode: "???", frequencyHz: 14_000_000))
    }

    // MARK: Which modes a recording may key in (the gate, 2026-12-17)

    /// Every phone mode in the banked list
    /// (docs/research/flex_smartsdr_supported_modes.txt) reaches the app as
    /// one of its voice modes, through the driver's own parsing of a slice
    /// status line, and the app's gate lets a recording key in it: `usb`
    /// "Upper sideband", `lsb` "Lower sideband", `am` "Amplitude
    /// Modulation", `sam` "Synchronous Amplitude Modulation", `fm` "Narrow
    /// band frequency modulation (5kHz)", `nfm` "Narrow band frequency
    /// modulation (3kHz)". USB and LSB — the operator's SSB — exactly as
    /// before.
    func testEveryPhoneModeTheRadioReportsIsAVoiceMode() {
        for (radio, app) in [("USB", "USB"), ("LSB", "LSB"), ("usb", "USB"), ("lsb", "LSB"),
                             ("AM", "AM"), ("SAM", "AM"), ("FM", "FM"), ("NFM", "FM"), ("nfm", "FM")] {
            let (state, driver, _) = stateAfter("S1|slice 0 in_use=1 RF_frequency=14.250000 mode=\(radio) active=1\n")
            XCTAssertEqual(state?.rawMode, app, radio)
            XCTAssertEqual(state?.modeClass, .phone, radio)
            XCTAssertNil(RadioController.recordingModeReason(rawMode: state?.rawMode), radio)
            driver.stop()
        }
    }

    /// CW, the data modes — `digl`, `digu`, `rtty` — and `dfm` "Digital
    /// frequency modulation" are not phone, so a recording is refused in
    /// them. `fdv` (FreeDV, a waveform plugin) is digital voice, sent by the
    /// plugin, not a recording. `DSB` is not in the banked list at all: left
    /// as the radio says it, and refused.
    func testNoOtherModeTheRadioReportsIsAVoiceMode() {
        for radio in ["CW", "DIGU", "DIGL", "RTTY", "DFM", "FDV", "DSB"] {
            let (state, driver, _) = stateAfter("S1|slice 0 in_use=1 RF_frequency=14.250000 mode=\(radio) active=1\n")
            XCTAssertNotEqual(state?.modeClass, .phone, radio)
            XCTAssertNotNil(RadioController.recordingModeReason(rawMode: state?.rawMode), radio)
            driver.stop()
        }
    }

    /// Review G1: a slice whose mode the radio has not said yet is not
    /// published as USB — nothing is published until the mode comes, as the
    /// TCI driver does, so a recording is never let through on a guess.
    func testASliceWithNoModeYetIsNotPublished() {
        let mock = MockSerialTransport()
        let driver = FlexRadioDriver()
        nonisolated(unsafe) var states: [RadioState] = []
        driver.onStateChange = { states.append($0) }
        driver.start(transport: mock)
        // The mock delivers on the caller's thread, and the driver reads a
        // line as it arrives.
        mock.inject("S1|slice 0 in_use=1 RF_frequency=14.250000 active=1\n")
        XCTAssertEqual(states.map(\.rawMode), [], "nothing before the mode")
        mock.inject("S1|slice 0 mode=LSB\n")
        XCTAssertEqual(states.map(\.rawMode), ["LSB"], "and never a USB it was not in")
        XCTAssertEqual(states.first?.frequencyKHz, 14250, "the frequency comes with the mode")
        driver.stop()
    }

    /// What read the published USB before still works without it: typing
    /// SSB picks the sideband from the slice's own frequency, known before
    /// its mode (below 10 MHz, LSB).
    func testSSBBeforeTheModeIsKnownStillTakesTheSlicesFrequency() {
        let mock = MockSerialTransport()
        let driver = FlexRadioDriver()
        driver.start(transport: mock)
        mock.inject("S1|slice 0 in_use=1 RF_frequency=7.200000 active=1\n")  // read as it arrives
        driver.setMode(rawMode: "SSB")
        XCTAssertTrue(mock.allWritten.contains("slice set 0 mode=LSB"), mock.allWritten)
        driver.stop()
    }

    // MARK: Command builders

    func testCommandBuilders() {
        XCTAssertEqual(FlexRadioDriver.cmdTune(sliceIndex: 0, hz: 14_042_000), "slice tune 0 14.042000")
        XCTAssertEqual(FlexRadioDriver.cmdTune(sliceIndex: 1, hz: 7_040_500), "slice tune 1 7.040500")
        XCTAssertEqual(FlexRadioDriver.cmdSetMode(sliceIndex: 0, flexMode: "CW"), "slice set 0 mode=CW")
        // `cw wpm`, not `cwx wpm` — the API's own example is "C19|cw wpm 25",
        // printed identically on the cw and cwx pages. The x is the trap: it
        // is on every other CWX verb and not on this one.
        XCTAssertEqual(FlexRadioDriver.cmdKeyerSpeed(wpm: 28), "cw wpm 28")
        XCTAssertEqual(FlexRadioDriver.cmdKeyerSpeed(wpm: 99), "cw wpm 50", "clamped")
        XCTAssertEqual(FlexRadioDriver.cmdKeyerSpeed(wpm: 1), "cw wpm 8", "clamped")
        XCTAssertFalse(
            FlexRadioDriver.cmdKeyerSpeed(wpm: 28).hasPrefix("cwx"),
            "cwx wpm is not a command any Flex answers"
        )
        XCTAssertEqual(FlexRadioDriver.cmdSendCW("TU 73"), "cwx send \"TU 73\"")
        XCTAssertEqual(
            FlexRadioDriver.cmdSendCW("SAY \"HI\""), "cwx send \"SAY HI\"",
            "embedded quotes are stripped, not escaped"
        )
    }

    // MARK: Driver over a mock transport

    func testDriverSubscribesOnStart() {
        let mock = MockSerialTransport()
        let driver = FlexRadioDriver()
        driver.start(transport: mock)
        XCTAssertTrue(mock.allWritten.contains("sub slice all"))
        XCTAssertTrue(mock.allWritten.contains("sub tx all"))
        XCTAssertTrue(mock.allWritten.contains("sub cwx all"))
        driver.stop()
    }

    func testDriverPublishesStateFromStatusMessages() {
        let mock = MockSerialTransport()
        let driver = FlexRadioDriver()
        let got = expectation(description: "state delivered")
        nonisolated(unsafe) var received: RadioState?
        driver.onStateChange = { state in
            received = state
            if state.rawMode == "CW" { got.fulfill() }
        }
        driver.start(transport: mock)
        mock.inject("V1.4.0.0\n")
        mock.inject("H2C87D3E2\n")
        mock.inject("S2C87D3E2|slice 0 in_use=1 RF_frequency=14.042000 mode=CW active=1\n")
        wait(for: [got], timeout: 2)
        XCTAssertEqual(received?.frequencyKHz, 14042)
        XCTAssertEqual(received?.rawMode, "CW")
        XCTAssertEqual(received?.isTransmitting, false)
        driver.stop()
    }

    func testDriverHandlesFragmentedLines() {
        let mock = MockSerialTransport()
        let driver = FlexRadioDriver()
        let got = expectation(description: "state from fragments")
        driver.onStateChange = { _ in got.fulfill() }
        driver.start(transport: mock)
        mock.inject("S2C87D3E2|slice 0 in_use=1 RF_freq")
        mock.inject("uency=7.040000 mode=CW active=1\n")
        wait(for: [got], timeout: 2)
        driver.stop()
    }

    func testDriverTracksTransmitViaInterlock() {
        let mock = MockSerialTransport()
        let driver = FlexRadioDriver()
        nonisolated(unsafe) var states: [RadioState] = []
        let tx = expectation(description: "tx seen")
        driver.onStateChange = { state in
            states.append(state)
            if state.isTransmitting { tx.fulfill() }
        }
        driver.start(transport: mock)
        mock.inject("S1|slice 0 in_use=1 RF_frequency=14.042000 mode=CW active=1\n")
        mock.inject("S1|interlock state=TRANSMITTING reason=\n")
        wait(for: [tx], timeout: 2)
        XCTAssertEqual(states.last?.isTransmitting, true)
        XCTAssertEqual(states.last?.frequencyKHz, 14042, "TX flag merges into existing slice state")
        driver.stop()
    }

    /// A Flex has no key lines, so its own keyer is the only path (Article 11)
    /// — which makes `cw wpm` the *whole* mechanism for changing speed here.
    /// Asserted on the wire, since the builder being right does not prove the
    /// driver calls it.
    func testDriverEmitsTheKeyerSpeedCommandOnTheWire() {
        let mock = MockSerialTransport()
        let driver = FlexRadioDriver()
        driver.start(transport: mock)
        driver.setKeyerSpeed(wpm: 28)
        XCTAssertTrue(mock.allWritten.contains("cw wpm 28"), "wrote: \(mock.allWritten)")
        XCTAssertFalse(mock.allWritten.contains("cwx wpm"))
        driver.stop()
    }

    /// Speed has to reach a message already sending, so the setter forwards
    /// straight to the radio rather than waiting for the next `send`.
    func testInternalKeyerForwardsSpeedImmediately() {
        let mock = MockSerialTransport()
        let driver = FlexRadioDriver()
        driver.start(transport: mock)

        let keyer = RadioInternalKeyer(driver: driver, wpm: 24)
        keyer.send("CQ TEST DE KE5CW K")
        let beforeSpeedChange = mock.allWritten
        keyer.wpm = 30

        XCTAssertTrue(mock.allWritten.contains("cw wpm 30"))
        XCTAssertFalse(
            beforeSpeedChange.contains("cw wpm 30"),
            "the speed went out on the change, not queued behind the message"
        )
        keyer.abort()
        XCTAssertTrue(mock.allWritten.contains("cwx clear"))
        driver.stop()
    }

    func testDriverReportsKeyerSpeedChanges() {
        let mock = MockSerialTransport()
        let driver = FlexRadioDriver()
        nonisolated(unsafe) var wpms: [Int] = []
        let got = expectation(description: "wpm")
        driver.onKeyerSpeedChange = { wpm in
            wpms.append(wpm)
            got.fulfill()
        }
        driver.start(transport: mock)
        mock.inject("S1|cwx delay=0 wpm=25 qsk_enabled=1\n")
        wait(for: [got], timeout: 2)
        XCTAssertEqual(wpms, [25])
        driver.stop()
    }

    func testSetFrequencyPublishesOptimistically() {
        // SmartSDR does not echo status back to the client that commanded the
        // change — the driver must update its own state when it sends a tune.
        let mock = MockSerialTransport()
        let driver = FlexRadioDriver()
        nonisolated(unsafe) var received: [RadioState] = []
        let tuned = expectation(description: "optimistic state")
        driver.onStateChange = { state in
            received.append(state)
            if state.frequencyKHz == 14050 { tuned.fulfill() }
        }
        driver.start(transport: mock)
        mock.inject("S1|slice 0 in_use=1 RF_frequency=14.042000 mode=CW active=1\n")
        driver.setFrequency(hz: 14_050_000)   // no status echo injected
        wait(for: [tuned], timeout: 2)
        XCTAssertTrue(mock.allWritten.contains("slice tune 0 14.050000"))
        XCTAssertEqual(received.last?.frequencyKHz, 14050)
        XCTAssertEqual(received.last?.rawMode, "CW", "mode carried over")
        driver.stop()
    }

    func testSetModePublishesOptimistically() {
        let mock = MockSerialTransport()
        let driver = FlexRadioDriver()
        nonisolated(unsafe) var received: RadioState?
        let switched = expectation(description: "optimistic mode")
        driver.onStateChange = { state in
            received = state
            if state.rawMode == "USB" { switched.fulfill() }
        }
        driver.start(transport: mock)
        mock.inject("S1|slice 0 in_use=1 RF_frequency=14.242000 mode=CW active=1\n")
        driver.setMode(rawMode: "SSB")   // 14.2 MHz → USB; no echo injected
        wait(for: [switched], timeout: 2)
        XCTAssertTrue(mock.allWritten.contains("slice set 0 mode=USB"))
        XCTAssertEqual(received?.rawMode, "USB")
        XCTAssertEqual(received?.frequencyKHz, 14242, "frequency carried over")
        driver.stop()
    }

    // MARK: RTTY is the radio's own RTTY mode, where the slice shows the
    // mark (docs/research/flex_rtty_mode.md; operator's instruction
    // 2026-12-10); the lower data mode keeps the mark 2125 Hz below the dial

    /// Feed one slice status line and return the state the driver published.
    private func stateAfter(_ line: String, then act: ((FlexRadioDriver) -> Void)? = nil)
        -> (RadioState?, FlexRadioDriver, MockSerialTransport) {
        let mock = MockSerialTransport()
        let driver = FlexRadioDriver()
        nonisolated(unsafe) var received: RadioState?
        let got = expectation(description: "state")
        got.assertForOverFulfill = false
        driver.onStateChange = { state in received = state; got.fulfill() }
        driver.start(transport: mock)
        mock.inject(line)
        wait(for: [got], timeout: 2)
        act?(driver)
        return (received, driver, mock)
    }

    /// The radio's answer to the command `body` on a serial-shaped mock.
    private func answer(_ mock: MockSerialTransport, _ body: String, code: String = "00000000") {
        guard let line = mock.written.first(where: { $0.hasPrefix("C") && $0.hasSuffix("|\(body)\n") }),
              let bar = line.firstIndex(of: "|"),
              let seq = Int(line[line.index(after: line.startIndex)..<bar]) else {
            return XCTFail("\(body) was never sent")
        }
        mock.inject("R\(seq)|\(code)|\n")
    }

    func testRTTYSelectsTheRadiosOwnRTTYMode() {
        let (state, driver, mock) = stateAfter(
            "S1|slice 0 in_use=1 RF_frequency=14.080000 mode=USB active=1\n") { $0.setMode(rawMode: "RTTY") }
        XCTAssertNotNil(state)
        XCTAssertTrue(mock.allWritten.contains("slice set 0 mode=RTTY"))
        XCTAssertFalse(mock.allWritten.contains("slice set 0 mode=DIGL"))
        XCTAssertFalse(mock.allWritten.contains("slice set 0 mode=DIGU"))
        answer(mock, "slice set 0 mode=RTTY")
        XCTAssertEqual(driver.rttyDialRelation, .markIsDial(audio: .lower))
        XCTAssertEqual(driver.rttyTones, .lowerSideband, "no mark or shift reported: the stated defaults")
        driver.stop()
    }

    /// WSJT-X asking for `RTTY-R` through the Commander relay reaches the
    /// driver as RTTY, so it now selects the radio's own RTTY mode (changed
    /// 2026-12-10 with typed `RTTY`, on the operator's instruction; it was
    /// the lower data mode).
    func testWSJTXsRTTYRSelectsTheRadiosOwnRTTYMode() {
        let (_, driver, mock) = stateAfter(
            "S1|slice 0 in_use=1 RF_frequency=14.080000 mode=USB active=1\n") {
                $0.setMode(rawMode: CommanderMode.radioMode(for: "RTTY-R"))
            }
        XCTAssertTrue(mock.allWritten.contains("slice set 0 mode=RTTY"))
        XCTAssertFalse(mock.allWritten.contains("slice set 0 mode=DIGL"))
        XCTAssertFalse(mock.allWritten.contains("slice set 0 mode=DIGU"))
        answer(mock, "slice set 0 mode=RTTY")
        XCTAssertEqual(driver.rttyDialRelation, .markIsDial(audio: .lower))
        driver.stop()
    }

    /// The radio reporting its RTTY mode: logged as RTTY, the slice's
    /// frequency is the mark, and the audio taken as lower sideband (the
    /// open question in docs/research/flex_rtty_mode.md).
    func testRTTYModeStatusIsRTTYWithTheMarkAtTheDial() {
        let (state, driver, _) = stateAfter("S1|slice 0 in_use=1 RF_frequency=14.080000 mode=RTTY active=1\n")
        XCTAssertEqual(state?.rawMode, "RTTY")
        XCTAssertEqual(state?.frequencyHz, 14_080_000)
        XCTAssertEqual(driver.rttyDialRelation, .markIsDial(audio: .lower))
        XCTAssertEqual(driver.rttyTones, .lowerSideband)
        driver.stop()
    }

    /// The mark and shift the radio reports are what the driver states.
    func testRTTYModeTonesAreTheSlicesMarkAndShift() {
        let (_, driver, _) = stateAfter(
            "S1|slice 0 in_use=1 RF_frequency=14.080000 mode=RTTY rtty_mark=2125 rtty_shift=170 active=1\n")
        XCTAssertEqual(driver.rttyTones, RTTYTones(mark: 2125, space: 2295))
        XCTAssertEqual(driver.rttyDialRelation, .markIsDial(audio: .lower))
        driver.stop()
    }

    /// A mark or shift other than the tones the app makes: the driver says
    /// what the radio reports, and states no relation — the pane does not
    /// show and nothing is sent — rather than make tones the radio is not
    /// set for.
    func testANonDefaultMarkOrShiftStatesNoRelation() {
        let (_, driver, _) = stateAfter(
            "S1|slice 0 in_use=1 RF_frequency=14.080000 mode=RTTY rtty_mark=915 rtty_shift=170 active=1\n")
        XCTAssertEqual(driver.rttyTones, RTTYTones(mark: 915, space: 1085))
        XCTAssertNil(driver.rttyDialRelation)
        driver.stop()
        let (_, wide, _) = stateAfter(
            "S1|slice 0 in_use=1 RF_frequency=14.080000 mode=RTTY rtty_mark=2125 rtty_shift=850 active=1\n")
        XCTAssertEqual(wide.rttyTones, RTTYTones(mark: 2125, space: 2975))
        XCTAssertNil(wide.rttyDialRelation)
        wide.stop()
    }

    /// The mark changed on the radio with nothing else moving: the app is
    /// told (a state report) so it reads the relation again.
    func testAMarkChangeAloneIsReported() {
        let mock = MockSerialTransport()
        let driver = FlexRadioDriver()
        nonisolated(unsafe) var reports = 0
        let twice = expectation(description: "two reports")
        driver.onStateChange = { _ in
            reports += 1
            if reports == 2 { twice.fulfill() }
        }
        driver.start(transport: mock)
        mock.inject("S1|slice 0 in_use=1 RF_frequency=14.080000 mode=RTTY active=1\n")
        mock.inject("S1|slice 0 rtty_mark=915\n")
        wait(for: [twice], timeout: 2)
        XCTAssertNil(driver.rttyDialRelation)
        driver.stop()
    }

    /// Hand-picked DIGL still works as before; going from it to the RTTY
    /// mode at the same frequency is reported, so the app re-reads the
    /// relation and the shown number stops being dial − 2125.
    func testFromTheLowerDataModeToRTTYModeTheRelationChanges() {
        let (_, driver, mock) = stateAfter(
            "S1|slice 0 in_use=1 RF_frequency=14.080000 mode=DIGL active=1\n") { $0.setMode(rawMode: "RTTY") }
        XCTAssertTrue(mock.allWritten.contains("slice set 0 mode=RTTY"))
        answer(mock, "slice set 0 mode=RTTY")
        XCTAssertEqual(driver.rttyDialRelation, .markIsDial(audio: .lower))
        driver.stop()
    }

    func testDIGIStillSelectsTheUpperDataMode() {
        let (_, driver, mock) = stateAfter(
            "S1|slice 0 in_use=1 RF_frequency=14.074000 mode=USB active=1\n") { $0.setMode(rawMode: "DIGI") }
        XCTAssertTrue(mock.allWritten.contains("slice set 0 mode=DIGU"))
        XCTAssertNil(driver.rttyDialRelation, "FT8 on the upper data mode is not RTTY's relation")
        driver.stop()
    }

    func testLowerDataModeStatusIsRTTYWithLowerSideband() {
        let (state, driver, _) = stateAfter("S1|slice 0 in_use=1 RF_frequency=14.080000 mode=DIGL active=1\n")
        XCTAssertEqual(state?.rawMode, "RTTY", "what a QSO is logged with is unchanged")
        XCTAssertEqual(state?.dataSideband, .lower)
        XCTAssertEqual(driver.rttyDialRelation, .markBelowDial(hz: 2125))
        XCTAssertEqual(driver.rttyTones, .lowerSideband)
        driver.stop()
    }

    func testUpperDataModeStatusIsRTTYWithUpperSidebandAndNoRelation() {
        let (state, driver, _) = stateAfter("S1|slice 0 in_use=1 RF_frequency=14.074000 mode=DIGU active=1\n")
        XCTAssertEqual(state?.rawMode, "RTTY", "what a QSO is logged with is unchanged")
        XCTAssertEqual(state?.dataSideband, .upper)
        XCTAssertNil(driver.rttyDialRelation)
        driver.stop()
    }

    func testNoRelationOutsideTheDataModes() {
        for mode in ["CW", "USB", "LSB"] {
            let (state, driver, _) = stateAfter("S1|slice 0 in_use=1 RF_frequency=14.040000 mode=\(mode) active=1\n")
            XCTAssertNil(state?.dataSideband, mode)
            XCTAssertNil(driver.rttyDialRelation, mode)
            driver.stop()
        }
    }

    func testLeavingTheDataModeClearsTheRelation() {
        let (_, driver, mock) = stateAfter(
            "S1|slice 0 in_use=1 RF_frequency=14.080000 mode=DIGL active=1\n") { $0.setMode(rawMode: "CW") }
        XCTAssertTrue(mock.allWritten.contains("slice set 0 mode=CW"))
        XCTAssertNil(driver.rttyDialRelation)
        driver.stop()
    }

    /// Only RTTY selects the radio's RTTY mode; the other data words stay
    /// on the upper data mode or select nothing.
    func testOnlyRTTYSelectsTheRadiosOwnRTTYMode() {
        for mode in ["DIGI", "FT8", "PSK31"] {
            XCTAssertNotEqual(FlexRadioDriver.flexMode(forAppMode: mode, frequencyHz: 14_080_000), "RTTY")
        }
    }

    /// With the radio's mark or shift not the app's, the driver says what
    /// to change, from the values the radio reported; with them right, or
    /// outside the RTTY mode, it says nothing.
    func testANonDefaultMarkStatesWhatToSetOnTheRadio() {
        let (_, driver, _) = stateAfter(
            "S1|slice 0 in_use=1 RF_frequency=14.080000 mode=RTTY rtty_mark=915 rtty_shift=170 active=1\n")
        XCTAssertEqual(driver.rttyUnreadyReason,
                       "The radio's RTTY Mark is 915 Hz and Shift 170 Hz; this app's modem needs Mark 2125 and Shift 170 — set them on the radio.")
        driver.stop()
        let (_, right, _) = stateAfter("S1|slice 0 in_use=1 RF_frequency=14.080000 mode=RTTY active=1\n")
        XCTAssertNil(right.rttyUnreadyReason)
        right.stop()
        let (_, digl, _) = stateAfter(
            "S1|slice 0 in_use=1 RF_frequency=14.080000 mode=DIGL rtty_mark=915 active=1\n")
        XCTAssertNil(digl.rttyUnreadyReason, "DIGL makes its own tones whatever the radio's RTTY mark")
        digl.stop()
    }

    // MARK: A refused mode command

    /// Every state the driver publishes, in order.
    private final class StateLog: @unchecked Sendable {
        private let lock = NSLock()
        private var states: [RadioState] = []
        func append(_ state: RadioState) { lock.withLock { states.append(state) } }
        var all: [RadioState] { lock.withLock { states } }
    }

    private func connectedLogging() -> (FlexRadioDriver, MockNetworkTransport, StateLog) {
        let (driver, transport, _) = connectedDriver()
        let log = StateLog()
        driver.onStateChange = { log.append($0) }
        return (driver, transport, log)
    }

    /// The radio refuses `mode=RTTY`: the slice is put back as it was (USB),
    /// the relation goes with it, nothing is keyed and nothing more is sent.
    func testARefusedRTTYModeCommandPutsTheModeBack() {
        let (driver, transport, log) = connectedLogging()
        defer { driver.stop() }
        driver.setMode(rawMode: "RTTY")
        XCTAssertEqual(log.all.last?.rawMode, "RTTY", "precondition: shown at once")
        XCTAssertNil(driver.rttyDialRelation, "precondition: no relation while the command is out")
        transport.reply(to: "slice set 0 mode=RTTY", code: "50000016", message: "")
        XCTAssertEqual(log.all.last?.rawMode, "USB")
        XCTAssertNil(log.all.last?.dataSideband)
        XCTAssertNil(driver.rttyDialRelation)
        XCTAssertEqual(driver.rttyUnreadyReason,
                       FlexRadioDriver.refusedRTTYReason(code: 0x5000_0016), "fix round 2: the operator is told")
        XCTAssertEqual(transport.commands, ["slice set 0 mode=RTTY"], "nothing keyed, nothing further sent")
    }

    /// From the lower data mode: a refusal puts DIGL and its relation back.
    func testARefusedModeCommandFromDIGLPutsDIGLBack() {
        let (driver, transport, log) = connectedLogging()
        defer { driver.stop() }
        transport.feed("S0|slice 0 mode=DIGL\n")
        driver.setMode(rawMode: "RTTY")
        transport.reply(to: "slice set 0 mode=RTTY", code: "50000016", message: "")
        XCTAssertEqual(log.all.last?.dataSideband, .lower)
        XCTAssertEqual(driver.rttyDialRelation, .markBelowDial(hz: 2125))
    }

    /// Any mode, not only RTTY: a refused `mode=CW` puts USB back.
    func testARefusedModeCommandOfAnyModePutsTheModeBack() {
        let (driver, transport, log) = connectedLogging()
        defer { driver.stop() }
        driver.setMode(rawMode: "CW")
        transport.reply(to: "slice set 0 mode=CW", code: "50000016", message: "")
        XCTAssertEqual(log.all.last?.rawMode, "USB")
    }

    func testAnAcceptedModeCommandStays() {
        let (driver, transport, log) = connectedLogging()
        defer { driver.stop() }
        driver.setMode(rawMode: "RTTY")
        transport.reply(to: "slice set 0 mode=RTTY", code: "00000000", message: "")
        XCTAssertEqual(log.all.last?.rawMode, "RTTY")
        XCTAssertEqual(driver.rttyDialRelation, .markIsDial(audio: .lower))
    }

    /// The radio's status for the slice with another mode while the command
    /// is out does not settle it (fix round 3: it may be the radio before it
    /// took the command): the relation stays withheld and the reply decides
    /// — here a refusal, so the status line's mode.
    func testTheSlicesStatusWithAnotherModeLeavesTheReplyToDecide() {
        let (driver, transport, log) = connectedLogging()
        defer { driver.stop() }
        driver.setMode(rawMode: "RTTY")
        transport.feed("S0|slice 0 mode=USB\n")
        XCTAssertNil(driver.rttyDialRelation)
        transport.reply(to: "slice set 0 mode=RTTY", code: "50000016", message: "")
        XCTAssertEqual(log.all.last?.rawMode, "USB")
        XCTAssertEqual(driver.rttyDialRelation, nil)
    }

    // MARK: Fix round 2 — the relation waits for the radio

    /// Typed RTTY, a play requested before the radio answers: no relation,
    /// so the app reports not ready and keys nothing; nothing but the mode
    /// command is on the wire. The answer states the relation, and a play
    /// then keys as before.
    func testNoRelationUntilTheRadioAnswersTheModeCommand() {
        let (driver, transport, log) = connectedLogging()
        defer { driver.stop() }
        driver.setMode(rawMode: "RTTY")
        XCTAssertEqual(log.all.last?.rawMode, "RTTY", "the mode field does not wait")
        XCTAssertNil(driver.rttyDialRelation)
        XCTAssertNil(driver.rttyUnreadyReason, "a command out is not the operator's to fix")
        XCTAssertEqual(transport.commands, ["slice set 0 mode=RTTY"])
        XCTAssertFalse(transport.commands.contains("xmit 1"))
        transport.reply(to: "slice set 0 mode=RTTY", code: "0", message: "")
        XCTAssertEqual(driver.rttyDialRelation, .markIsDial(audio: .lower))
        XCTAssertEqual(log.all.last?.rawMode, "RTTY")
    }

    /// The radio's status line carrying the commanded mode states the
    /// relation too, with no reply.
    func testTheSlicesStatusWithTheCommandedModeStatesTheRelation() {
        let (driver, transport, _) = connectedLogging()
        defer { driver.stop() }
        driver.setMode(rawMode: "RTTY")
        XCTAssertNil(driver.rttyDialRelation)
        transport.feed("S0|slice 0 mode=RTTY\n")
        XCTAssertEqual(driver.rttyDialRelation, .markIsDial(audio: .lower))
    }

    /// DIGL by hand, then RTTY typed: while it is out the DIGL relation is
    /// withdrawn too — the radio may already be changing mode.
    func testFromDIGLTheRelationWaitsForTheAnswer() {
        let (driver, transport, _) = connectedLogging()
        defer { driver.stop() }
        transport.feed("S0|slice 0 mode=DIGL\n")
        XCTAssertEqual(driver.rttyDialRelation, .markBelowDial(hz: 2125))
        driver.setMode(rawMode: "RTTY")
        XCTAssertNil(driver.rttyDialRelation)
        transport.reply(to: "slice set 0 mode=RTTY", code: "0", message: "")
        XCTAssertEqual(driver.rttyDialRelation, .markIsDial(audio: .lower))
    }

    /// Two commands out, the reply to the n-th command.
    private func twoCommands(_ first: String, _ second: String)
        -> (FlexRadioDriver, MockNetworkTransport, StateLog) {
        let (driver, transport, log) = connectedLogging()
        driver.setMode(rawMode: first)
        driver.setMode(rawMode: second)
        return (driver, transport, log)
    }

    /// RTTY typed twice, both refused: the mode the radio is known to be
    /// in (USB) comes back — not the first command's unconfirmed RTTY.
    func testTwoRefusedCommandsPutTheKnownModeBack() {
        let (driver, transport, log) = twoCommands("RTTY", "RTTY")
        defer { driver.stop() }
        let first = transport.seq(of: "slice set 0 mode=RTTY")!
        transport.feed("R\(first)|50000016|\n")
        XCTAssertNil(driver.rttyDialRelation, "the second is still out")
        transport.feed("R\(first + 1)|50000016|\n")
        XCTAssertEqual(log.all.last?.rawMode, "USB")
        XCTAssertNil(driver.rttyDialRelation)
    }

    /// The first accepted, the second refused: the first's mode.
    func testFirstAcceptedSecondRefusedLeavesTheFirstsMode() {
        let (driver, transport, log) = twoCommands("RTTY", "CW")
        defer { driver.stop() }
        transport.reply(to: "slice set 0 mode=RTTY", code: "0", message: "")
        XCTAssertNil(driver.rttyDialRelation, "CW is still out")
        transport.reply(to: "slice set 0 mode=CW", code: "50000016", message: "")
        XCTAssertEqual(log.all.last?.rawMode, "RTTY")
        XCTAssertEqual(driver.rttyDialRelation, .markIsDial(audio: .lower))
    }

    /// The first refused, the second accepted: the second's mode.
    func testFirstRefusedSecondAcceptedLeavesTheSecondsMode() {
        let (driver, transport, log) = twoCommands("CW", "RTTY")
        defer { driver.stop() }
        transport.reply(to: "slice set 0 mode=CW", code: "50000016", message: "")
        XCTAssertEqual(log.all.last?.rawMode, "RTTY", "still showing the latest command out")
        XCTAssertNil(driver.rttyDialRelation)
        transport.reply(to: "slice set 0 mode=RTTY", code: "0", message: "")
        XCTAssertEqual(log.all.last?.rawMode, "RTTY")
        XCTAssertEqual(driver.rttyDialRelation, .markIsDial(audio: .lower))
    }

    /// Replies out of the order sent: matched by sequence number. The later
    /// command accepted first, then the earlier one accepted late: the
    /// later stands.
    func testRepliesOutOfOrderAreMatchedBySequence() {
        let (driver, transport, log) = twoCommands("CW", "RTTY")
        defer { driver.stop() }
        transport.reply(to: "slice set 0 mode=RTTY", code: "0", message: "")
        XCTAssertNil(driver.rttyDialRelation, "CW is still out")
        transport.reply(to: "slice set 0 mode=CW", code: "0", message: "")
        XCTAssertEqual(log.all.last?.rawMode, "RTTY")
        XCTAssertEqual(driver.rttyDialRelation, .markIsDial(audio: .lower))
    }

    /// A refused RTTY mode tells the operator so, with the code — not
    /// "type RTTY", which would be refused again; cleared by the radio's
    /// next status line with a mode, or the next mode command.
    func testARefusedRTTYModeSaysSo() {
        let (driver, transport, _) = connectedLogging()
        defer { driver.stop() }
        driver.setMode(rawMode: "RTTY")
        transport.reply(to: "slice set 0 mode=RTTY", code: "50000016", message: "")
        XCTAssertEqual(driver.rttyUnreadyReason,
                       "The radio refused its RTTY mode (0x50000016). Select RTTY or DIGL on the radio.")
        transport.feed("S0|slice 0 mode=USB\n")
        XCTAssertNil(driver.rttyUnreadyReason, "cleared by the radio's status line")
        transport.clearWritten()
        driver.setMode(rawMode: "RTTY")
        transport.feed("R\(transport.seq(of: "slice set 0 mode=RTTY")!)|50000016|\n")
        XCTAssertNotNil(driver.rttyUnreadyReason)
        driver.setMode(rawMode: "CW")
        XCTAssertNil(driver.rttyUnreadyReason, "cleared by the next mode command")
    }

    // MARK: Fix round 3 — a stale status line does not settle a command

    /// DIGL, RTTY commanded, a status line still saying DIGL, then the
    /// radio accepts: the RTTY mode and its relation — not DIGL's.
    func testAStaleStatusThenAcceptanceIsTheCommandedMode() {
        let (driver, transport, log) = connectedLogging()
        defer { driver.stop() }
        transport.feed("S0|slice 0 mode=DIGL\n")
        driver.setMode(rawMode: "RTTY")
        transport.feed("S0|slice 0 mode=DIGL\n")
        XCTAssertNil(driver.rttyDialRelation, "still out: withheld")
        transport.reply(to: "slice set 0 mode=RTTY", code: "0", message: "")
        XCTAssertEqual(log.all.last?.rawMode, "RTTY")
        XCTAssertEqual(driver.rttyDialRelation, .markIsDial(audio: .lower))
    }

    /// RTTY commanded from DIGL, a stale DIGL status, then a refusal: the
    /// mode the status line gave, its relation, and the refusal reason.
    func testAStaleStatusThenRefusalIsTheStatusLinesMode() {
        let (driver, transport, log) = connectedLogging()
        defer { driver.stop() }
        driver.setMode(rawMode: "RTTY")
        transport.feed("S0|slice 0 mode=USB\n")
        transport.reply(to: "slice set 0 mode=RTTY", code: "50000016", message: "")
        XCTAssertEqual(log.all.last?.rawMode, "USB")
        XCTAssertNil(driver.rttyDialRelation)
        XCTAssertEqual(driver.rttyUnreadyReason, FlexRadioDriver.refusedRTTYReason(code: 0x5000_0016))
    }

    /// A status line with the commanded mode settles it; a late zero reply
    /// changes nothing.
    func testAStatusWithTheNewModeThenALateReplyChangesNothing() {
        let (driver, transport, log) = connectedLogging()
        defer { driver.stop() }
        driver.setMode(rawMode: "RTTY")
        transport.feed("S0|slice 0 mode=RTTY\n")
        let count = log.all.count
        transport.reply(to: "slice set 0 mode=RTTY", code: "0", message: "")
        XCTAssertEqual(log.all.count, count)
        XCTAssertEqual(driver.rttyDialRelation, .markIsDial(audio: .lower))
    }

    /// RTTY then CW commanded, a stale RTTY status in between: CW accepted
    /// leaves CW with no RTTY relation; CW refused, RTTY accepted, leaves
    /// RTTY.
    func testTwoCommandsWithAStaleStatusBetween() {
        let (driver, transport, log) = twoCommands("RTTY", "CW")
        defer { driver.stop() }
        transport.feed("S0|slice 0 mode=USB\n")
        XCTAssertNil(driver.rttyDialRelation)
        transport.reply(to: "slice set 0 mode=RTTY", code: "0", message: "")
        transport.reply(to: "slice set 0 mode=CW", code: "0", message: "")
        XCTAssertEqual(log.all.last?.rawMode, "CW")
        XCTAssertNil(driver.rttyDialRelation)

        let (other, wire, otherLog) = twoCommands("RTTY", "CW")
        defer { other.stop() }
        wire.feed("S0|slice 0 mode=USB\n")
        wire.reply(to: "slice set 0 mode=RTTY", code: "0", message: "")
        wire.reply(to: "slice set 0 mode=CW", code: "50000016", message: "")
        XCTAssertEqual(otherLog.all.last?.rawMode, "RTTY")
        XCTAssertEqual(other.rttyDialRelation, .markIsDial(audio: .lower))
    }

    /// Out of order: the second RTTY refused first, the first then
    /// accepted — the relation, and no refusal reason beside it.
    func testALaterAcceptedRTTYModeClearsTheRefusal() {
        let (driver, transport, _) = twoCommands("RTTY", "RTTY")
        defer { driver.stop() }
        let first = transport.seq(of: "slice set 0 mode=RTTY")!
        transport.feed("R\(first + 1)|50000016|\n")
        transport.feed("R\(first)|00000000|\n")
        XCTAssertEqual(driver.rttyDialRelation, .markIsDial(audio: .lower))
        XCTAssertNil(driver.rttyUnreadyReason)
    }

    /// A refused CW is not the RTTY mode's refusal: no reason stated.
    func testARefusedOtherModeStatesNoReason() {
        let (driver, transport, _) = connectedLogging()
        defer { driver.stop() }
        driver.setMode(rawMode: "CW")
        transport.reply(to: "slice set 0 mode=CW", code: "50000016", message: "")
        XCTAssertNil(driver.rttyUnreadyReason)
    }

    /// The driver never writes the operator's mark or shift.
    func testTheDriverNeverWritesTheMarkOrShift() {
        let (_, driver, mock) = stateAfter(
            "S1|slice 0 in_use=1 RF_frequency=14.080000 mode=USB active=1\n") { $0.setMode(rawMode: "RTTY") }
        XCTAssertFalse(mock.allWritten.contains("rtty_mark"))
        XCTAssertFalse(mock.allWritten.contains("rtty_shift"))
        driver.stop()
    }

    /// In the RTTY mode the number the app shows is the slice's, and a QSY
    /// sends the number asked for — no 2125 Hz arithmetic anywhere.
    func testInRTTYModeAQSYSendsTheMarkAsTheSliceFrequency() throws {
        let (_, driver, mock) = stateAfter(
            "S1|slice 0 in_use=1 RF_frequency=14.080000 mode=RTTY active=1\n") { $0.setFrequency(hz: 14_085_000) }
        defer { driver.stop() }
        XCTAssertTrue(mock.allWritten.contains("slice tune 0 14.085000"))
        let relation = try XCTUnwrap(driver.rttyDialRelation)
        XCTAssertEqual(RadioController.markHz(dialHz: 14_085_000, relation: relation), 14_085_000)
        XCTAssertEqual(RadioController.dialHz(markHz: 14_085_000, relation: relation), 14_085_000)
    }

    func testDriverIgnoresInactiveSliceForState() {
        let mock = MockSerialTransport()
        let driver = FlexRadioDriver()
        nonisolated(unsafe) var received: RadioState?
        let got = expectation(description: "active slice state")
        driver.onStateChange = { state in
            received = state
            if state.frequencyKHz == 14042 { got.fulfill() }
        }
        driver.start(transport: mock)
        // Slice 1 is inactive — its updates must not become the app state.
        mock.inject("S1|slice 1 in_use=1 RF_frequency=21.030000 mode=USB active=0\n")
        mock.inject("S1|slice 0 in_use=1 RF_frequency=14.042000 mode=CW active=1\n")
        wait(for: [got], timeout: 2)
        XCTAssertEqual(received?.frequencyKHz, 14042)
        driver.stop()
    }

    // MARK: Transmit audio over DAX (docs/research/voice_transports.md)

    /// A TCP-shaped mock: records every `C<seq>|<body>` write, answers on
    /// request, and names a host so the driver can open its UDP channel.
    final class MockNetworkTransport: NetworkTransport, @unchecked Sendable {
        var isOpen = true
        var onReceive: (@Sendable (Data) -> Void)?
        let hostName = "10.0.0.5"
        let port: UInt16 = 4992
        private let lock = NSLock()
        private var lines: [String] = []
        private var hook: (body: String, run: @Sendable () -> Void)?

        func open(baudRate: Int) throws {}
        func close() { isOpen = false }
        func set(line: SerialLine, active: Bool) {}
        func write(_ data: Data) {
            let line = String(data: data, encoding: .utf8) ?? ""
            // A hook armed for this command runs before the command is
            // recorded — on the writer's thread, as a stop from another
            // thread would land just before the write reached the wire.
            let run: (@Sendable () -> Void)? = lock.withLock {
                guard let hook, line.hasSuffix("|\(hook.body)\n") else { return nil }
                self.hook = nil
                return hook.run
            }
            run?()
            lock.withLock { lines.append(line) }
        }

        /// Run `action` once, just before the first write of `body`.
        func beforeWriting(_ body: String, _ action: @escaping @Sendable () -> Void) {
            lock.withLock { hook = (body, action) }
        }

        /// The command bodies, in order — "C12|xmit 1\n" → "xmit 1".
        var commands: [String] {
            lock.withLock {
                lines.compactMap { line in
                    guard line.hasPrefix("C"), let bar = line.firstIndex(of: "|") else { return nil }
                    return String(line[line.index(after: bar)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                }
            }
        }

        /// The sequence number of the first write whose body is `command`.
        func seq(of command: String) -> Int? {
            lock.withLock {
                for line in lines {
                    guard line.hasPrefix("C"), let bar = line.firstIndex(of: "|") else { continue }
                    let body = String(line[line.index(after: bar)...]).trimmingCharacters(in: .whitespacesAndNewlines)
                    if body == command { return Int(line[line.index(after: line.startIndex)..<bar]) }
                }
                return nil
            }
        }

        func clearWritten() { lock.withLock { lines.removeAll() } }
        func feed(_ line: String) { onReceive?(Data(line.utf8)) }
        /// The radio's reply to `command`: `R<seq>|<code>|<message>`.
        func reply(to command: String, code: String, message: String) {
            guard let seq = seq(of: command) else { return XCTFail("\(command) was never sent") }
            feed("R\(seq)|\(code)|\(message)\n")
        }
    }

    /// The driver's one UDP socket: records what it sends, and `deliver`
    /// stands in for a datagram arriving from the radio. Opens nothing.
    final class FakeUDP: UDPReceiving, @unchecked Sendable {
        let localPort: UInt16 = 51234
        let localDescription = "10.0.0.7:51234"
        var sendFailures: (count: Int, lastErrno: Int32?) { (0, nil) }
        private let lock = NSLock()
        private var stored: [Data] = []
        private var handler: (@Sendable (Data) -> Void)?
        private var closedCount = 0
        var closed: Int { lock.withLock { closedCount } }
        var sent: [Data] { lock.withLock { stored } }
        var onDatagram: (@Sendable (Data) -> Void)? {
            get { lock.withLock { handler } }
            set { lock.withLock { handler = newValue } }
        }
        private var failureHandler: (@Sendable (String) -> Void)?
        var onReadFailure: (@Sendable (String) -> Void)? {
            get { lock.withLock { failureHandler } }
            set { lock.withLock { failureHandler = newValue } }
        }
        func send(_ data: Data) { lock.withLock { stored.append(data) } }
        func close() { lock.withLock { closedCount += 1 } }
        func deliver(_ data: Data) { onDatagram?(data) }
        /// The socket's read failing by itself, as the kernel would make it.
        func failRead(_ reason: String) { onReadFailure?(reason) }
    }

    final class Events: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: [TransmitAudioEvent] = []
        private var numbers: [Int] = []
        var all: [TransmitAudioEvent] { lock.withLock { stored } }
        /// The play number each event named, where the test recorded it.
        var plays: [Int] { lock.withLock { numbers } }
        func append(_ e: TransmitAudioEvent) { lock.withLock { stored.append(e) } }
        func append(_ play: Int, _ e: TransmitAudioEvent) {
            lock.withLock { stored.append(e); numbers.append(play) }
        }
    }

    /// A driver started against the mock, with the prologue, an active TX
    /// slice on DAX channel 0 and DAX off — the state a Flex on SSB is in.
    private func connectedDriver(makeUDP: FakeUDP = FakeUDP()) -> (FlexRadioDriver, MockNetworkTransport, FakeUDP) {
        let transport = MockNetworkTransport()
        let driver = FlexRadioDriver()
        driver.makeUDPSocket = { host, port in
            XCTAssertEqual(host, "10.0.0.5")
            XCTAssertEqual(port, 4991)
            return makeUDP
        }
        driver.start(transport: transport)
        transport.feed("V1.4.0.0\n")
        transport.feed("H1A2B3C4\n")
        transport.feed("S0|slice 0 in_use=1 RF_frequency=14.250000 mode=USB active=1 tx=1 dax=0\n")
        transport.feed("S0|transmit dax=0 rfpower=50\n")
        transport.clearWritten()
        return (driver, transport, makeUDP)
    }

    /// 256 frames at 24 kHz — two packets of clip between the lead and tail.
    private let clip = VoiceAudio(sampleRate: 24_000, samples: [Float](repeating: 0.1, count: 256))

    /// Feed the reply to the create and the `tx=1` status for our stream.
    private func confirmStream(_ transport: MockNetworkTransport, id: String = "0x84000001") {
        transport.reply(to: FlexRadioDriver.cmdStreamCreateDAXTX, code: "0", message: id)
        transport.feed("S1A2B3C4|stream \(id) type=dax_tx client_handle=0x1A2B3C4 tx=1\n")
    }

    /// Wait until the streamer has finished (or failed) — bounded.
    private func waitForTerminal(_ events: Events, timeout: TimeInterval = 5) {
        let e = expectation(description: "terminal event")
        DispatchQueue.global().async {
            let deadline = Date().addingTimeInterval(timeout)
            while Date() < deadline {
                if events.all.contains(where: { $0 == .finished || $0 == .stopped || { if case .failed = $0 { return true }; return false }($0) }) {
                    e.fulfill(); return
                }
                usleep(10_000)
            }
        }
        wait(for: [e], timeout: timeout + 1)
    }

    func testStartSubscribesToDAX() {
        let transport = MockNetworkTransport()
        let driver = FlexRadioDriver()
        driver.start(transport: transport)
        XCTAssertTrue(transport.commands.contains("sub dax all"))
        driver.stop()
    }

    func testNoSocketUntilTheFirstPlay() {
        let transport = MockNetworkTransport()
        let driver = FlexRadioDriver()
        nonisolated(unsafe) var made = 0
        driver.makeUDPSocket = { _, _ in made += 1; return FakeUDP() }
        driver.start(transport: transport)
        transport.feed("H1A2B3C4\n")
        XCTAssertEqual(made, 0)
        XCTAssertFalse(transport.commands.contains { $0.hasPrefix("client udpport") })
        XCTAssertFalse(transport.commands.contains { $0.hasPrefix("stream create") })
        driver.stop()
    }

    func testFirstPlaySetsUpTheStreamThenKeysStreamsAndUnkeys() {
        let (driver, transport, udp) = connectedDriver()
        let events = Events()
        driver.onTransmitAudioEvent = { events.append($1) }
        driver.transmitAudio(clip, play: 1)
        XCTAssertEqual(transport.commands,
                       ["client udpport 51234", "dax audio set 1 slice=0 tx=1", "stream create type=dax_tx"])
        XCTAssertTrue(events.all.isEmpty, "nothing keyed before the radio confirms")

        // The create is answered with the id; the driver then claims transmit
        // on that stream — the radio modulates only the dax_tx stream that
        // has `tx=1`, and drops packets from every other one.
        transport.reply(to: FlexRadioDriver.cmdStreamCreateDAXTX, code: "0", message: "0x84000001")
        XCTAssertEqual(transport.commands.last, "stream set 0x84000001 tx=1")
        XCTAssertFalse(transport.commands.contains("xmit 1"), "still nothing keyed: tx=1 not yet reported")
        transport.feed("S1A2B3C4|stream 0x84000001 type=dax_tx client_handle=0x1A2B3C4 tx=1\n")
        waitForTerminal(events)
        XCTAssertEqual(Array(transport.commands.suffix(4)),
                       ["transmit set dax=1", "xmit 1", "xmit 0", "transmit set dax=0"])
        XCTAssertEqual(events.all, [.started, .finished])
        // 120 ms lead ≈ 23 packets, 2 clip packets, 100 ms tail ≈ 19 packets.
        XCTAssertGreaterThan(udp.sent.count, 40)
        XCTAssertLessThan(udp.sent.count, 50)
        XCTAssertTrue(udp.sent.allSatisfy { $0.count == 1052 })
        // The transcript the operator can copy names what happened, in order.
        let transcript = driver.transmitAudioTranscript.joined(separator: "\n")
        XCTAssertTrue(transcript.contains("stream create type=dax_tx"), transcript)
        XCTAssertTrue(transcript.contains("tx=1"), transcript)
        XCTAssertTrue(transcript.contains("packets"), transcript)
        driver.stop()
    }

    /// The status line can carry the id and `tx=1` before the reply does; the
    /// claim is still sent exactly once, and only when `tx=1` has not been
    /// seen for our stream.
    func testClaimIsSentOnceEvenWhenTheStatusArrivesFirst() {
        let (driver, transport, _) = connectedDriver()
        let events = Events()
        driver.onTransmitAudioEvent = { events.append($1) }
        driver.transmitAudio(clip, play: 1)
        transport.feed("S1A2B3C4|stream 0x84000001 type=dax_tx client_handle=0x1A2B3C4 tx=0\n")
        transport.reply(to: FlexRadioDriver.cmdStreamCreateDAXTX, code: "0", message: "0x84000001")
        XCTAssertEqual(transport.commands.filter { $0 == "stream set 0x84000001 tx=1" }.count, 1)
        transport.feed("S1A2B3C4|stream 0x84000001 type=dax_tx client_handle=0x1A2B3C4 tx=1\n")
        waitForTerminal(events)
        XCTAssertEqual(events.all, [.started, .finished])
        driver.stop()
    }

    /// The bench (2026-08-15): the radio reported `tx=1` on a fresh stream by
    /// itself and still modulated nothing. So the claim goes out whatever the
    /// status says — once — and before `xmit 1`.
    func testClaimIsSentEvenWhenTheRadioAlreadyMarksOurStreamTX() {
        let (driver, transport, _) = connectedDriver()
        let events = Events()
        driver.onTransmitAudioEvent = { events.append($1) }
        driver.transmitAudio(clip, play: 1)
        transport.feed("S1A2B3C4|stream 0x84000001 type=dax_tx client_handle=0x1A2B3C4 tx=1\n")
        waitForTerminal(events)
        let commands = transport.commands
        XCTAssertEqual(commands.filter { $0 == "stream set 0x84000001 tx=1" }.count, 1)
        XCTAssertLessThan(commands.firstIndex(of: "stream set 0x84000001 tx=1")!, commands.firstIndex(of: "xmit 1")!,
                          "the claim precedes the key-down on the wire")
        XCTAssertEqual(events.all, [.started, .finished])
        // The transcript says where the packets left from and that none failed.
        let transcript = driver.transmitAudioTranscript.joined(separator: "\n")
        XCTAssertTrue(transcript.contains("10.0.0.7:51234"), transcript)
        XCTAssertTrue(transcript.contains("no send errors"), transcript)
        driver.stop()
    }

    func testSecondPlaySkipsTheSetup() {
        let (driver, transport, _) = connectedDriver()
        let events = Events()
        driver.onTransmitAudioEvent = { events.append($1) }
        driver.transmitAudio(clip, play: 1)
        confirmStream(transport)
        waitForTerminal(events)

        transport.clearWritten()
        let second = Events()
        driver.onTransmitAudioEvent = { second.append($1) }
        driver.transmitAudio(clip, play: 1)
        waitForTerminal(second)
        XCTAssertEqual(transport.commands, ["transmit set dax=1", "xmit 1", "xmit 0", "transmit set dax=0"])
        XCTAssertEqual(second.all, [.started, .finished])
        driver.stop()
    }

    /// Fix round 4 (bench, 2026-12-10: a play keyed silence on a cached
    /// "on"): DAX reported on is selected again before keying — a report is
    /// from the past — and, as before, not put back after.
    func testDAXReportedOnIsSelectedAgainAndLeftOn() {
        let (driver, transport, _) = connectedDriver()
        transport.feed("S0|transmit dax=1\n")
        let events = Events()
        driver.onTransmitAudioEvent = { events.append($1) }
        driver.transmitAudio(clip, play: 1)
        confirmStream(transport)
        waitForTerminal(events)
        let keying = transport.commands.filter { $0.hasPrefix("xmit") || $0.hasPrefix("transmit set dax") }
        XCTAssertEqual(keying, ["transmit set dax=1", "xmit 1", "xmit 0"])
        let transcript = driver.transmitAudioTranscript.joined(separator: "\n")
        XCTAssertTrue(transcript.contains("transmit source dax reported on; selected again before keying"), transcript)
        driver.stop()
    }

    /// DAX reported off: selected before keying, put back after.
    func testDAXReportedOffIsSelectedAndPutBack() {
        let (driver, transport, _) = connectedDriver()
        let events = Events()
        driver.onTransmitAudioEvent = { events.append($1) }
        driver.transmitAudio(clip, play: 1)
        confirmStream(transport)
        waitForTerminal(events)
        let keying = transport.commands.filter { $0.hasPrefix("xmit") || $0.hasPrefix("transmit set dax") }
        XCTAssertEqual(keying, ["transmit set dax=1", "xmit 1", "xmit 0", "transmit set dax=0"])
        let transcript = driver.transmitAudioTranscript.joined(separator: "\n")
        XCTAssertTrue(transcript.contains("transmit source dax reported off; selected before keying"), transcript)
        driver.stop()
    }

    /// DAX never reported: as reported off.
    func testDAXNeverReportedIsSelectedAndPutBack() {
        let transport = MockNetworkTransport()
        let driver = FlexRadioDriver()
        driver.makeUDPSocket = { _, _ in FakeUDP() }
        driver.start(transport: transport)
        transport.feed("V1.4.0.0\n")
        transport.feed("H1A2B3C4\n")
        transport.feed("S0|slice 0 in_use=1 RF_frequency=14.250000 mode=USB active=1 tx=1 dax=0\n")
        transport.clearWritten()
        let events = Events()
        driver.onTransmitAudioEvent = { events.append($1) }
        driver.transmitAudio(clip, play: 1)
        confirmStream(transport)
        waitForTerminal(events)
        let keying = transport.commands.filter { $0.hasPrefix("xmit") || $0.hasPrefix("transmit set dax") }
        XCTAssertEqual(keying, ["transmit set dax=1", "xmit 1", "xmit 0", "transmit set dax=0"])
        let transcript = driver.transmitAudioTranscript.joined(separator: "\n")
        XCTAssertTrue(transcript.contains("transmit source dax not reported; selected before keying"), transcript)
        driver.stop()
    }

    /// A stop mid-play with DAX reported on: selected before, not put back.
    func testStopMidClipWithDAXReportedOnLeavesItOn() {
        let (driver, transport, _) = connectedDriver()
        transport.feed("S0|transmit dax=1\n")
        let longClip = VoiceAudio(sampleRate: 24_000, samples: [Float](repeating: 0.1, count: 24_000 * 3))
        let events = Events()
        let started = expectation(description: "started")
        driver.onTransmitAudioEvent = { events.append($1); if $1 == .started { started.fulfill() } }
        driver.transmitAudio(longClip, play: 1)
        confirmStream(transport)
        wait(for: [started], timeout: 3)
        driver.stopTransmitAudio()
        let keying = transport.commands.filter { $0.hasPrefix("xmit") || $0.hasPrefix("transmit set dax") }
        XCTAssertEqual(keying, ["transmit set dax=1", "xmit 1", "xmit 0"])
        XCTAssertEqual(events.all, [.started, .stopped])
        driver.stop()
    }

    /// Every `transmit`, `interlock` and `profile` status line, and a
    /// slice's line carrying its mode, filter, DAX channel or an `rtty` key,
    /// is noted verbatim — once per change, not once per repeat.
    func testStatusLinesAreNotedVerbatimOncePerChange() {
        let (driver, transport, _) = connectedDriver()
        transport.feed("S0|transmit dax=0 rfpower=50\n")
        transport.feed("S0|transmit dax=1 rfpower=50 lo=100 hi=2900\n")
        transport.feed("S0|interlock state=READY reason= source= tx_allowed=1\n")
        transport.feed("S0|interlock state=READY reason= source= tx_allowed=1\n")
        transport.feed("S0|interlock state=NOT_READY reason=OUT_OF_BAND source=SW tx_allowed=0\n")
        transport.feed("S0|profile tx current=RTTY\n")
        transport.feed("S0|slice 0 rttymark=915 rtty_shift=170\n")
        transport.feed("S0|slice 0 filter_lo=1900 filter_hi=2500\n")
        transport.feed("S0|slice 0 RF_frequency=14.080000\n")
        let transcript = driver.transmitAudioTranscript
        func count(_ line: String) -> Int { transcript.filter { $0.hasSuffix("← \(line)") }.count }
        XCTAssertEqual(count("transmit dax=0 rfpower=50"), 1, "at connect; the repeat is not noted: \(transcript)")
        XCTAssertEqual(count("transmit dax=1 rfpower=50 lo=100 hi=2900"), 1)
        XCTAssertEqual(count("interlock state=READY reason= source= tx_allowed=1"), 1)
        XCTAssertEqual(count("interlock state=NOT_READY reason=OUT_OF_BAND source=SW tx_allowed=0"), 1)
        XCTAssertEqual(count("profile tx current=RTTY"), 1)
        XCTAssertEqual(count("slice 0 rttymark=915 rtty_shift=170"), 1, "any key with rtty in it")
        XCTAssertEqual(count("slice 0 filter_lo=1900 filter_hi=2500"), 1)
        XCTAssertEqual(count("slice 0 RF_frequency=14.080000"), 0, "a frequency alone is not noted")
        driver.stop()
    }

    /// Each play states the transmit slice as the driver knows it.
    func testAPlayStatesTheTransmitSlice() {
        let (driver, transport, _) = connectedDriver()
        transport.feed("S0|slice 0 mode=RTTY dax=1 rtty_mark=2125 rtty_shift=170\n")
        let events = Events()
        driver.onTransmitAudioEvent = { events.append($1) }
        driver.transmitAudio(clip, play: 1)
        confirmStream(transport)
        waitForTerminal(events)
        let transcript = driver.transmitAudioTranscript.joined(separator: "\n")
        XCTAssertTrue(transcript.contains(
            "transmit slice 0 tx=1, mode reported RTTY, 14.250000 MHz, DAX channel 1, RTTY mark 2125 Hz, shift 170 Hz"),
            transcript)
        driver.stop()
    }

    /// The radio's replies to the play's own `xmit 1` and `xmit 0` are noted.
    func testThePlaysKeyRepliesAreNoted() {
        let (driver, transport, _) = connectedDriver()
        let events = Events()
        driver.onTransmitAudioEvent = { events.append($1) }
        driver.transmitAudio(clip, play: 1)
        confirmStream(transport)
        waitForTerminal(events)
        transport.reply(to: "xmit 1", code: "00000000", message: "")
        transport.reply(to: "xmit 0", code: "00000000", message: "")
        let transcript = driver.transmitAudioTranscript.joined(separator: "\n")
        XCTAssertTrue(transcript.contains("|00000000|  (xmit 1)"), transcript)
        XCTAssertTrue(transcript.contains("|00000000|  (xmit 0)"), transcript)
        XCTAssertEqual(events.all, [.started, .finished])
        driver.stop()
    }

    /// A refused key-down ends the play: the clip stops, DAX is put back
    /// where the play turned it on, the play fails with the radio's reason,
    /// and nothing further is keyed or reported.
    func testARefusedKeyDownFailsThePlay() {
        let (driver, transport, udp) = connectedDriver()
        let longClip = VoiceAudio(sampleRate: 24_000, samples: [Float](repeating: 0.1, count: 24_000 * 3))
        let events = Events()
        let started = expectation(description: "started")
        driver.onTransmitAudioEvent = { events.append($1); if $1 == .started { started.fulfill() } }
        driver.transmitAudio(longClip, play: 1)
        confirmStream(transport)
        wait(for: [started], timeout: 3)
        transport.reply(to: "xmit 1", code: "50000042", message: "")
        let reason = "The radio refused to transmit (0x50000042 — not ready to transmit)."
        XCTAssertEqual(events.all, [.started, .failed(reason)])
        let keying = transport.commands.filter { $0.hasPrefix("xmit") || $0.hasPrefix("transmit set dax") }
        XCTAssertEqual(keying, ["transmit set dax=1", "xmit 1", "transmit set dax=0"], "nothing left keyed")
        let sentAtRefusal = udp.sent.count
        usleep(200_000)
        XCTAssertEqual(udp.sent.count, sentAtRefusal, "the clip stopped")
        XCTAssertEqual(events.all, [.started, .failed(reason)], "no .finished after")
        let transcript = driver.transmitAudioTranscript.joined(separator: "\n")
        XCTAssertTrue(transcript.contains("|50000042|  (xmit 1) — not ready to transmit"), transcript)
        driver.stop()
    }

    /// Fix round 5: a refusal of an earlier play's `xmit 1` that arrives
    /// while the next play streams belongs to the earlier play — it is
    /// noted, the play in progress is not failed, and nothing is sent.
    func testALateKeyRefusalIsNotCreditedToTheNextPlay() throws {
        let (driver, transport, _) = connectedDriver()
        let longClip = VoiceAudio(sampleRate: 24_000, samples: [Float](repeating: 0.1, count: 24_000 * 3))
        let first = Events()
        let firstStarted = expectation(description: "first started")
        driver.onTransmitAudioEvent = { first.append($1); if $1 == .started { firstStarted.fulfill() } }
        driver.transmitAudio(longClip, play: 1)
        confirmStream(transport)
        wait(for: [firstStarted], timeout: 3)
        let firstKey = try XCTUnwrap(transport.seq(of: "xmit 1"))
        driver.stopTransmitAudio()

        // The refusal lands while play 2 is streaming but before its own
        // `xmit 1` is on the wire — the reviewer's window.
        transport.beforeWriting("transmit set dax=1") { transport.feed("R\(firstKey)|50000042|\n") }
        let sentBefore = transport.commands.count
        let second = Events()
        let secondEvent = expectation(description: "second's first event")
        secondEvent.assertForOverFulfill = false
        driver.onTransmitAudioEvent = { second.append($1); secondEvent.fulfill() }
        driver.transmitAudio(longClip, play: 1)
        wait(for: [secondEvent], timeout: 3)
        XCTAssertEqual(second.all, [.started], "the play in progress is not failed")
        XCTAssertEqual(Array(transport.commands.dropFirst(sentBefore)), ["transmit set dax=1", "xmit 1"],
                       "nothing extra is sent")
        let transcript = driver.transmitAudioTranscript.joined(separator: "\n")
        XCTAssertTrue(transcript.contains("R\(firstKey)|50000042|  (xmit 1, an earlier play)"), transcript)
        driver.stopTransmitAudio()
        driver.stop()
    }

    /// Every event names the play it is about: the `.stopped` of a play a
    /// new one displaced carries the displaced play's number, and the new
    /// play's events carry its own.
    func testAPlayDisplacedByANewOneReportsItsOwnNumber() {
        let (driver, transport, _) = connectedDriver()
        let longClip = VoiceAudio(sampleRate: 24_000, samples: [Float](repeating: 0.1, count: 24_000 * 3))
        let events = Events()
        let firstStarted = expectation(description: "play 1 started")
        let secondStarted = expectation(description: "play 2 started")
        driver.onTransmitAudioEvent = { play, event in
            events.append(play, event)
            if event == .started { (play == 1 ? firstStarted : secondStarted).fulfill() }
        }
        driver.transmitAudio(longClip, play: 1)
        confirmStream(transport)
        wait(for: [firstStarted], timeout: 3)
        driver.transmitAudio(longClip, play: 2)
        wait(for: [secondStarted], timeout: 3)
        XCTAssertEqual(events.all, [.started, .stopped, .started])
        XCTAssertEqual(events.plays, [1, 1, 2])
        driver.stopTransmitAudio()
        driver.stop()
    }

    /// Fix round 5: a slice's line is compared, and noted, on its wanted
    /// keys only — a frequency change beside an unchanged mode is not noted
    /// again.
    func testASlicesNoteComparesOnlyTheWantedKeys() {
        let (driver, transport, _) = connectedDriver()
        transport.feed("S0|slice 0 RF_frequency=14.080000 mode=RTTY dax=1 rtty_mark=2125\n")
        transport.feed("S0|slice 0 RF_frequency=14.081000 mode=RTTY dax=1 rtty_mark=2125\n")
        transport.feed("S0|slice 0 RF_frequency=14.082000 mode=RTTY dax=1 rtty_mark=2125\n")
        transport.feed("S0|slice 0 RF_frequency=14.083000 mode=DIGL dax=1\n")
        let transcript = driver.transmitAudioTranscript
        let sliceNotes = transcript.filter { $0.contains("← slice 0") }
        XCTAssertEqual(sliceNotes.filter { $0.hasSuffix("← slice 0 mode=RTTY dax=1 rtty_mark=2125") }.count, 1,
                       "\(transcript)")
        XCTAssertEqual(sliceNotes.filter { $0.hasSuffix("← slice 0 mode=DIGL dax=1") }.count, 1, "\(transcript)")
        XCTAssertFalse(sliceNotes.contains { $0.contains("RF_frequency") }, "\(transcript)")
        driver.stop()
    }

    func testTXSliceWithADAXChannelUsesItWithoutReassigning() {
        let (driver, transport, _) = connectedDriver()
        transport.feed("S0|slice 0 dax=3\n")
        driver.transmitAudio(clip, play: 1)
        XCTAssertTrue(transport.commands.contains("dax audio set 3 tx=1"))
        XCTAssertFalse(transport.commands.contains { $0.contains("slice=") })
        driver.stop()
    }

    func testRefusedStreamNeverKeysAndReportsTheCode() {
        let (driver, transport, _) = connectedDriver()
        let events = Events()
        driver.onTransmitAudioEvent = { events.append($1) }
        driver.transmitAudio(clip, play: 1)
        transport.reply(to: FlexRadioDriver.cmdStreamCreateDAXTX, code: "50000064", message: "")
        XCTAssertEqual(events.all, [.failed("The radio refused the transmit audio stream (0x50000064 — no UDP port registered).")])
        XCTAssertFalse(transport.commands.contains("xmit 1"))
        driver.stop()
    }

    func testNoTXConfirmationWithinTheWindowFailsWithoutKeying() {
        let (driver, transport, _) = connectedDriver()
        driver.streamConfirmTimeout = 0.2
        let events = Events()
        driver.onTransmitAudioEvent = { events.append($1) }
        driver.transmitAudio(clip, play: 1)
        transport.reply(to: FlexRadioDriver.cmdStreamCreateDAXTX, code: "0", message: "0x84000001")
        // No `tx=1` status ever arrives.
        waitForTerminal(events, timeout: 2)
        guard case .failed(let reason)? = events.all.first else { return XCTFail("expected .failed, got \(events.all)") }
        XCTAssertTrue(reason.contains("did not confirm"), reason)
        XCTAssertFalse(transport.commands.contains("xmit 1"))
        driver.stop()
    }

    func testStopMidClipUnkeysAndReportsStopped() {
        let (driver, transport, _) = connectedDriver()
        let longClip = VoiceAudio(sampleRate: 24_000, samples: [Float](repeating: 0.1, count: 24_000 * 3))
        let events = Events()
        let started = expectation(description: "started")
        driver.onTransmitAudioEvent = { events.append($1); if $1 == .started { started.fulfill() } }
        driver.transmitAudio(longClip, play: 1)
        confirmStream(transport)
        wait(for: [started], timeout: 3)
        driver.stopTransmitAudio()
        XCTAssertEqual(Array(transport.commands.suffix(2)), ["xmit 0", "transmit set dax=0"])
        XCTAssertEqual(events.all, [.started, .stopped])
        usleep(50_000)
        XCTAssertEqual(events.all, [.started, .stopped], "no .finished after a stop")
        driver.stop()
    }

    /// The race the final review found: the first play of a session keys
    /// from the transport's thread once the radio confirms the stream. A stop
    /// from another thread that lands after the play is registered but before
    /// its `xmit 1` reaches the wire writes its `xmit 0` first — and the
    /// `xmit 1` that follows must not leave the radio keyed with nothing to
    /// send and nothing left for Esc to stop.
    func testAStopLandingJustBeforeTheKeyDownLeavesTheRadioUnkeyed() {
        for daxAlreadyOn in [false, true] {
            let (driver, transport, udp) = connectedDriver()
            if daxAlreadyOn { transport.feed("S0|transmit dax=1\n") }
            let events = Events()
            driver.onTransmitAudioEvent = { events.append($1) }
            driver.transmitAudio(clip, play: 1)
            transport.beforeWriting("xmit 1") { driver.stopTransmitAudio() }
            confirmStream(transport)
            usleep(100_000)
            let what = daxAlreadyOn ? "DAX already on" : "DAX off"
            let keying = transport.commands.filter { $0.hasPrefix("xmit") || $0.hasPrefix("transmit set dax") }
            XCTAssertEqual(keying.last(where: { $0.hasPrefix("xmit") }), "xmit 0", "\(what): \(keying)")
            // On the wire: the stop's own unkey, the late key-down, and the
            // key taken back down (with DAX put back where it was off).
            XCTAssertEqual(keying, daxAlreadyOn
                           ? ["transmit set dax=1", "xmit 0", "xmit 1", "xmit 0"]
                           : ["transmit set dax=1", "xmit 0", "transmit set dax=0", "xmit 1", "xmit 0", "transmit set dax=0"],
                           what)
            if !daxAlreadyOn {
                XCTAssertEqual(keying.last(where: { $0.hasPrefix("transmit set dax") }), "transmit set dax=0",
                               "\(what): DAX is put back: \(keying)")
            } else {
                XCTAssertFalse(keying.contains("transmit set dax=0"), "\(what): DAX is left on: \(keying)")
            }
            XCTAssertEqual(events.all, [.stopped], "\(what): reported once, by the stop")
            XCTAssertTrue(udp.sent.isEmpty, "\(what): no audio went out")
            // Esc afterwards finds nothing in flight — and nothing is keyed.
            transport.clearWritten()
            driver.stopTransmitAudio()
            XCTAssertEqual(transport.commands, [], "\(what)")
            driver.stop()
        }
    }

    func testStopDuringSetupReportsStoppedAndNeverKeys() {
        let (driver, transport, _) = connectedDriver()
        let events = Events()
        driver.onTransmitAudioEvent = { events.append($1) }
        driver.transmitAudio(clip, play: 1)
        driver.stopTransmitAudio()
        XCTAssertEqual(events.all, [.stopped])
        confirmStream(transport)                       // arrives late
        usleep(50_000)
        XCTAssertFalse(transport.commands.contains("xmit 1"), "a play stopped during setup never keys")
        driver.stop()
    }

    func testStopRemovesTheStreamAndClosesTheSocket() {
        let (driver, transport, udp) = connectedDriver()
        driver.transmitAudio(clip, play: 1)
        transport.reply(to: FlexRadioDriver.cmdStreamCreateDAXTX, code: "0", message: "0x84000001")
        driver.stop()
        XCTAssertTrue(transport.commands.contains("stream remove 0x84000001"))
        XCTAssertEqual(udp.closed, 1)
    }

    func testStreamRemovedByTheRadioIsRecreatedOnTheNextPlay() {
        let (driver, transport, _) = connectedDriver()
        let events = Events()
        driver.onTransmitAudioEvent = { events.append($1) }
        driver.transmitAudio(clip, play: 1)
        confirmStream(transport)
        waitForTerminal(events)
        transport.feed("S1A2B3C4|stream 0x84000001 removed\n")
        transport.clearWritten()
        driver.transmitAudio(clip, play: 1)
        XCTAssertEqual(transport.commands, ["stream create type=dax_tx"], "no second udpport or claim, one new create")
        driver.stop()
    }

    func testAnotherClientsStreamIsNotOurs() {
        let (driver, transport, _) = connectedDriver()
        let events = Events()
        driver.onTransmitAudioEvent = { events.append($1) }
        driver.streamConfirmTimeout = 0.3
        driver.transmitAudio(clip, play: 1)
        transport.feed("S1A2B3C5|stream 0x84000009 type=dax_tx client_handle=0x1A2B3C5 tx=1\n")
        usleep(50_000)
        XCTAssertFalse(transport.commands.contains("xmit 1"), "someone else's stream must not key us")
        waitForTerminal(events, timeout: 2)
        driver.stop()
    }

    // MARK: A key for a linked program (ProgramTransmitCapable)
    //
    // SmartSDR TCP/IP API wiki, `TCPIP-xmit` (banked whole in
    // docs/research/flex_smartsdr_tcpip_api_voice.txt, [7]): "Instructs the
    // radio to start or stop transmitting", example `C19|xmit 1`, and the
    // interlock states that follow it. The reply codes are that page's and
    // the Known-API-Responses page's.

    final class Losses: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: [String] = []
        var all: [String] { lock.withLock { stored } }
        func append(_ reason: String) { lock.withLock { stored.append(reason) } }
    }

    /// `connectedDriver()` with the loss reports collected.
    private func programRig() -> (FlexRadioDriver, MockNetworkTransport, Losses) {
        let (driver, transport, _) = connectedDriver()
        let losses = Losses()
        driver.onProgramTransmitLost = { losses.append($0) }
        return (driver, transport, losses)
    }

    /// The key alone: no stream, no socket, no UDP port, and the transmit
    /// audio source left where the operator put it — the program's audio is
    /// its own.
    func testTheProgramKeyIsXmit1AndItsUnkeyIsXmit0AndNothingElse() {
        let transport = MockNetworkTransport()
        let driver = FlexRadioDriver()
        nonisolated(unsafe) var sockets = 0
        driver.makeUDPSocket = { _, _ in sockets += 1; return FakeUDP() }
        driver.start(transport: transport)
        transport.feed("H1A2B3C4\n")
        transport.feed("S0|slice 0 in_use=1 RF_frequency=14.074000 mode=DIGU active=1 tx=1 dax=1\n")
        transport.feed("S0|transmit dax=0 rfpower=50\n")
        XCTAssertFalse(transport.commands.contains { $0.hasPrefix("xmit") }, "no key on connect (Article 11)")
        transport.clearWritten()

        driver.setProgramTransmit(true)
        XCTAssertEqual(transport.commands, ["xmit 1"])
        driver.setProgramTransmit(false)
        XCTAssertEqual(transport.commands, ["xmit 1", "xmit 0"])
        XCTAssertEqual(sockets, 0)
        driver.stop()
        XCTAssertEqual(transport.commands, ["xmit 1", "xmit 0"], "nothing held, so stopping sends no second unkey")
    }

    func testKeyingWhileKeyedAndUnkeyingWithNothingHeldSendNothing() {
        let (driver, transport, losses) = programRig()
        driver.setProgramTransmit(false)
        XCTAssertEqual(transport.commands, [])
        driver.setProgramTransmit(true)
        driver.setProgramTransmit(true)
        XCTAssertEqual(transport.commands, ["xmit 1"])
        driver.setProgramTransmit(false)
        driver.setProgramTransmit(false)
        XCTAssertEqual(transport.commands, ["xmit 1", "xmit 0"])
        XCTAssertEqual(losses.all, [])
        driver.stop()
    }

    /// The radio's own walk into transmit and the reply that says OK are not
    /// a loss.
    func testAnAcceptedKeyThatReachesTransmitIsNotReported() {
        let (driver, transport, losses) = programRig()
        driver.setProgramTransmit(true)
        transport.reply(to: "xmit 1", code: "0", message: "")
        transport.feed("S0|interlock state=PTT_REQUESTED reason= source=SW\n")
        transport.feed("S0|interlock state=TRANSMITTING source=SW\n")
        XCTAssertEqual(losses.all, [])
        XCTAssertEqual(transport.commands, ["xmit 1"])
        driver.stop()
    }

    /// "Not ready to transmit" (50000042) is the radio saying no. Nothing was
    /// keyed, so nothing is withdrawn; the key is not held afterwards.
    func testARefusedKeyIsReportedWithTheRadiosCodeAndNotHeld() {
        let (driver, transport, losses) = programRig()
        driver.setProgramTransmit(true)
        transport.reply(to: "xmit 1", code: "50000042", message: "")
        XCTAssertEqual(losses.all, ["The radio refused to transmit (0x50000042 — not ready to transmit)."])
        XCTAssertEqual(transport.commands, ["xmit 1"], "a refused key is not withdrawn")

        driver.setProgramTransmit(false)
        XCTAssertEqual(transport.commands, ["xmit 1"], "nothing held")
        driver.setProgramTransmit(true)
        XCTAssertEqual(transport.commands, ["xmit 1", "xmit 1"], "and the next key is a new request")
        driver.stop()
    }

    /// Something else unkeyed the radio — MOX in SmartSDR, a second client.
    /// The linked program is still sending audio: say so once, and withdraw
    /// the request.
    func testTheRadioLeavingTransmitUnderTheKeyIsReportedOnceAndWithdrawn() {
        let (driver, transport, losses) = programRig()
        driver.setProgramTransmit(true)
        transport.feed("S0|interlock state=TRANSMITTING source=SW\n")
        transport.feed("S0|interlock state=UNKEY_REQUESTED reason= source=SW\n")
        XCTAssertEqual(losses.all, ["The radio is not transmitting (interlock state UNKEY_REQUESTED)."])
        XCTAssertEqual(transport.commands, ["xmit 1", "xmit 0"])

        transport.feed("S0|interlock state=READY reason=\n")
        XCTAssertEqual(losses.all.count, 1)
        driver.setProgramTransmit(false)
        XCTAssertEqual(transport.commands, ["xmit 1", "xmit 0"], "already withdrawn")
        driver.stop()
    }

    /// A fault, a timeout, a stuck input or "not ready" ends the key whether
    /// or not transmit was ever reached, and the radio's reason is passed on.
    func testAFaultEndsTheKeyEvenBeforeTransmitWasSeen() {
        let (driver, transport, losses) = programRig()
        driver.setProgramTransmit(true)
        transport.feed("S0|interlock state=PTT_REQUESTED reason= source=SW\n")
        transport.feed("S0|interlock state=TX_FAULT reason=BAD_MODE\n")
        XCTAssertEqual(losses.all, ["The radio is not transmitting (interlock state TX_FAULT, reason BAD_MODE)."])
        XCTAssertEqual(transport.commands, ["xmit 1", "xmit 0"])
        driver.stop()
    }

    /// A key sent close behind an unkey meets the earlier transmission's own
    /// walk back to receive. That is not this key's loss; the same states
    /// after this key has reached transmit are.
    func testTheTailOfAnEarlierUnkeyIsNotALoss() {
        let (driver, transport, losses) = programRig()
        driver.setProgramTransmit(true)
        transport.feed("S0|interlock state=TRANSMITTING source=SW\n")
        driver.setProgramTransmit(false)
        driver.setProgramTransmit(true)
        transport.feed("S0|interlock state=UNKEY_REQUESTED reason= source=SW\n")
        transport.feed("S0|interlock state=READY reason=\n")
        transport.feed("S0|interlock state=PTT_REQUESTED reason= source=SW\n")
        transport.feed("S0|interlock state=TRANSMITTING source=SW\n")
        XCTAssertEqual(losses.all, [])
        XCTAssertEqual(transport.commands, ["xmit 1", "xmit 0", "xmit 1"])

        transport.feed("S0|interlock state=READY reason=\n")
        XCTAssertEqual(losses.all, ["The radio is not transmitting (interlock state READY)."])
        driver.stop()
    }

    /// With no key of this driver's held, the radio's transmit state is
    /// somebody else's business: nothing reported, and no `xmit 0` that would
    /// cut off the operator's own transmission.
    func testInterlockChangesWithNoKeyHeldSendAndReportNothing() {
        let (driver, transport, losses) = programRig()
        transport.feed("S0|interlock state=TRANSMITTING source=MIC\n")
        transport.feed("S0|interlock state=TIMEOUT reason=\n")
        transport.feed("S0|interlock state=READY reason=\n")
        XCTAssertEqual(losses.all, [])
        XCTAssertEqual(transport.commands, [])
        driver.stop()
    }

    func testStoppingWhileKeyedUnkeysWhileTheTransportIsStillThere() {
        let (driver, transport, losses) = programRig()
        driver.setProgramTransmit(true)
        driver.stop()
        XCTAssertEqual(transport.commands, ["xmit 1", "xmit 0"])
        XCTAssertEqual(losses.all, [], "the app's own unkey is not a loss")
        driver.setProgramTransmit(false)
        XCTAssertEqual(transport.commands, ["xmit 1", "xmit 0"])
    }

    func testAKeyWithNoConnectionIsReportedAndNotHeld() {
        let driver = FlexRadioDriver()
        let losses = Losses()
        driver.onProgramTransmitLost = { losses.append($0) }
        driver.setProgramTransmit(true)
        XCTAssertEqual(losses.all, ["Not connected to the radio."])
    }

    /// The key and what became of it are in the path's own log, so a
    /// transmission that keyed and made no power can be read afterwards.
    func testTheTranscriptRecordsTheKeyAndItsLoss() {
        let (driver, transport, _) = programRig()
        driver.setProgramTransmit(true)
        transport.feed("S0|interlock state=TRANSMITTING source=SW\n")
        transport.feed("S0|interlock state=TIMEOUT reason=\n")
        let transcript = driver.transmitAudioTranscript.joined(separator: "\n")
        XCTAssertTrue(transcript.contains("xmit 1  (for a linked program)"), transcript)
        XCTAssertTrue(transcript.contains("← interlock state=TIMEOUT while keyed for a linked program"), transcript)
        XCTAssertTrue(transcript.contains("|xmit 0"), transcript)
        driver.stop()
    }

    func testPureParsersForTheProgramKey() {
        let fault = FlexRadioDriver.parseInterlock("interlock state=TX_FAULT reason=BAD_MODE")
        XCTAssertEqual(fault?.state, "TX_FAULT")
        XCTAssertEqual(fault?.reason, "BAD_MODE")
        let keyed = FlexRadioDriver.parseInterlock("interlock state=PTT_REQUESTED reason= source=SW")
        XCTAssertEqual(keyed?.state, "PTT_REQUESTED")
        XCTAssertNil(keyed?.reason, "an empty reason is no reason")
        XCTAssertNil(FlexRadioDriver.parseInterlock("interlock timeout=0"))
        XCTAssertNil(FlexRadioDriver.parseInterlock("slice 0 tx=1"))

        // The xmit page's eight states and the status page's STUCK_INPUT.
        for state in ["TRANSMITTING", "PTT_REQUESTED"] {
            XCTAssertFalse(FlexRadioDriver.interlockEndsProgramKey(state: state, confirmed: true), state)
            XCTAssertFalse(FlexRadioDriver.interlockEndsProgramKey(state: state, confirmed: false), state)
        }
        for state in ["TX_FAULT", "TIMEOUT", "NOT_READY", "STUCK_INPUT"] {
            XCTAssertTrue(FlexRadioDriver.interlockEndsProgramKey(state: state, confirmed: true), state)
            XCTAssertTrue(FlexRadioDriver.interlockEndsProgramKey(state: state, confirmed: false), state)
        }
        for state in ["READY", "RECEIVE", "UNKEY_REQUESTED"] {
            XCTAssertTrue(FlexRadioDriver.interlockEndsProgramKey(state: state, confirmed: true), state)
            XCTAssertFalse(FlexRadioDriver.interlockEndsProgramKey(state: state, confirmed: false), state)
        }
        XCTAssertEqual(FlexRadioDriver.programKeyRefusedText(code: 0x12345678),
                       "The radio refused to transmit (0x12345678).")
        XCTAssertEqual(FlexRadioDriver.programKeyRefusedText(code: 0x5000003D),
                       "The radio refused to transmit (0x5000003D — transmit not supported in this radio).")
    }

    /// Keyed for a program by its own key, and a recording still has exactly
    /// one path — the stream (Article 11).
    func testTheDriverCanBeKeyedForAProgramAndStillHasOnePathForARecording() {
        let driver: any RadioDriver = FlexRadioDriver()
        XCTAssertTrue(driver is any ProgramTransmitCapable)
        XCTAssertTrue(driver is any AudioStreamTransmitCapable)
        XCTAssertFalse(driver is any TransmitControlCapable)
    }

    func testPureParsersForTheTransmitAudioPath() {
        XCTAssertEqual(FlexRadioDriver.parseHandle("H1A2B3C4"), 0x1A2B3C4)
        XCTAssertNil(FlexRadioDriver.parseHandle("V1.4.0.0"))
        XCTAssertNil(FlexRadioDriver.parseHandle("H"))
        let r = FlexRadioDriver.parseReply("R12|50000064|")
        XCTAssertEqual(r?.seq, 12)
        XCTAssertEqual(r?.code, 0x50000064)
        XCTAssertEqual(r?.message, "")
        XCTAssertEqual(FlexRadioDriver.parseReply("R3|0|0x84000001|OK")?.message, "0x84000001")
        XCTAssertNil(FlexRadioDriver.parseReply("S0|slice 0"))
        let s = FlexRadioDriver.parseStreamStatus("stream 0x84000001 type=dax_tx client_handle=0x1A2B3C4 tx=1")
        XCTAssertEqual(s?.id, 0x84000001)
        XCTAssertEqual(s?.type, "dax_tx")
        XCTAssertEqual(s?.clientHandle, 0x1A2B3C4)
        XCTAssertEqual(s?.tx, true)
        XCTAssertEqual(s?.removed, false)
        XCTAssertEqual(FlexRadioDriver.parseStreamStatus("stream 0x84000001 removed")?.removed, true)
        XCTAssertNil(FlexRadioDriver.parseStreamStatus("slice 0 dax=1"))
        XCTAssertEqual(FlexRadioDriver.parseTransmitDAX("transmit dax=1 rfpower=50"), true)
        XCTAssertEqual(FlexRadioDriver.parseTransmitDAX("transmit dax=0"), false)
        XCTAssertNil(FlexRadioDriver.parseTransmitDAX("transmit rfpower=50"))
        XCTAssertNil(FlexRadioDriver.parseTransmitDAX("slice 0 dax=1"))
        let u = FlexRadioDriver.parseSlice("slice 0 tx=1 dax=2")
        XCTAssertEqual(u?.tx, true)
        XCTAssertEqual(u?.daxChannel, 2)
        XCTAssertNil(FlexRadioDriver.parseSlice("slice 0 mode=USB")?.tx)
        XCTAssertEqual(FlexRadioDriver.replyMeaning(0x50000064), "no UDP port registered")
        XCTAssertNil(FlexRadioDriver.replyMeaning(0x12345678))
        XCTAssertEqual(FlexRadioDriver.streamRefusedText(code: 0x12345678),
                       "The radio refused the transmit audio stream (0x12345678).")
    }

    func testTransmitAudioCommandBuilders() {
        XCTAssertEqual(FlexRadioDriver.cmdClientUDPPort(4993), "client udpport 4993")
        XCTAssertEqual(FlexRadioDriver.cmdDAXAudioSetTX(channel: 2, slice: nil), "dax audio set 2 tx=1")
        XCTAssertEqual(FlexRadioDriver.cmdDAXAudioSetTX(channel: 1, slice: 0), "dax audio set 1 slice=0 tx=1")
        XCTAssertEqual(FlexRadioDriver.cmdStreamRemove(0x84000001), "stream remove 0x84000001")
        XCTAssertEqual(FlexRadioDriver.cmdTransmitDAX(true), "transmit set dax=1")
        XCTAssertEqual(FlexRadioDriver.cmdXmit(false), "xmit 0")
        XCTAssertEqual(FlexRadioDriver().transmitSampleRate, 24_000)
        XCTAssertNotNil(FlexRadioDriver() as? any AudioStreamTransmitCapable)
        XCTAssertNil(FlexRadioDriver() as? any TransmitControlCapable, "exactly one path")
    }

    // MARK: Receive audio over dax_rx (ReceiveAudioCapable)
    //
    // SmartSDR TCP/IP API wiki (flex_smartsdr_tcpip_api_voice.txt): `client
    // udpport <port>` "should be entered once at the start of a session" [3];
    // `C19|stream create type=dax_rx dax_channel=3` and `C19|stream remove
    // 0x84000000` [4]; the slice's `dax` "dax channel to be used by the
    // specified slice receiver" [8]. FlexLib 3.2.37 (flexlib_dax_rx_excerpts.txt):
    // RequestDAXRXAudioStream sends "stream create type=dax_rx dax_channel=" +
    // channel; the stream's status carries `dax_channel` and `client_handle`.

    final class ReceiveEvents: @unchecked Sendable {
        private let lock = NSLock()
        private var stored: [ReceiveAudioEvent] = []
        private var chunks: [[Float]] = []
        var all: [ReceiveAudioEvent] { lock.withLock { stored } }
        var samples: [[Float]] { lock.withLock { chunks } }
        func append(_ e: ReceiveAudioEvent) { lock.withLock { stored.append(e) } }
        func append(_ s: [Float]) { lock.withLock { chunks.append(s) } }
    }

    /// A connected driver whose active slice 0 is on 14.080 DIGL with the
    /// given DAX channel, the radio's events and samples collected.
    private func receiveRig(dax: Int = 0, udp: FakeUDP = FakeUDP())
        -> (FlexRadioDriver, MockNetworkTransport, FakeUDP, ReceiveEvents) {
        let transport = MockNetworkTransport()
        let driver = FlexRadioDriver()
        nonisolated(unsafe) var made = 0
        driver.makeUDPSocket = { host, port in
            made += 1
            XCTAssertEqual(made, 1, "one socket per session")
            XCTAssertEqual(host, "10.0.0.5")
            XCTAssertEqual(port, 4991)
            return udp
        }
        let events = ReceiveEvents()
        driver.onReceiveAudioEvent = { events.append($0) }
        driver.onReceiveAudio = { events.append($0) }
        driver.start(transport: transport)
        transport.feed("V1.4.0.0\n")
        transport.feed("H1A2B3C4\n")
        transport.feed("S0|slice 0 in_use=1 RF_frequency=14.080000 mode=DIGL active=1 tx=1 dax=\(dax)\n")
        transport.clearWritten()
        return (driver, transport, udp, events)
    }

    /// A DAX receive packet to the banked layout: ExtDataWithStream, class id
    /// present, TSI other, TSF sample count, OUI 0x1C2D, class 0x534C/0x03E3,
    /// big-endian float32 pairs.
    private static func rxPacket(streamID: UInt32, pairs: [(Float, Float)]) -> Data {
        var words: [UInt32] = [streamID, 0x001C2D, 0x534C_03E3, 0, 0, 0]
        for (l, r) in pairs { words += [l.bitPattern, r.bitPattern] }
        let header = (UInt32(3) << 28) | (1 << 27) | (3 << 22) | (1 << 20) | UInt32(words.count + 1)
        var d = Data()
        for w in [header] + words {
            d.append(contentsOf: [UInt8(w >> 24), UInt8((w >> 16) & 0xFF), UInt8((w >> 8) & 0xFF), UInt8(w & 0xFF)])
        }
        return d
    }

    private static let rxCreate1 = "stream create type=dax_rx dax_channel=1"

    func testFlexClaimsReceiveAudioAt24k() {
        XCTAssertNotNil(FlexRadioDriver() as? any ReceiveAudioCapable)
        XCTAssertEqual(FlexRadioDriver().receiveSampleRate, 24_000)
        XCTAssertEqual(FlexRadioDriver.cmdStreamCreateDAXRX(channel: 3), "stream create type=dax_rx dax_channel=3")
        XCTAssertEqual(FlexRadioDriver.cmdSliceDAX(slice: 0, channel: 2), "slice set 0 dax=2")
    }

    func testNothingReceivesOnConnect() {
        let (driver, transport, _, events) = receiveRig()
        transport.feed("S0|interlock state=READY\n")
        XCTAssertFalse(transport.commands.contains { $0.hasPrefix("client udpport") || $0.hasPrefix("stream create") })
        XCTAssertEqual(events.all, [])
        driver.stop()
    }

    func testStartOnASliceWithoutAChannelAssignsOneThenCreatesTheStream() {
        let (driver, transport, _, events) = receiveRig(dax: 0)
        driver.startReceiveAudio()
        XCTAssertEqual(transport.commands, ["client udpport 51234", "slice set 0 dax=1", Self.rxCreate1])
        XCTAssertEqual(events.all, [], "nothing started until the radio answers")
        transport.reply(to: Self.rxCreate1, code: "0", message: "0x04000009")
        XCTAssertEqual(events.all, [.started])
        driver.stop()
    }

    func testStartOnASliceWithItsOwnChannelUsesItAndAssignsNothing() {
        let (driver, transport, _, _) = receiveRig(dax: 2)
        driver.startReceiveAudio()
        XCTAssertEqual(transport.commands, ["client udpport 51234", "stream create type=dax_rx dax_channel=2"])
        driver.stop()
    }

    func testWithoutAChannelTheLowestOneNoStreamShowsInUseIsTaken() {
        let (driver, transport, _, _) = receiveRig(dax: 0)
        transport.feed("S0|stream 0x04000001 type=dax_rx dax_channel=1 slice=1 client_handle=0x7777\n")
        transport.feed("S0|stream 0x04000002 type=dax_rx dax_channel=2 slice=2 client_handle=0x7777\n")
        transport.feed("S0|stream 0x04000003 type=dax_rx dax_channel=4 client_handle=0x7777\n")
        transport.feed("S0|stream 0x04000002 removed\n")
        transport.feed("S0|stream 0x04000005 type=dax_tx client_handle=0x7777 tx=0\n")
        driver.startReceiveAudio()
        XCTAssertEqual(transport.commands,
                       ["client udpport 51234", "slice set 0 dax=2", "stream create type=dax_rx dax_channel=2"],
                       "1 and 4 are taken; 2 was given back")
        driver.stop()
    }

    /// A channel another slice already carries is in use too: assigning it
    /// to ours would take it from whoever listens to that slice.
    func testAChannelAnotherSliceCarriesIsNotTaken() {
        let (driver, transport, _, _) = receiveRig(dax: 0)
        transport.feed("S0|slice 1 in_use=1 RF_frequency=7.080000 mode=DIGL active=0 dax=1\n")
        driver.startReceiveAudio()
        XCTAssertEqual(transport.commands,
                       ["client udpport 51234", "slice set 0 dax=2", "stream create type=dax_rx dax_channel=2"])
        driver.stop()
    }

    func testPacketsOnOurStreamAreDeliveredAsMonoAndOthersAreNot() {
        let (driver, transport, udp, events) = receiveRig(dax: 1)
        driver.startReceiveAudio()
        udp.deliver(Self.rxPacket(streamID: 0x04000009, pairs: [(0.5, 0.5)]))
        XCTAssertEqual(events.samples, [], "no stream id yet, so nothing is ours")
        transport.reply(to: Self.rxCreate1, code: "0", message: "0x04000009")
        udp.deliver(Self.rxPacket(streamID: 0x04000009, pairs: [(0.5, 0.5), (-0.25, -0.25)]))
        udp.deliver(Self.rxPacket(streamID: 0x0400000A, pairs: [(0.9, 0.9)]))
        udp.deliver(Data([1, 2, 3]))
        XCTAssertEqual(events.samples, [[0.5, -0.25]])
        driver.stopReceiveAudio()
        udp.deliver(Self.rxPacket(streamID: 0x04000009, pairs: [(0.5, 0.5)]))
        XCTAssertEqual(events.samples.count, 1, "nothing after stop")
        driver.stop()
    }

    /// The once-a-second line's counts mean what they say: packets are
    /// datagrams naming our stream's id, and dropped are those of them the
    /// parser refused. Another stream's packets, and datagrams too short to
    /// name a stream, are not this stream's and count as neither.
    func testOnlyOurStreamsRefusedPacketsCountAsDropped() {
        let (driver, transport, udp, events) = receiveRig(dax: 1)
        driver.startReceiveAudio()
        transport.reply(to: Self.rxCreate1, code: "0", message: "0x04000009")
        udp.deliver(Self.rxPacket(streamID: 0x04000009, pairs: [(0.5, 0.5), (-0.25, -0.25)]))
        udp.deliver(Self.rxPacket(streamID: 0x04000009, pairs: [(.nan, 0.5)]))   // ours, refused
        udp.deliver(Self.rxPacket(streamID: 0x0400000A, pairs: [(0.9, 0.9)]))    // another stream's
        udp.deliver(Data([1, 2, 3]))                                            // names no stream
        XCTAssertEqual(events.samples, [[0.5, -0.25]])
        let counts = driver.receiveCounts
        XCTAssertEqual(counts.packets, 2)
        XCTAssertEqual(counts.samples, 2)
        XCTAssertEqual(counts.dropped, 1)
        driver.stop()
    }

    func testTheClaimedStreamIDIsTheSecondWord() {
        XCTAssertEqual(FlexDAXPacketizer.claimedStreamID(of: Self.rxPacket(streamID: 0x04000009, pairs: [])), 0x04000009)
        XCTAssertNil(FlexDAXPacketizer.claimedStreamID(of: Data([1, 2, 3, 4, 5, 6, 7])))
        // A slice that does not start at index 0 reads the same way.
        XCTAssertEqual(FlexDAXPacketizer.claimedStreamID(of: Data([9, 0, 0, 0, 0, 0xDE, 0xAD, 0xBE, 0xEF]).dropFirst()),
                       0xDEADBEEF)
    }

    /// The session socket failing by itself ends a running receive stream as
    /// a failure that says why — the pane shows it rather than going quiet —
    /// and the stream and the channel this driver assigned are given back.
    func testASocketReadFailureEndsReceiveAndSaysWhy() {
        let (driver, transport, udp, events) = receiveRig(dax: 0)
        driver.startReceiveAudio()
        transport.reply(to: Self.rxCreate1, code: "0", message: "0x04000009")
        transport.clearWritten()
        udp.failRead("Bad file descriptor")
        XCTAssertEqual(transport.commands, ["stream remove 0x4000009", "slice set 0 dax=0"])
        XCTAssertEqual(events.all.count, 2)
        guard case .failed(let reason)? = events.all.last else { return XCTFail("expected .failed, got \(events.all)") }
        XCTAssertTrue(reason.contains("Bad file descriptor"), reason)
        // Nothing running: a later failure says nothing more.
        udp.failRead("again")
        XCTAssertEqual(events.all.count, 2)
        driver.stop()
    }

    func testTheIDCanComeFromTheStatusLineInstead() {
        let (driver, transport, udp, events) = receiveRig(dax: 1)
        driver.startReceiveAudio()
        transport.feed("S1A2B3C4|stream 0x04000009 type=dax_rx dax_channel=1 slice=0 client_handle=0x1A2B3C4\n")
        XCTAssertEqual(events.all, [.started])
        transport.reply(to: Self.rxCreate1, code: "0", message: "")
        XCTAssertEqual(events.all, [.started], "started once")
        udp.deliver(Self.rxPacket(streamID: 0x04000009, pairs: [(0.1, 0.1)]))
        XCTAssertEqual(events.samples.count, 1)
        driver.stop()
    }

    func testStopRemovesTheStreamAndGivesBackTheChannelItAssigned() {
        let (driver, transport, _, events) = receiveRig(dax: 0)
        driver.startReceiveAudio()
        transport.reply(to: Self.rxCreate1, code: "0", message: "0x04000009")
        transport.clearWritten()
        driver.stopReceiveAudio()
        XCTAssertEqual(transport.commands, ["stream remove 0x4000009", "slice set 0 dax=0"])
        XCTAssertEqual(events.all, [.started, .stopped])
        driver.stopReceiveAudio()
        XCTAssertEqual(transport.commands.count, 2, "stopping a stopped stream sends nothing")
        XCTAssertEqual(events.all, [.started, .stopped])
        driver.stop()
    }

    func testStopLeavesTheSlicesOwnChannelAlone() {
        let (driver, transport, _, _) = receiveRig(dax: 3)
        driver.startReceiveAudio()
        transport.reply(to: "stream create type=dax_rx dax_channel=3", code: "0", message: "0x04000009")
        transport.clearWritten()
        driver.stopReceiveAudio()
        XCTAssertEqual(transport.commands, ["stream remove 0x4000009"])
        driver.stop()
    }

    func testARefusedCreateReportsTheRadiosCodeAndUndoesTheChannel() {
        let (driver, transport, _, events) = receiveRig(dax: 0)
        driver.startReceiveAudio()
        transport.reply(to: Self.rxCreate1, code: "50000065", message: "")
        XCTAssertEqual(Array(transport.commands.suffix(1)), ["slice set 0 dax=0"])
        XCTAssertEqual(events.all.count, 1)
        guard case .failed(let text) = events.all.first else { return XCTFail("\(events.all)") }
        XCTAssertTrue(text.contains("0x50000065"), text)
        XCTAssertTrue(text.contains("invalid DAX channel"), text)
        // Not left half-open: a later start asks again, without re-registering.
        transport.clearWritten()
        driver.startReceiveAudio()
        XCTAssertEqual(transport.commands, ["slice set 0 dax=1", Self.rxCreate1])
        driver.stop()
    }

    func testStartingTwiceSendsOnce() {
        let (driver, transport, _, events) = receiveRig(dax: 1)
        driver.startReceiveAudio()
        driver.startReceiveAudio()
        transport.reply(to: Self.rxCreate1, code: "0", message: "0x04000009")
        driver.startReceiveAudio()
        XCTAssertEqual(transport.commands.filter { $0.hasPrefix("stream create") }.count, 1)
        XCTAssertEqual(transport.commands.filter { $0.hasPrefix("client udpport") }.count, 1)
        XCTAssertEqual(events.all, [.started])
        driver.stop()
    }

    func testAStopBeforeTheRadioAnswersRemovesTheStreamItThenNames() {
        let (driver, transport, _, events) = receiveRig(dax: 1)
        driver.startReceiveAudio()
        driver.stopReceiveAudio()
        XCTAssertEqual(events.all, [.stopped])
        transport.reply(to: Self.rxCreate1, code: "0", message: "0x04000009")
        XCTAssertEqual(transport.commands.last, "stream remove 0x4000009")
        XCTAssertEqual(events.all, [.stopped], "a stream nobody wants is not reported started")
        driver.stop()
    }

    func testADisconnectStopsTheStream() {
        let (driver, transport, udp, events) = receiveRig(dax: 0)
        driver.startReceiveAudio()
        transport.reply(to: Self.rxCreate1, code: "0", message: "0x04000009")
        transport.clearWritten()
        driver.stop()
        XCTAssertEqual(transport.commands, ["stream remove 0x4000009", "slice set 0 dax=0"])
        XCTAssertEqual(events.all, [.started, .stopped])
        XCTAssertEqual(udp.closed, 1)
    }

    func testTheRadioRemovingOurStreamIsReported() {
        let (driver, transport, _, events) = receiveRig(dax: 1)
        driver.startReceiveAudio()
        transport.reply(to: Self.rxCreate1, code: "0", message: "0x04000009")
        transport.feed("S0|stream 0x04000009 removed\n")
        XCTAssertEqual(events.all.count, 2)
        guard case .failed = events.all.last else { return XCTFail("\(events.all)") }
        transport.clearWritten()
        driver.stopReceiveAudio()
        XCTAssertEqual(transport.commands, [], "nothing left to remove")
        driver.stop()
    }

    func testARadioNotReachedOverTheNetworkCannotReceive() {
        final class SerialOnly: SerialTransport, @unchecked Sendable {
            var isOpen = true
            var onReceive: (@Sendable (Data) -> Void)?
            func open(baudRate: Int) throws {}
            func close() {}
            func set(line: SerialLine, active: Bool) {}
            func write(_ data: Data) {}
        }
        let driver = FlexRadioDriver()
        let events = ReceiveEvents()
        driver.onReceiveAudioEvent = { events.append($0) }
        driver.start(transport: SerialOnly())
        driver.startReceiveAudio()
        guard case .failed = events.all.first else { return XCTFail("\(events.all)") }
        driver.stop()
    }

    /// The whole receive exchange, start to disconnect, never keys: no
    /// `xmit`, no `transmit set`, no `tx=1`, and no datagram sent.
    func testNothingInTheReceiveExchangeTransmits() {
        let (driver, transport, udp, _) = receiveRig(dax: 0)
        driver.startReceiveAudio()
        transport.reply(to: Self.rxCreate1, code: "0", message: "0x04000009")
        transport.feed("S1A2B3C4|stream 0x04000009 type=dax_rx dax_channel=1 slice=0 client_handle=0x1A2B3C4\n")
        udp.deliver(Self.rxPacket(streamID: 0x04000009, pairs: [(0.1, 0.1)]))
        driver.stopReceiveAudio()
        driver.startReceiveAudio()
        transport.reply(to: Self.rxCreate1, code: "50000064", message: "")
        driver.startReceiveAudio()
        driver.stop()
        let all = transport.commands
        XCTAssertFalse(all.contains { $0.contains("xmit") || $0.contains("transmit set") || $0.contains("tx=1") }, "\(all)")
        XCTAssertEqual(udp.sent, [])
    }

    /// One `client udpport` per session, whichever path asks first: the
    /// radio sends receive audio to the port registered, and the wiki calls
    /// changing it once streaming has begun undefined.
    func testReceiveThenTransmitShareOneSocketAndOnePort() {
        let (driver, transport, _, _) = receiveRig(dax: 1)
        driver.startReceiveAudio()
        transport.reply(to: Self.rxCreate1, code: "0", message: "0x04000009")
        transport.clearWritten()
        driver.transmitAudio(clip, play: 1)
        XCTAssertEqual(transport.commands, ["dax audio set 1 tx=1", "stream create type=dax_tx"])
        driver.stopTransmitAudio()
        driver.stop()
    }

    func testTransmitThenReceiveShareOneSocketAndOnePort() {
        let (driver, transport, _, events) = receiveRig(dax: 1)
        driver.transmitAudio(clip, play: 1)
        driver.stopTransmitAudio()
        transport.clearWritten()
        driver.startReceiveAudio()
        XCTAssertEqual(transport.commands, [Self.rxCreate1])
        transport.reply(to: Self.rxCreate1, code: "0", message: "0x04000009")
        XCTAssertEqual(events.all, [.started])
        driver.stop()
    }

    // MARK: Who owns a DAX channel the driver assigned
    //
    // A channel receive assigned stops being receive's to give back once the
    // transmit claim names it; a channel the transmit claim assigned is the
    // slice's own as far as receive is concerned.

    func testReceiveDoesNotGiveBackAChannelTheTransmitClaimHolds() {
        let (driver, transport, _, events) = receiveRig(dax: 0)
        driver.startReceiveAudio()
        transport.reply(to: Self.rxCreate1, code: "0", message: "0x04000009")
        driver.transmitAudio(clip, play: 1)
        XCTAssertTrue(transport.commands.contains("dax audio set 1 tx=1"), "\(transport.commands)")
        driver.stopTransmitAudio()
        transport.clearWritten()
        driver.stopReceiveAudio()
        XCTAssertEqual(transport.commands, ["stream remove 0x4000009"])
        XCTAssertEqual(events.all, [.started, .stopped])
        driver.stop()
        XCTAssertFalse(transport.commands.contains("slice set 0 dax=0"), "\(transport.commands)")
    }

    func testTheRadioClosingReceiveDoesNotGiveBackAChannelTheTransmitClaimHolds() {
        let (driver, transport, _, _) = receiveRig(dax: 0)
        driver.startReceiveAudio()
        transport.reply(to: Self.rxCreate1, code: "0", message: "0x04000009")
        driver.transmitAudio(clip, play: 1)
        driver.stopTransmitAudio()
        transport.clearWritten()
        transport.feed("S0|stream 0x04000009 removed\n")
        XCTAssertFalse(transport.commands.contains("slice set 0 dax=0"), "\(transport.commands)")
        driver.stop()
    }

    func testReceiveAfterATransmitClaimAssignedTheChannelUsesItAndGivesNothingBack() {
        let (driver, transport, _, _) = receiveRig(dax: 0)
        driver.transmitAudio(clip, play: 1)
        XCTAssertEqual(transport.commands,
                       ["client udpport 51234", "dax audio set 1 slice=0 tx=1", "stream create type=dax_tx"],
                       "the transmit path alone, as before")
        driver.stopTransmitAudio()
        transport.clearWritten()
        driver.startReceiveAudio()
        XCTAssertEqual(transport.commands, [Self.rxCreate1], "no second assignment")
        transport.reply(to: Self.rxCreate1, code: "0", message: "0x04000009")
        transport.clearWritten()
        driver.stopReceiveAudio()
        XCTAssertEqual(transport.commands, ["stream remove 0x4000009"])
        driver.stop()
    }

    func testAStartWithNoReplyThenADisconnectLeavesTheNextSessionFree() {
        let (driver, transport, _, _) = receiveRig(dax: 1)
        driver.startReceiveAudio()
        driver.stop()
        // A new session opens a socket of its own (the rig's factory allows one).
        driver.makeUDPSocket = { _, _ in FakeUDP() }
        driver.start(transport: transport)
        transport.feed("H1A2B3C4\n")
        transport.feed("S0|slice 0 in_use=1 RF_frequency=14.080000 mode=DIGL active=1 tx=1 dax=1\n")
        transport.clearWritten()
        driver.startReceiveAudio()
        XCTAssertEqual(transport.commands, ["client udpport 51234", Self.rxCreate1])
        driver.stop()
    }

    /// A disconnect that lands while a start is still opening its socket:
    /// the start does not carry on into the next session, and that session
    /// opens and registers a socket of its own.
    func testADisconnectDuringAStartLeavesTheNextSessionFree() {
        let transport = MockNetworkTransport()
        let driver = FlexRadioDriver()
        let first = FakeUDP(), second = FakeUDP()
        nonisolated(unsafe) var made = 0
        driver.makeUDPSocket = { _, _ in
            made += 1
            if made == 1 { driver.stop(); return first }
            return second
        }
        let events = ReceiveEvents()
        driver.onReceiveAudioEvent = { events.append($0) }
        driver.start(transport: transport)
        transport.feed("H1A2B3C4\n")
        transport.feed("S0|slice 0 in_use=1 RF_frequency=14.080000 mode=DIGL active=1 tx=1 dax=1\n")
        driver.startReceiveAudio()
        XCTAssertEqual(first.closed, 1, "the socket opened for a session that ended is closed")
        XCTAssertEqual(events.all, [.stopped])

        driver.start(transport: transport)
        transport.feed("H1A2B3C4\n")
        transport.feed("S0|slice 0 in_use=1 RF_frequency=14.080000 mode=DIGL active=1 tx=1 dax=1\n")
        transport.clearWritten()
        driver.startReceiveAudio()
        XCTAssertEqual(transport.commands, ["client udpport 51234", Self.rxCreate1])
        XCTAssertEqual(made, 2)
        driver.stop()
    }
}
