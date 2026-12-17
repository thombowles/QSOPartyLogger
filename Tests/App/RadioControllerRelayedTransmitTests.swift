import XCTest
@testable import QSOPartyLogger

/// A transmit the app relays for a linked program (Article 11, amended
/// 2026-12-06): keyed only by an explicit call, never by connecting; Esc and
/// a disconnect end it before the driver goes; unkeying when nothing is held
/// sends nothing; and anything else the app puts on the air takes the key
/// from it, so a held key never outlives its owner.
///
/// The harness is `RadioControllerRecordingTests`' — a serial radio on
/// `/dev/null` — with `makeDriver` handing in a fake that records every
/// `setTransmit`, since a real driver's bytes vanish into `/dev/null`.
@MainActor
final class RadioControllerRelayedTransmitTests: XCTestCase {

    /// Keyable over CAT: records what it was told.
    final class KeyableDriver: TransmitControlCapable, @unchecked Sendable {
        var onStateChange: (@Sendable (RadioState) -> Void)?
        var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
        var transmits: [Bool] = []
        var frequencies: [Int] = []
        func start(transport: any SerialTransport) {}
        func stop() {}
        func setFrequency(hz: Int) { frequencies.append(hz) }
        func setMode(rawMode: String) {}
        func setKeyerSpeed(wpm: Int) {}
        func setTransmit(_ on: Bool) { transmits.append(on) }
    }

    /// Keyable over CAT, with its own keyer and voice memories: every thing
    /// it is told, in one ordered list, so a test can see the unkey arrive
    /// before the message that takes the key.
    final class EventDriver: TransmitControlCapable, InternalKeyerDriver, VoiceMessageCapable,
                             @unchecked Sendable {
        enum Event: Equatable { case transmit(Bool), cw(String), stopCW, voice(Int), stopVoice }
        var onStateChange: (@Sendable (RadioState) -> Void)?
        var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
        var onVoiceKeyerStatusChange: (@Sendable (VoiceKeyerStatus) -> Void)?
        var onVoicePlaybackChange: (@Sendable (Bool) -> Void)?
        var onVoiceMessageDropped: (@Sendable (Int, VoiceMessageDropReason) -> Void)?
        var onVoiceBankChange: (@Sendable (Int) -> Void)?
        var events: [Event] = []
        var internalKeyerSendRefusal: String?
        func start(transport: any SerialTransport) {}
        func stop() {}
        func setFrequency(hz: Int) {}
        func setMode(rawMode: String) {}
        func setKeyerSpeed(wpm: Int) {}
        func setTransmit(_ on: Bool) { events.append(.transmit(on)) }
        func sendInternalKeyerText(_ text: String) { events.append(.cw(text)) }
        func stopInternalKeyer() { events.append(.stopCW) }
        func playVoiceMessage(memory: Int) { events.append(.voice(memory)) }
        func stopVoiceMessage() { events.append(.stopVoice) }
    }

    /// Keyable for a linked program by its own key — not over CAT: records
    /// what it was told, and can report the key lost.
    final class ProgramKeyableDriver: ProgramTransmitCapable, @unchecked Sendable {
        var onStateChange: (@Sendable (RadioState) -> Void)?
        var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
        var onProgramTransmitLost: (@Sendable (String) -> Void)?
        var keys: [Bool] = []
        func start(transport: any SerialTransport) {}
        func stop() {}
        func setFrequency(hz: Int) {}
        func setMode(rawMode: String) {}
        func setKeyerSpeed(wpm: Int) {}
        func setProgramTransmit(_ on: Bool) { keys.append(on) }
    }

    /// A radio the app cannot key over CAT.
    final class PlainDriver: RadioDriver, @unchecked Sendable {
        var onStateChange: (@Sendable (RadioState) -> Void)?
        var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
        func start(transport: any SerialTransport) {}
        func stop() {}
        func setFrequency(hz: Int) {}
        func setMode(rawMode: String) {}
        func setKeyerSpeed(wpm: Int) {}
    }

    private func makeSettings() -> AppSettings {
        let s = AppSettings(defaults: Preferences.store)
        s.radioID = "elecraft-k3"
        s.portPath = "/dev/null"
        s.voiceOutputDeviceUID = "codec"
        s.voicePTT = .vox
        s.voiceLevel = 0.5
        s.voicePTTLeadMs = 90
        return s
    }

