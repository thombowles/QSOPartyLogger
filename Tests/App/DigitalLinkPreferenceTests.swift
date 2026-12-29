import XCTest
@testable import QSOPartyLogger

/// The three preferences behind the link's setup — WSJT-X's default UDP port,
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
