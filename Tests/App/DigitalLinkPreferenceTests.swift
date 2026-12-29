import XCTest
@testable import QSOPartyLogger

/// The preferences behind the link's setup — WSJT-X's default UDP port,
/// the radio-link port, no configuration switch — each under its own key, a
/// bad port healed.
final class DigitalLinkPreferenceTests: XCTestCase {

    /// A fixed suite name — `removePersistentDomain` leaves the plist behind,
    /// so a per-run UUID would litter Preferences (see PreferenceIsolationTests).
    private func scratchStore(seeding seed: [String: Any] = [:]) throws -> UserDefaults {
        let suiteName = "org.b5n.QSOPartyLogger.tests.digitallink"
        UserDefaults().removePersistentDomain(forName: suiteName)
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suiteName) }
        let scratch = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        for (key, value) in seed { scratch.set(value, forKey: key) }
        return scratch
    }

    @MainActor
    func testAnEmptyStoreHasTheDefaults() throws {
        let settings = AppSettings(defaults: try scratchStore())
        XCTAssertEqual(settings.digitalLinkUDPPort, 2237)
        XCTAssertEqual(settings.digitalLinkRadioPort, 52002)
        XCTAssertEqual(settings.digitalLinkConfiguration, "")
        XCTAssertEqual(settings.digitalLink, DigitalLink.Config(udpPort: 2237, radioPort: 52002, configuration: ""))
        XCTAssertEqual(settings.digitalLinkSlices, 1)
        XCTAssertEqual(settings.digitalLinkCATPorts, [4532, 4533, 4534, 4535, 4536, 4537, 4538, 4539])
    }

    @MainActor
    func testTheSlicesPersistAndABadValueIsHealed() throws {
        let scratch = try scratchStore()
        let settings = AppSettings(defaults: scratch)
        settings.digitalLinkSlices = 2
        settings.digitalLinkCATPorts[1] = 5002
        let again = AppSettings(defaults: scratch)
        XCTAssertEqual(again.digitalLink.slices, 2)
        XCTAssertEqual(again.digitalLinkCATPorts.prefix(3), [4532, 5002, 4534])

        let bad = AppSettings(defaults: try scratchStore(seeding: ["digitalLinkSlices": 0,
                                                                    "digitalLinkCATPorts": [70000, 4600]]))
        XCTAssertEqual(bad.digitalLinkSlices, 1)
        XCTAssertEqual(bad.digitalLinkCATPorts.prefix(3), [4532, 4600, 4534])
        XCTAssertEqual(bad.digitalLinkCATPorts.count, DigitalLink.instanceLimit)
        XCTAssertEqual(AppSettings(defaults: try scratchStore(seeding: ["digitalLinkSlices": 99])).digitalLinkSlices,
                       DigitalLink.instanceLimit)
    }

    @MainActor
    func testTheAlertSoundIsOnUntilTurnedOff() throws {
        let scratch = try scratchStore()
        let settings = AppSettings(defaults: scratch)
        XCTAssertTrue(settings.digitalLinkAlertSound)
        settings.digitalLinkAlertSound = false
        XCTAssertFalse(AppSettings(defaults: scratch).digitalLinkAlertSound)
    }

    @MainActor
    func testAStoredPortOutsideTheRangeFallsBack() throws {
        let low = AppSettings(defaults: try scratchStore(seeding: ["digitalLinkUDPPort": 0,
                                                                    "digitalLinkRadioPort": -1]))
        XCTAssertEqual(low.digitalLinkUDPPort, 2237)
        XCTAssertEqual(low.digitalLinkRadioPort, 52002)
        let high = AppSettings(defaults: try scratchStore(seeding: ["digitalLinkUDPPort": 70000,
                                                                     "digitalLinkRadioPort": 65536]))
        XCTAssertEqual(high.digitalLinkUDPPort, 2237)
        XCTAssertEqual(high.digitalLinkRadioPort, 52002)
    }

    @MainActor
    func testTheValuesPersistUnderTheirOwnKeys() throws {
        let scratch = try scratchStore()
        let settings = AppSettings(defaults: scratch)
        settings.digitalLinkUDPPort = 2238
        settings.digitalLinkRadioPort = 52003
        settings.digitalLinkConfiguration = "QSOPartyLogger"
        XCTAssertEqual(scratch.object(forKey: "digitalLinkUDPPort") as? Int, 2238)
        XCTAssertEqual(scratch.object(forKey: "digitalLinkRadioPort") as? Int, 52003)
        XCTAssertEqual(scratch.string(forKey: "digitalLinkConfiguration"), "QSOPartyLogger")
        XCTAssertEqual(AppSettings(defaults: scratch).digitalLink,
                       DigitalLink.Config(udpPort: 2238, radioPort: 52003, configuration: "QSOPartyLogger"))
    }
}
