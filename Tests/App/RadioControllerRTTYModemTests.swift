import XCTest
@testable import QSOPartyLogger

/// RTTY sent and read by the radio's own modem (`TextModemCapable`), or by
/// this app's — chosen, never fallen back to (Article 11, "RTTY", as amended
/// 2026-12-09 and 2026-12-17; design 2026-12-09, "The Elecraft radios' own
/// modem"). A radio with one road uses it whatever the setting says; a radio
/// with both follows the operator's choice, and the choice commands no mode.
/// The text road reports the same `TransmitAudioEvent`s under the same play
/// numbers a recording does, so the queue, Esc and the pane's pause are the
/// ones the tones use. Over fake drivers and a fake player: no serial port
/// but `/dev/null`, no audio device, nothing keyed but by a send.
@MainActor
final class RadioControllerRTTYModemTests: XCTestCase {

    typealias FakePlayer = RadioControllerRecordingTests.FakePlayer
    typealias CATDriver = RadioControllerRTTYSoundCardTests.CATDriver

    /// A radio whose own modem takes text over CAT. It records everything it
    /// is told; the test plays the radio's side by calling `report`.
    class ModemDriver: TextModemCapable, @unchecked Sendable {
        var onStateChange: (@Sendable (RadioState) -> Void)?
        var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
        var onTextReceived: (@Sendable (String) -> Void)?
        var onTextSendEvent: (@Sendable (Int, TransmitAudioEvent) -> Void)?
        var textModemDialRelation: RTTYDialRelation? = .markIsDial(audio: nil)
        var textModemUnreadyReason: String?
        /// Declared here, not on a subclass: the conformance is this class's,
        /// so a subclass's own property would never be read through it.
        var textModemSendRefusal: String?
        /// Characters this modem will not be handed.
        var refused: Set<Character> = []
        /// What the driver was told, in order: `start`, `select(true)`, …
        var log: [String] = []
        var selections: [Bool] = []
        var sends: [(text: String, play: Int)] = []
        var textStops = 0
        var modes: [String] = []
        func start(transport: any SerialTransport) { log.append("start") }
        func stop() {}
        func setFrequency(hz: Int) {}
        func setMode(rawMode: String) { modes.append(rawMode) }
        func setKeyerSpeed(wpm: Int) {}
        func selectTextModem(_ on: Bool) {
            selections.append(on)
            log.append("select(\(on))")
        }
        func startTextReceive() {}
        func stopTextReceive() {}
        func sendText(_ text: String, play: Int) { sends.append((text, play)) }
        func stopText() { textStops += 1 }
        func textModemUnsendable(in text: String) -> [Character] { text.filter { refused.contains($0) } }

        /// The radio's word about a play, as the driver would pass it on.
        func report(_ event: TransmitAudioEvent, play: Int) { onTextSendEvent?(play, event) }
    }

    /// A radio with both roads: its own modem, and tones this app makes
    /// through a sound card, keyed over CAT.
    final class BothDriver: ModemDriver, RTTYTonesCapable, TransmitControlCapable {
        var rttyDialRelation: RTTYDialRelation? = .markIsDial(audio: .lower)
        var rttyTones = RTTYTones.lowerSideband
        var rttyUnreadyReason: String?
        var rttySendRefusal: String?
        var keys: [Bool] = []
        func setTransmit(_ on: Bool) { keys.append(on) }
    }

    static let dial = 14_085_000

    private struct Rig {
        let radio: RadioController
        let store: RTTYStore
        let settings: AppSettings
        let players: RadioControllerRTTYSoundCardTests.Players
    }

    /// A scratch suite, never the operator's preferences: output "codec",
    /// PTT over CAT, the modem choice as given.
    private func makeSettings(_ choice: RTTYModemChoice = .radioModem) -> AppSettings {
        let suite = "RadioControllerRTTYModemTests-\(UUID().uuidString)"
        let defaults = UserDefaults(suiteName: suite)!
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        let s = AppSettings(defaults: defaults)
        s.radioID = "elecraft-k3"
        s.portPath = "/dev/null"
        s.voiceOutputDeviceUID = "codec"
        s.voicePTT = .radioCommand
        s.rttyLevel = 0.25
        s.rttyModemChoice = choice
        return s
    }