    private let clip = VoiceAudio(sampleRate: 48_000, samples: [0.5, 0.25])

    /// A controller connected to `driver`, with the player and device seams
    /// faked the way `RadioControllerRecordingTests` fakes them.
    private func connected(to driver: any RadioDriver,
                           player: RadioControllerRecordingTests.FakePlayer = .init(),
                           settings: AppSettings? = nil) -> RadioController {
        let radio = RadioController()
        radio.makeDriver = { _ in driver }
        radio.makeVoicePlayer = { player }
        radio.resolveOutputDevice = { _ in "USB Audio CODEC" }
        radio.connect(settings: settings ?? makeSettings())
        XCTAssertTrue(radio.isConnected)
        return radio
    }

    // MARK: Keying

    func testKeysAndUnkeysThroughTheDriver() {
        let driver = KeyableDriver()
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        XCTAssertTrue(radio.canRelayTransmit)

        XCTAssertTrue(radio.setRelayedTransmit(true, label: "WSJT-X"))
        XCTAssertEqual(driver.transmits, [true])
        XCTAssertTrue(radio.isTransmitting)
        XCTAssertEqual(radio.nowSending, "WSJT-X")
        XCTAssertEqual(radio.relayedTransmitLabel, "WSJT-X")

        XCTAssertTrue(radio.setRelayedTransmit(false, label: "WSJT-X"))
        XCTAssertEqual(driver.transmits, [true, false])
        XCTAssertNil(radio.nowSending)
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertFalse(radio.isTransmitting)
    }

    func testConnectingKeysNothing() {
        let driver = KeyableDriver()
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        XCTAssertEqual(driver.transmits, [], "no TX on connect (Article 11)")
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertNil(radio.nowSending)
    }

    func testASecondKeyWhileHeldSendsNothingMore() {
        let driver = KeyableDriver()
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        radio.setRelayedTransmit(true, label: "WSJT-X")
        XCTAssertTrue(radio.setRelayedTransmit(true, label: "WSJT-X"))
        XCTAssertEqual(driver.transmits, [true])
    }

    func testNoRadioReturnsFalse() {
        let radio = RadioController()
        XCTAssertFalse(radio.canRelayTransmit)
        XCTAssertFalse(radio.setRelayedTransmit(true, label: "WSJT-X"))
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertNil(radio.nowSending)
        XCTAssertFalse(radio.isTransmitting)
    }

    func testDriverWithoutTransmitControlReturnsFalseAndSendsNothing() {
        let radio = connected(to: PlainDriver())
        defer { radio.disconnect() }
        XCTAssertFalse(radio.canRelayTransmit)
        XCTAssertFalse(radio.setRelayedTransmit(true, label: "WSJT-X"))
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertNil(radio.nowSending)
    }

    func testUnkeyWhenNotHeldSendsNothing() {
        let driver = KeyableDriver()
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        XCTAssertTrue(radio.setRelayedTransmit(false, label: "WSJT-X"))
        XCTAssertEqual(driver.transmits, [])
    }

    // MARK: What ends it

    func testAbortTransmissionUnkeys() {
        let driver = KeyableDriver()
        let settings = makeSettings()
        let radio = connected(to: driver, settings: settings)
        defer { radio.disconnect() }
        radio.setRelayedTransmit(true, label: "WSJT-X")
        radio.abortTransmission(settings: settings)
        XCTAssertEqual(driver.transmits, [true, false])
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertNil(radio.nowSending)
    }

    func testAbortWithNothingHeldSendsNoUnkey() {
        let driver = KeyableDriver()
        let settings = makeSettings()
        let radio = connected(to: driver, settings: settings)
        defer { radio.disconnect() }
        radio.abortTransmission(settings: settings)
        XCTAssertEqual(driver.transmits, [])
    }

    func testDisconnectUnkeysBeforeTheDriverGoes() {
        let driver = KeyableDriver()
        let radio = connected(to: driver)
        radio.setRelayedTransmit(true, label: "WSJT-X")
        radio.disconnect()
        XCTAssertEqual(driver.transmits, [true, false])
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertNil(radio.nowSending)
    }

