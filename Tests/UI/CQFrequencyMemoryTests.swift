import XCTest
@testable import QSOPartyLogger

/// The CQ frequency is a place the radio was tuned to, kept as its dial
/// (ruling R17): the RTTY pane coming or going changes what the shown number
/// means, never where the CQ frequency is, which zone the knob is in, or
/// where ⌘J lands.
@MainActor
final class CQFrequencyMemoryTests: XCTestCase {

    typealias Driver = RadioControllerRTTYTests.RTTYDriver

    static let lower = RTTYDialRelation.markBelowDial(hz: 2125)
    static let dial = 14_087_125
    static let mark = 14_085_000
    static let tolerance = 50
    static let leave = 500

    private func connected(to driver: Driver, dialHz: Int = dial) -> RadioController {
        let settings = AppSettings(defaults: Preferences.store)
        settings.radioID = "elecraft-k3"
        settings.portPath = "/dev/null"
        let radio = RadioController()
        radio.makeDriver = { _ in driver }
        radio.connect(settings: settings)
        XCTAssertTrue(radio.isConnected)
        report(dialHz, to: radio)
        return radio
    }

    private func report(_ dialHz: Int, to radio: RadioController) {
        radio.driverDidReportState(RadioState(frequencyHz: dialHz, rawMode: "RTTY",
                                              isTransmitting: false, dataSideband: .lower))
    }

    /// What MainView's knob-follower does on every report: the zone, and the
    /// mode it would switch to from `previous` while Running.
    private func follow(_ memory: CQFrequencyMemory, on radio: RadioController,
                        from previous: TuningPolicy.Zone?) -> (TuningPolicy.Zone?, OperatingMode?) {
        let zone = memory.zone(on: radio, toleranceHz: Self.tolerance, leaveHz: Self.leave)
        let change = zone.flatMap {
            TuningPolicy.modeChange(from: previous, to: $0, mode: .run, leaveEnabled: true, returnEnabled: true)
        }
        return (zone, change)
    }

    // MARK: A change of meaning is no QSY

    /// Running on a CQ frequency taken in RTTY: the link starting and
    /// stopping, the mode changing away and back, and the radio's relation
    /// going and coming leave Run as Run and the CQ marker on the signal the
    /// VFO is on.
    func testRunStaysRunAndTheMarkerStaysOnTheSignalAcrossEveryFlip() {
        let driver = Driver()
        driver.rttyDialRelation = Self.lower
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        XCTAssertTrue(radio.rttyPaneShows)
        var memory = CQFrequencyMemory()
        XCTAssertTrue(memory.capture(from: radio))
        XCTAssertEqual(memory.shownHz(on: radio), Self.mark)

        let flips: [(String, () -> Void)] = [
            ("link up", { radio.digitalLinkIsUp = true }),
            ("link down", { radio.digitalLinkIsUp = false }),
            ("mode FT8", { radio.digitalRawMode = "FT8" }),
            ("mode RTTY", { radio.digitalRawMode = "RTTY" }),
            ("relation gone", { driver.rttyDialRelation = nil; self.report(Self.dial, to: radio) }),
            ("relation back", { driver.rttyDialRelation = Self.lower; self.report(Self.dial, to: radio) }),
        ]
        var zone: TuningPolicy.Zone? = .onFrequency
        for (name, flip) in flips {
            flip()
            let (now, change) = follow(memory, on: radio, from: zone)
            XCTAssertEqual(now, .onFrequency, name)
            XCTAssertNil(change, "\(name): Run left for \(String(describing: change))")
            XCTAssertEqual(memory.shownHz(on: radio), radio.radioState?.frequencyHz,
                           "\(name): the marker is where the VFO is shown")
            zone = now
        }
    }

    // MARK: ⌘J lands where the radio was

    func testCapturedInRTTYRecalledAfterLeavingItSendsTheSameDial() {
        let driver = Driver()
        driver.rttyDialRelation = Self.lower
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        var memory = CQFrequencyMemory()
        memory.capture(from: radio)
        radio.digitalRawMode = "FT8"
        report(Self.dial + 3_000, to: radio)
        radio.setFrequency(kHz: memory.recallKHz(on: radio)!)
        XCTAssertEqual(driver.frequencies.last, Self.dial)
    }

    func testCapturedOutsideRTTYRecalledInsideItSendsTheSameDial() {
        let driver = Driver()
        driver.rttyDialRelation = Self.lower
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        radio.digitalLinkIsUp = true
        XCTAssertFalse(radio.rttyPaneShows)
        var memory = CQFrequencyMemory()
        memory.capture(from: radio)
        radio.digitalLinkIsUp = false
        XCTAssertTrue(radio.rttyPaneShows)
        report(Self.dial + 3_000, to: radio)
        radio.setFrequency(kHz: memory.recallKHz(on: radio)!)
        XCTAssertEqual(driver.frequencies.last, Self.dial)
    }

    // MARK: Outside RTTY, as before

    /// No relation: the CQ frequency is the frequency shown, recall sends it,
    /// and the zone is the plain distance — what the shown-space code did.
    func testOutsideRTTYCaptureRecallAndFollowAreAsBefore() {
        let driver = Driver()
        let radio = connected(to: driver)
        defer { radio.disconnect() }
        XCTAssertFalse(radio.rttyPaneShows)
        var memory = CQFrequencyMemory()
        XCTAssertNil(memory.zone(on: radio, toleranceHz: Self.tolerance, leaveHz: Self.leave))
        memory.capture(from: radio)
        XCTAssertEqual(memory.shownHz(on: radio), radio.radioState?.frequencyHz)
        for move in [0, 40, 300, 2_000] {
            report(Self.dial + move, to: radio)
            XCTAssertEqual(memory.zone(on: radio, toleranceHz: Self.tolerance, leaveHz: Self.leave),
                           TuningPolicy.zone(vfoHz: radio.radioState!.frequencyHz, cqHz: Self.dial,
                                             toleranceHz: Self.tolerance, leaveHz: Self.leave), "move \(move)")
        }
        let (_, change) = follow(memory, on: radio, from: .onFrequency)
        XCTAssertEqual(change, .searchPounce, "a real QSY still leaves Run")
        radio.setFrequency(kHz: memory.recallKHz(on: radio)!)
        XCTAssertEqual(driver.frequencies.last, Self.dial)
    }

    func testNothingReportedCapturesNothing() {
        var memory = CQFrequencyMemory()
        XCTAssertFalse(memory.capture(from: RadioController()))
        XCTAssertNil(memory.dialHz)
        XCTAssertNil(memory.recallKHz(on: RadioController()))
    }
}