    /// Connected to `driver`, which has reported a state; the station in RTTY.
    private func rig(_ driver: any RadioDriver, settings: AppSettings? = nil) -> Rig {
        let radio = RadioController()
        radio.makeDriver = { _ in driver }
        radio.resolveOutputDevice = { $0 == "codec" ? "USB Audio CODEC" : nil }
        radio.audioInputDeviceID = { _ in nil }
        radio.watchAudioDevices = { _ in NSObject() }
        let players = RadioControllerRTTYSoundCardTests.Players()
        radio.makeVoicePlayer = {
            let player = FakePlayer()
            players.all.append(player)
            return player
        }
        let store = RTTYStore()
        radio.rttyStore = store
        let settings = settings ?? makeSettings()
        radio.connect(settings: settings)
        radio.driverDidReportState(RadioState(frequencyHz: Self.dial, rawMode: "RTTY",
                                              isTransmitting: false, dataSideband: nil))
        addTeardownBlock { @MainActor in radio.disconnect() }
        return Rig(radio: radio, store: store, settings: settings, players: players)
    }

    /// The driver's events hop to the main actor through a Task.
    private func settle(until condition: @escaping @MainActor () -> Bool) async {
        for _ in 0..<50 where !condition() {
            try? await Task.sleep(nanoseconds: 10_000_000)
        }
    }

    private func isText(_ source: RTTYStore.Source?) -> Bool {
        if case .text = source { return true }
        return false
    }

    // MARK: Which road

    func testARadioWithOnlyAModemUsesItWhateverTheSettingSays() {
        for choice in RTTYModemChoice.allCases {
            let r = rig(ModemDriver(), settings: makeSettings(choice))
            XCTAssertTrue(r.radio.rttyUsesRadioModem, "\(choice)")
            XCTAssertFalse(r.radio.rttyOffersBothModems, "one modem: nothing to pick")
            XCTAssertEqual(r.radio.rttyStatus, .ready, "\(choice)")
            XCTAssertTrue(isText(r.radio.rttyReceiveSource), "\(choice)")
            XCTAssertFalse(r.radio.rttyHearsThroughASoundCard)
        }
    }

    func testARadioWithOnlyTonesUsesThemWhateverTheSettingSays() {
        for choice in RTTYModemChoice.allCases {
            let r = rig(CATDriver(), settings: makeSettings(choice))
            XCTAssertFalse(r.radio.rttyUsesRadioModem, "\(choice)")
            XCTAssertFalse(r.radio.rttyOffersBothModems)
            XCTAssertTrue(r.radio.rttyHearsThroughASoundCard, "\(choice)")
            XCTAssertFalse(isText(r.radio.rttyReceiveSource))
            XCTAssertEqual(r.radio.rttyStatus, .ready, "\(choice)")
        }
    }

    func testARadioWithBothFollowsTheSetting() {
        let onModem = rig(BothDriver(), settings: makeSettings(.radioModem))
        XCTAssertTrue(onModem.radio.rttyOffersBothModems)
        XCTAssertTrue(onModem.radio.rttyUsesRadioModem)
        XCTAssertTrue(isText(onModem.radio.rttyReceiveSource))
        XCTAssertFalse(onModem.radio.rttyHearsThroughASoundCard, "no sound-card rows on the radio's modem")

        let onTones = rig(BothDriver(), settings: makeSettings(.appModem))
        XCTAssertTrue(onTones.radio.rttyOffersBothModems)
        XCTAssertFalse(onTones.radio.rttyUsesRadioModem)
        XCTAssertFalse(isText(onTones.radio.rttyReceiveSource))
        XCTAssertTrue(onTones.radio.rttyHearsThroughASoundCard)
        XCTAssertEqual(onTones.radio.rttyStatus, .ready)
    }