    /// A CW message the operator sends takes the key: the relayed transmit is
    /// unkeyed first, so the badge never shows CW over a key nobody owns.
    func testACWSendEndsTheRelayedTransmit() {
        let driver = KeyableDriver()
        let settings = makeSettings()
        let radio = connected(to: driver, settings: settings)
        defer { radio.disconnect() }
        radio.setRelayedTransmit(true, label: "WSJT-X")
        radio.sendCW("CQ TEST", settings: settings)
        XCTAssertEqual(driver.transmits, [true, false])
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertEqual(radio.nowSending, "CQ TEST")
    }

    func testARecordingPlayEndsTheRelayedTransmit() {
        let driver = KeyableDriver()
        let player = RadioControllerRecordingTests.FakePlayer()
        let settings = makeSettings()
        let radio = connected(to: driver, player: player, settings: settings)
        RadioControllerRecordingTests.inAVoiceMode(radio)
        defer { radio.disconnect() }
        radio.setRelayedTransmit(true, label: "WSJT-X")
        radio.playRecording(clip, caption: "M1 CQ", settings: settings)
        XCTAssertEqual(driver.transmits, [true, false])
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertEqual(radio.nowSending, "M1 CQ")
        XCTAssertEqual(player.plays.count, 1)
    }

    /// The other direction: a relayed key takes over from a recording on the
    /// air, which is stopped (and unkeys) before the relay keys.
    func testARelayedKeyStopsARecordingOnTheAir() {
        let driver = KeyableDriver()
        let player = RadioControllerRecordingTests.FakePlayer()
        let settings = makeSettings()
        let radio = connected(to: driver, player: player, settings: settings)
        RadioControllerRecordingTests.inAVoiceMode(radio)
        defer { radio.disconnect() }
        radio.playRecording(clip, caption: "M1 CQ", settings: settings)
        radio.setRelayedTransmit(true, label: "WSJT-X")
        XCTAssertEqual(player.stops, 1)
        XCTAssertFalse(radio.isVoicePlaying)
        XCTAssertEqual(radio.nowSending, "WSJT-X")
        XCTAssertEqual(driver.transmits, [true])
    }

    /// With a relayed transmit never requested, the recordings path still
    /// picks its own keying — the assertion
    /// `RadioControllerRecordingTests.testRadioCommandPTTIsReadyOnADriverThatKeysOverCAT`
    /// makes, re-run on a driver this file's harness supplies.
    func testAVoiceRecordingStillPicksItsOwnPath() {
        let driver = KeyableDriver()
        let player = RadioControllerRecordingTests.FakePlayer()
        let settings = makeSettings()
        settings.voicePTT = .radioCommand
        let radio = connected(to: driver, player: player, settings: settings)
        RadioControllerRecordingTests.inAVoiceMode(radio)
        defer { radio.disconnect() }
        XCTAssertEqual(radio.voicePathStatus, .readyOverDevice(name: "USB Audio CODEC"))
        radio.playRecording(clip, caption: "M1 CQ", settings: settings)
        XCTAssertEqual(player.plays.count, 1)
        XCTAssertTrue(player.plays[0].keysRadio, "radio command: the player keys through the driver")
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertEqual(driver.transmits, [], "the app itself keyed nothing; the player owns the key")
    }

    // MARK: The order the radio hears (final review, I6)

    /// A radio keyed through its own keyer, with voice memories, so CW and a
    /// memory both reach the driver and land in its one event list.
    private func ownKeyerSettings() -> AppSettings {
        let s = makeSettings()
        s.radioID = "elecraft-kx"
        return s
    }

    private func connectedWithEvents() -> (RadioController, EventDriver, AppSettings) {
        let driver = EventDriver()
        let settings = ownKeyerSettings()
        let radio = connected(to: driver, settings: settings)
        radio.voiceDidChangeStatus(.available(count: 4))
        return (radio, driver, settings)
    }

    /// Final review Minor 10: a CW message the radio's keyer would not send
    /// as CW now is not handed over, and the operator is told why — never
    /// dropped without a word. Nothing it would have done is done: the
    /// relayed key stays, no badge claims CW.
    func testACWMessageTheRadiosKeyerRefusesIsNotSentAndSaysWhy() {
        let (radio, driver, settings) = connectedWithEvents()
        defer { radio.disconnect() }
        radio.setRelayedTransmit(true, label: "WSJT-X")
        driver.internalKeyerSendRefusal = "Change the mode to CW."
        radio.sendCW("CQ TEST", settings: settings)
        XCTAssertEqual(driver.events, [.transmit(true)], "nothing handed over, the key left alone")
        XCTAssertEqual(radio.nowSending, "WSJT-X")
        XCTAssertEqual(radio.lastError, RadioConnectionError(
            summary: "CW message not sent",
            detail: "The CW message did not go out — nothing went on the air: Change the mode to CW."))

        driver.internalKeyerSendRefusal = nil
        radio.sendCW("CQ TEST", settings: settings)
        XCTAssertEqual(driver.events, [.transmit(true), .transmit(false), .cw("CQ TEST")])
        XCTAssertEqual(radio.nowSending, "CQ TEST")
    }

    /// A voice memory the operator plays takes the key: the driver is told
    /// to unkey before it is told to play.
    func testAVoiceMemoryUnkeysTheRelayedTransmitBeforeItPlays() {
        let (radio, driver, _) = connectedWithEvents()
        defer { radio.disconnect() }
        radio.setRelayedTransmit(true, label: "WSJT-X")
        radio.playVoiceMessage(memory: 1, caption: "M1 CQ")
        XCTAssertEqual(driver.events, [.transmit(true), .transmit(false), .voice(1)])
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertEqual(radio.nowSending, "M1 CQ")
    }

    /// CW the operator sends takes the key the same way.
    func testCWUnkeysTheRelayedTransmitBeforeItIsSent() {
        let (radio, driver, settings) = connectedWithEvents()
        defer { radio.disconnect() }
        radio.setRelayedTransmit(true, label: "WSJT-X")
        radio.sendCW("CQ TEST", settings: settings)
        XCTAssertEqual(driver.events, [.transmit(true), .transmit(false), .cw("CQ TEST")])
        XCTAssertNil(radio.relayedTransmitLabel)
    }

    /// The other direction, for a voice memory on the air: it is stopped
    /// before the relay keys.
    func testARelayedKeyStopsAVoiceMemoryOnTheAirFirst() {
        let (radio, driver, _) = connectedWithEvents()
        defer { radio.disconnect() }
        radio.playVoiceMessage(memory: 2, caption: "M2 EXCH")
        radio.setRelayedTransmit(true, label: "WSJT-X")
        XCTAssertEqual(driver.events, [.voice(2), .stopVoice, .transmit(true)])
        XCTAssertEqual(radio.nowSending, "WSJT-X")
    }

    /// And for CW on the air.
    func testARelayedKeyStopsCWOnTheAirFirst() {
        let (radio, driver, settings) = connectedWithEvents()
        defer { radio.disconnect() }
        radio.sendCW("CQ TEST", settings: settings)
        radio.setRelayedTransmit(true, label: "WSJT-X")
        XCTAssertEqual(driver.events, [.cw("CQ TEST"), .stopCW, .transmit(true)])
        XCTAssertEqual(radio.nowSending, "WSJT-X")
    }

    /// The direct keyer's chunk and finish reports hop to the main actor. A
    /// CW send replaced by a relayed key reports both after the key is taken,
    /// and neither may paint over or clear the relay's badge.
    func testTheDirectKeyersLateReportsLeaveTheRelaysBadgeAlone() {
        let settings = makeSettings()   // direct keying: the keyer owns the line
        let radio = connected(to: KeyableDriver(), settings: settings)
        defer { radio.disconnect() }
        radio.sendCW("TEST", settings: settings)
        // The keyer thread starts the chunk and queues its report; the main
        // thread is held, so the report cannot land before the key is taken.
        Thread.sleep(forTimeInterval: 0.2)
        radio.setRelayedTransmit(true, label: "WSJT-X")
        // The keyer is aborted: its finish follows. Let both reports land.
        RunLoop.main.run(until: Date().addingTimeInterval(0.6))
        XCTAssertEqual(radio.relayedTransmitLabel, "WSJT-X")
        XCTAssertEqual(radio.nowSending, "WSJT-X", "the chunk's text and the finish's nil are both refused")
    }

    /// App quit gets the unkey written by closing the radio's transport
    /// (`DecodeListOwnership.applicationWillTerminate`), which holds only
    /// where the close runs behind the queued write — `SerialPort`. A radio
    /// keyed over CAT on any other transport would need its own wait — the
    /// one a radio keyed by its driver's own program key has, below.
    func testEveryRadioKeyedOverCATIsASerialRadio() {
        let keyable = RadioRegistry.all.filter { $0.makeDriver() is any TransmitControlCapable }
        XCTAssertFalse(keyable.isEmpty)
        for descriptor in keyable {
            guard case .serial = descriptor.connection else {
                return XCTFail("\(descriptor.id) is keyed over CAT on a network transport, whose close does not drain")
            }
        }
    }