    /// Design call 9: the radio's own modem is the default where a radio has
    /// one. Stored as a token, never shown; an unreadable one is the default.
    func testTheChoiceStartsOnTheRadiosModem() throws {
        let suite = "RadioControllerRTTYModemTests-\(UUID().uuidString)"
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suite) }
        XCTAssertEqual(AppSettings(defaults: defaults).rttyModemChoice, .radioModem)
        AppSettings(defaults: defaults).rttyModemChoice = .appModem
        XCTAssertEqual(AppSettings(defaults: defaults).rttyModemChoice, .appModem, "kept")
        defaults.set("FSK", forKey: "rttyModemChoice")
        XCTAssertEqual(AppSettings(defaults: defaults).rttyModemChoice, .radioModem)
    }

    /// The driver is told before it starts polling — so the first report it
    /// makes is already about the road chosen — and again only when the
    /// choice changes.
    func testTheDriverIsToldTheChoiceAtConnectAndOnChange() {
        let driver = BothDriver()
        let r = rig(driver)
        XCTAssertEqual(driver.log.first, "select(true)", "told before it starts: \(driver.log)")
        XCTAssertEqual(driver.selections, [true])
        r.settings.rttyModemChoice = .appModem
        r.radio.refreshRTTYPath(settings: r.settings)
        XCTAssertEqual(driver.selections, [true, false])
        r.radio.refreshRTTYPath(settings: r.settings)
        XCTAssertEqual(driver.selections, [true, false], "the same choice again tells nothing")
        r.settings.rttyModemChoice = .radioModem
        r.radio.refreshRTTYPath(settings: r.settings)
        XCTAssertEqual(driver.selections, [true, false, true])
        XCTAssertEqual(driver.modes, [], "no mode is commanded")

        // A radio with only the modem is told it is in use, whatever the setting.
        let only = ModemDriver()
        _ = rig(only, settings: makeSettings(.appModem))
        XCTAssertEqual(only.selections, [true])
    }

    // MARK: Sending

    func testASendHandsTheModemTheTextAndEndsOnItsRealFinish() async {
        let driver = ModemDriver()
        let r = rig(driver)
        r.radio.sendRTTY("cq test de ke5cw", settings: r.settings)
        XCTAssertEqual(driver.sends.map(\.text), ["CQ TEST DE KE5CW"])
        XCTAssertTrue(r.radio.rttyIsSending)
        XCTAssertTrue(r.store.isTransmitting, "the pane takes no text while this station sends")
        XCTAssertEqual(r.store.lines.last?.text, "CQ TEST DE KE5CW")
        XCTAssertEqual(r.store.lines.last?.isOwn, true)
        XCTAssertTrue(r.players.all.isEmpty, "no tones, no player")
        let play = driver.sends[0].play
        let ended = Task { await r.radio.waitUntilRTTYIdle() }
        driver.report(.started, play: play)
        await settle { false }
        XCTAssertTrue(r.radio.rttyIsSending, "started is not the end")
        driver.report(.finished, play: play)
        await settle { !r.radio.rttyIsSending }
        XCTAssertFalse(r.radio.rttyIsSending)
        XCTAssertFalse(r.store.isTransmitting)
        let end = await ended.value
        XCTAssertEqual(end, .finished)
    }

    func testASecondSendWaitsAndStartsOnFinished() async {
        let driver = ModemDriver()
        let r = rig(driver)
        r.radio.sendRTTY("CQ TEST", settings: r.settings)
        r.radio.sendRTTY("TU KE5CW", settings: r.settings)
        XCTAssertEqual(driver.sends.count, 1, "the second waits")
        XCTAssertTrue(r.radio.rttyHasQueued)
        driver.report(.finished, play: driver.sends[0].play)
        await settle { driver.sends.count == 2 }
        XCTAssertEqual(driver.sends.map(\.text), ["CQ TEST", "TU KE5CW"])
        XCTAssertNotEqual(driver.sends[1].play, driver.sends[0].play)
        XCTAssertTrue(r.radio.rttyIsSending)
    }

    func testEscStopsTheTextAndEmptiesTheQueue() async {
        let driver = ModemDriver()
        let r = rig(driver)
        r.radio.sendRTTY("CQ TEST", settings: r.settings)
        r.radio.sendRTTY("TU KE5CW", settings: r.settings)
        r.radio.abortTransmission(settings: r.settings)
        XCTAssertEqual(driver.textStops, 1)
        XCTAssertFalse(r.radio.rttyIsSending)
        XCTAssertFalse(r.radio.rttyHasQueued)
        // The radio's own word about the play stopped changes nothing.
        driver.report(.stopped, play: driver.sends[0].play)
        driver.report(.finished, play: driver.sends[0].play)
        await settle { false }
        XCTAssertEqual(driver.sends.count, 1, "the queued message is never sent")
        XCTAssertNil(r.radio.lastError)
    }

    func testALateEventFromTheMessageBeforeIsIgnored() async {
        let driver = ModemDriver()
        let r = rig(driver)
        r.radio.sendRTTY("CQ TEST", settings: r.settings)
        r.radio.abortTransmission(settings: r.settings)
        r.radio.sendRTTY("TU KE5CW", settings: r.settings)
        XCTAssertEqual(driver.sends.count, 2)
        let (first, second) = (driver.sends[0].play, driver.sends[1].play)
        driver.report(.finished, play: first)
        await settle { false }
        XCTAssertTrue(r.radio.rttyIsSending, "the message before cannot end this one")
        driver.report(.finished, play: second)
        await settle { !r.radio.rttyIsSending }
        XCTAssertFalse(r.radio.rttyIsSending)
    }

    func testAFailureIsSaidAndEndsTheMessage() async {
        let driver = ModemDriver()
        let r = rig(driver)
        r.radio.sendRTTY("CQ TEST", settings: r.settings)
        driver.report(.failed("The radio took the text and did not transmit."), play: driver.sends[0].play)
        await settle { !r.radio.rttyIsSending }
        XCTAssertFalse(r.radio.rttyIsSending)
        XCTAssertEqual(r.radio.lastError?.summary, "RTTY message not sent")
        XCTAssertTrue(r.radio.lastError?.detail.contains("did not transmit") ?? false)
    }

    /// What the modem will not be handed is left out of what is sent and of
    /// the line the pane shows; nothing left at all sends nothing.
    func testWhatTheModemRefusesIsLeftOut() {
        let driver = ModemDriver()
        driver.refused = [";", "<"]
        let r = rig(driver)
        r.radio.sendRTTY("CQ; <TEST", settings: r.settings)
        XCTAssertEqual(driver.sends.map(\.text), ["CQ TEST"])
        XCTAssertEqual(r.store.lines.last?.text, "CQ TEST")
        r.radio.abortTransmission(settings: r.settings)
        r.radio.sendRTTY(";<", settings: r.settings)
        XCTAssertEqual(driver.sends.count, 1, "nothing the modem takes: nothing sent")
        XCTAssertFalse(r.radio.rttyIsSending)
    }

    /// The Messages editor's note asks the road in use what it leaves out:
    /// on the radio's own modem, the modem; on this app's, nothing beyond
    /// Baudot (nil).
    func testTheModemIsAskedWhatItRefusesOnlyOnItsRoad() {
        let driver = BothDriver()
        driver.refused = ["("]
        let r = rig(driver)
        XCTAssertEqual(r.radio.rttyModemUnsendable(in: "CQ (TEST)"), ["("])
        r.settings.rttyModemChoice = .appModem
        r.radio.refreshRTTYPath(settings: r.settings)
        XCTAssertNil(r.radio.rttyModemUnsendable(in: "CQ (TEST)"))
        let tones = rig(CATDriver())
        XCTAssertNil(tones.radio.rttyModemUnsendable(in: "CQ (TEST)"))
    }

    // MARK: Never a fallback (Article 11)

    func testAModemNotInItsModeLeavesTheKeysInertWithTheDriversWords() {
        let driver = BothDriver()
        let reason = "The radio's own modem sends RTTY in its own data mode. Type RTTY in the call field to select it."
        driver.textModemDialRelation = nil
        driver.textModemUnreadyReason = reason
        let r = rig(driver)
        XCTAssertNotNil(driver.rttyDialRelation, "precondition: the tones would be ready")
        XCTAssertEqual(r.radio.rttyStatus, .notReady(reason: reason))
        XCTAssertFalse(r.radio.rttyPaneShows)
        XCTAssertEqual(r.radio.rttyPaneHiddenReason, reason)
        r.radio.sendRTTY("CQ TEST", settings: r.settings)
        XCTAssertTrue(driver.sends.isEmpty)
        XCTAssertTrue(r.players.all.isEmpty, "no tones: never a fallback")
        XCTAssertEqual(driver.keys, [])
    }

    func testTonesNotReadyNeverSendsThroughTheModem() {
        let driver = BothDriver()
        let reason = "This app's RTTY tones need the radio's audio data mode."
        driver.rttyDialRelation = nil
        driver.rttyUnreadyReason = reason
        let r = rig(driver, settings: makeSettings(.appModem))
        XCTAssertNotNil(driver.textModemDialRelation, "precondition: the modem would be ready")
        XCTAssertEqual(r.radio.rttyStatus, .notReady(reason: reason))
        r.radio.sendRTTY("CQ TEST", settings: r.settings)
        XCTAssertTrue(driver.sends.isEmpty, "never a fallback")
        XCTAssertTrue(r.players.all.isEmpty)
    }

    /// Review 10-2: a refusal belongs to the road it is about. The tones
    /// road's (`rttySendRefusal`) — this app's tones not yet proven through
    /// the radio — says nothing about the radio's own modem, which sends.
    /// Rewritten on purpose: until this change the tones' refusal held on
    /// both roads (9010aa8, bd13d54), which would have blocked a radio's own
    /// modem for the other road's bench.
    func testATonesRefusalLeavesTheModemRoadSending() {
        let driver = BothDriver()
        driver.rttySendRefusal = "Not yet tried on the air."
        let r = rig(driver)
        XCTAssertTrue(r.radio.rttyUsesRadioModem)
        XCTAssertEqual(r.radio.rttyStatus, .ready)
        r.radio.sendRTTY("CQ TEST", settings: r.settings)
        XCTAssertEqual(driver.sends.map(\.text), ["CQ TEST"])
        XCTAssertTrue(r.players.all.isEmpty, "the modem's road: no tones")

        // On the tones road the same refusal holds, and nothing is played.
        let tones = BothDriver()
        tones.rttySendRefusal = "Not yet tried on the air."
        let t = rig(tones, settings: makeSettings(.appModem))
        XCTAssertFalse(t.radio.rttyUsesRadioModem)
        XCTAssertEqual(t.radio.rttyStatus, .notReady(reason: "Not yet tried on the air."))
        t.radio.sendRTTY("CQ TEST", settings: t.settings)
        XCTAssertTrue(t.players.all.isEmpty)
        XCTAssertTrue(tones.sends.isEmpty)
    }

    /// The mirror: the radio's own modem's refusal (`textModemSendRefusal`)
    /// holds on that road only, and this app's tones still go.
    func testAModemRefusalLeavesTheTonesRoadSending() {
        let driver = BothDriver()
        driver.textModemSendRefusal = "The radio's modem is not tried on the air yet."
        let r = rig(driver, settings: makeSettings(.appModem))
        XCTAssertFalse(r.radio.rttyUsesRadioModem)
        XCTAssertEqual(r.radio.rttyStatus, .ready)
        r.radio.sendRTTY("CQ TEST", settings: r.settings)
        XCTAssertEqual(r.players.all.count, 1, "the tones go")
        XCTAssertTrue(driver.sends.isEmpty, "and never through the modem")

        let modem = BothDriver()
        modem.textModemSendRefusal = "The radio's modem is not tried on the air yet."
        let m = rig(modem)
        XCTAssertTrue(m.radio.rttyUsesRadioModem)
        XCTAssertEqual(m.radio.rttyStatus, .notReady(reason: "The radio's modem is not tried on the air yet."))
        m.radio.sendRTTY("CQ TEST", settings: m.settings)
        XCTAssertTrue(modem.sends.isEmpty)
        XCTAssertTrue(m.players.all.isEmpty, "never a fallback to the tones")
    }

    /// A modem's refusal defaults to nil: a driver that says nothing sends.
    func testAModemThatStatesNoRefusalHasNone() {
        XCTAssertNil((RTTYStoreTests.TextModem() as any TextModemCapable).textModemSendRefusal)
    }

    /// Changing the choice commands nothing: the relation the new road
    /// states replaces the old one's, and a message on the air comes down.
    func testChangingTheChoiceMidMessageStopsItAndCommandsNoMode() {
        let driver = BothDriver()
        let r = rig(driver)
        r.radio.sendRTTY("CQ TEST", settings: r.settings)
        XCTAssertEqual(driver.sends.count, 1)
        r.settings.rttyModemChoice = .appModem
        r.radio.refreshRTTYPath(settings: r.settings)
        XCTAssertEqual(driver.textStops, 1)
        XCTAssertFalse(r.radio.rttyIsSending)
        XCTAssertEqual(driver.modes, [], "no mode commanded")
        XCTAssertTrue(r.players.all.isEmpty, "and no tones put on the air in its place")
        XCTAssertEqual(driver.keys, [])
    }

    /// The relation shown follows the road chosen at once, without waiting
    /// for the radio's next report: a choice the radio's mode does not suit
    /// takes the pane away with the driver's words.
    func testTheRelationFollowsTheChoiceWithoutAReport() {
        let driver = BothDriver()
        driver.textModemDialRelation = nil
        driver.textModemUnreadyReason = "Type RTTY in the call field to select it."
        let r = rig(driver, settings: makeSettings(.appModem))
        XCTAssertTrue(r.radio.rttyPaneShows)
        r.settings.rttyModemChoice = .radioModem
        r.radio.refreshRTTYPath(settings: r.settings)
        XCTAssertFalse(r.radio.rttyPaneShows)
        XCTAssertEqual(r.radio.rttyPaneHiddenReason, "Type RTTY in the call field to select it.")
    }

    func testNothingIsSentOnConnectOrWhenThePaneShows() {
        let driver = BothDriver()
        let r = rig(driver)
        r.store.update(showing: r.radio.rttyPaneShows, source: r.radio.rttyReceiveSource, reason: nil)
        XCTAssertEqual(r.store.status, .receiving)
        XCTAssertTrue(driver.sends.isEmpty)
        XCTAssertEqual(driver.textStops, 0)
        XCTAssertEqual(driver.keys, [])
        XCTAssertTrue(r.players.all.isEmpty)
    }
}