    // MARK: A radio keyed by its driver's own key for a program

    func testKeysAndUnkeysThroughTheDriversOwnProgramKey() {
        let driver = ProgramKeyableDriver()
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        XCTAssertTrue(radio.canRelayTransmit)
        XCTAssertEqual(driver.keys, [], "no key on connect (Article 11)")

        XCTAssertTrue(radio.setRelayedTransmit(true, label: "WSJT-X"))
        XCTAssertTrue(radio.setRelayedTransmit(true, label: "WSJT-X"))
        XCTAssertEqual(driver.keys, [true])
        XCTAssertEqual(radio.nowSending, "WSJT-X")

        radio.setRelayedTransmit(false, label: "WSJT-X")
        XCTAssertEqual(driver.keys, [true, false])
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertNil(radio.nowSending)
    }

    func testEscAndDisconnectUnkeyTheDriversOwnProgramKey() {
        let driver = ProgramKeyableDriver()
        let settings = makeSettings()
        let radio = connected(to: driver, settings: settings)
        radio.setRelayedTransmit(true, label: "WSJT-X")
        radio.abortTransmission(settings: settings)
        XCTAssertEqual(driver.keys, [true, false])
        radio.setRelayedTransmit(true, label: "WSJT-X")
        radio.disconnect()
        XCTAssertEqual(driver.keys, [true, false, true, false])
    }

    /// The driver says the radio would not key, or dropped out. It has
    /// withdrawn the key itself, so the controller sends nothing more: it
    /// clears what it held and passes the reason on.
    func testALostProgramKeyClearsTheBadgeAndIsPassedOn() async {
        let driver = ProgramKeyableDriver()
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        var reasons: [String] = []
        radio.onRelayedTransmitLost = { reasons.append($0) }
        radio.setRelayedTransmit(true, label: "WSJT-X")

        driver.onProgramTransmitLost?("refused")
        await Task.yield()
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(reasons, ["refused"])
        XCTAssertNil(radio.relayedTransmitLabel)
        XCTAssertNil(radio.nowSending)
        XCTAssertEqual(driver.keys, [true], "the driver withdrew the key; nothing more is sent")
    }

    /// A report that arrives with nothing held — the app unkeyed first — is
    /// nobody's loss.
    func testALossReportedWithNothingHeldIsIgnored() async {
        let driver = ProgramKeyableDriver()
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        var reasons: [String] = []
        radio.onRelayedTransmitLost = { reasons.append($0) }
        driver.onProgramTransmitLost?("late")
        try? await Task.sleep(nanoseconds: 50_000_000)
        XCTAssertEqual(reasons, [])
    }

    /// App quit closes the radio's transport right behind the unkey. A
    /// serial port's close runs behind its queued writes; a network
    /// transport's does not, so it must be one that can be waited on, and
    /// every radio keyed this way over a network gets one.
    func testEveryRadioKeyedForAProgramOverTheNetworkGetsATransportThatDrains() {
        let keyable = RadioRegistry.all.filter { $0.makeDriver() is any ProgramTransmitCapable }
        XCTAssertFalse(keyable.isEmpty)
        for descriptor in keyable {
            guard case .network = descriptor.connection else { continue }
            // What the controller builds for it; never opened, so no socket.
            let transport = RadioController().makeNetworkTransport("localhost", descriptor.defaultNetworkPort ?? 1)
            XCTAssertNotNil(transport as? any DrainableTransport, descriptor.id)
        }
        XCTAssertEqual(RadioController.unkeyDrainTimeout, 0.2)
    }

    /// One ordered list shared by a fake driver and a fake transport, so a
    /// test can see the unkey, the wait and the close in the order they
    /// happened.
    final class Order: @unchecked Sendable {
        private let lock = NSLock()
        private var _events: [String] = []
        func add(_ event: String) { lock.withLock { _events.append(event) } }
        var events: [String] { lock.withLock { _events } }
    }

    final class OrderedProgramDriver: ProgramTransmitCapable, @unchecked Sendable {
        var onStateChange: (@Sendable (RadioState) -> Void)?
        var onKeyerSpeedChange: (@Sendable (Int) -> Void)?
        var onProgramTransmitLost: (@Sendable (String) -> Void)?
        let order: Order
        init(order: Order) { self.order = order }
        func start(transport: any SerialTransport) {}
        func stop() { order.add("stop") }
        func setFrequency(hz: Int) {}
        func setMode(rawMode: String) {}
        func setKeyerSpeed(wpm: Int) {}
        func setProgramTransmit(_ on: Bool) { order.add("key \(on)") }
    }

    /// A network transport that opens nothing and records being waited on
    /// and closed.
    final class OrderedTransport: SerialTransport, DrainableTransport, @unchecked Sendable {
        var isOpen = true
        var onReceive: (@Sendable (Data) -> Void)?
        let order: Order
        var timeouts: [TimeInterval] = []
        init(order: Order) { self.order = order }
        func open(baudRate: Int) throws {}
        func close() { order.add("close") }
        func write(_ data: Data) {}
        func set(line: SerialLine, active: Bool) {}
        func drain(timeout: TimeInterval) -> Bool {
            timeouts.append(timeout)
            order.add("drain")
            return true
        }
    }

    private func connectedOverTheNetwork(order: Order) -> (RadioController, OrderedTransport) {
        let settings = makeSettings()
        settings.radioID = "tci"
        settings.tcpHost = "localhost"
        let transport = OrderedTransport(order: order)
        let radio = RadioController()
        radio.makeDriver = { _ in OrderedProgramDriver(order: order) }
        radio.makeNetworkTransport = { _, _ in transport }
        radio.makeVoicePlayer = { RadioControllerRecordingTests.FakePlayer() }
        radio.resolveOutputDevice = { _ in nil }
        radio.connect(settings: settings)
        XCTAssertTrue(radio.isConnected)
        return (radio, transport)
    }

    /// Disconnecting with the key held — which is what app quit does: the
    /// unkey, the driver's stop, then a bounded wait for the transport to
    /// hand them over, and only then the close.
    func testDisconnectingWhileKeyedWaitsForTheUnkeyBeforeClosingANetworkTransport() {
        let order = Order()
        let (radio, transport) = connectedOverTheNetwork(order: order)
        radio.setRelayedTransmit(true, label: "WSJT-X")
        radio.disconnect()
        XCTAssertEqual(order.events, ["key true", "key false", "stop", "drain", "close"])
        XCTAssertEqual(transport.timeouts, [RadioController.unkeyDrainTimeout])
    }

    /// With nothing held there is no last word to wait for.
    func testDisconnectingUnkeyedDoesNotWait() {
        let order = Order()
        let (radio, _) = connectedOverTheNetwork(order: order)
        radio.disconnect()
        XCTAssertEqual(order.events, ["stop", "close"])
    }

    /// With nothing in flight there is nothing to wait for. (No socket: the
    /// transport is never opened.)
    func testATransportWithNothingWrittenDrainsAtOnce() {
        let transport = TCPTransport(host: "localhost", port: 1)
        let started = Date()
        XCTAssertTrue(transport.drain(timeout: 5))
        XCTAssertLessThan(Date().timeIntervalSince(started), 1)
    }

    // MARK: Where the radio is

    func testReckonedFrequencyPrefersAFreshCommand() {
        let driver = KeyableDriver()
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        radio.driverDidReportState(RadioState(frequencyHz: 14_074_000, rawMode: "USB", isTransmitting: false))
        let issued = Date()
        radio.setFrequency(kHz: 14074.055)
        XCTAssertEqual(driver.frequencies, [14_074_055])
        XCTAssertEqual(radio.reckonedFrequencyHz(now: issued), 14_074_055)
        XCTAssertEqual(radio.reckonedFrequencyHz(now: issued.addingTimeInterval(RadioController.nudgeWindow + 1)),
                       14_074_000)
    }

    func testReckonedFrequencyIsNilWithNoRadio() {
        let driver = KeyableDriver()
        let radio = connected(to: driver)
        radio.driverDidReportState(RadioState(frequencyHz: 14_074_000, rawMode: "USB", isTransmitting: false))
        radio.setFrequency(kHz: 14074.055)
        radio.disconnect()
        XCTAssertNil(radio.reckonedFrequencyHz(now: Date()), "the link does not invent a frequency")
    }
}
