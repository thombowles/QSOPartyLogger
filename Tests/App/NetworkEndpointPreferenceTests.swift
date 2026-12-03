import XCTest
@testable import QSOPartyLogger

/// Each network radio keeps its own host and port. Before this, one pair was
/// shared by every network radio, so switching between two of them — the same
/// transceiver reached directly at home and through a control program when
/// remote — meant retyping both fields every time.
///
/// Radio ids come from the registry, never typed: this file sits under
/// `Tests/App` and tests the app layer, which knows no radio by name.
final class NetworkEndpointPreferenceTests: XCTestCase {

    private func scratchStore(seeding seed: [String: Any] = [:]) throws -> UserDefaults {
        let suiteName = "org.b5n.QSOPartyLogger.tests.networkendpoints"
        UserDefaults().removePersistentDomain(forName: suiteName)
        addTeardownBlock { UserDefaults().removePersistentDomain(forName: suiteName) }
        let scratch = try XCTUnwrap(UserDefaults(suiteName: suiteName))
        for (key, value) in seed { scratch.set(value, forKey: key) }
        return scratch
    }

    private var networkRadios: [RadioDescriptor] {
        RadioRegistry.all.filter { $0.defaultNetworkPort != nil }
    }

    private func firstNetworkRadio() throws -> RadioDescriptor {
        try XCTUnwrap(networkRadios.first, "no network radio in the catalog")
    }

    private func aSerialRadio() throws -> RadioDescriptor {
        try XCTUnwrap(RadioRegistry.all.first { $0.defaultNetworkPort == nil })
    }

    private func savedPair(_ store: UserDefaults, _ radioID: String) -> (host: String?, port: Int?) {
        let entry = store.dictionary(forKey: "networkEndpoints")?[radioID] as? [String: Any]
        return (entry?["host"] as? String, entry?["port"] as? Int)
    }

    // MARK: Migration of the one shared pair

    func testLegacyPairMigratesToTheSelectedNetworkRadio() throws {
        let radio = try firstNetworkRadio()
        let store = try scratchStore(seeding: ["radioID": radio.id, "tcpHost": "10.0.0.9", "tcpPort": 4000])
        let settings = AppSettings(defaults: store)

        XCTAssertEqual(settings.tcpHost, "10.0.0.9")
        XCTAssertEqual(settings.tcpPort, 4000)
        XCTAssertEqual(savedPair(store, radio.id).host, "10.0.0.9")
        XCTAssertEqual(savedPair(store, radio.id).port, 4000)
    }

    /// A serial radio is selected, but an address was typed once: it belonged
    /// to a network radio, and the first one in the catalog is the only one
    /// there was.
    func testLegacyPairMigratesToTheFirstNetworkRadioWhenASerialRadioIsSelected() throws {
        let network = try firstNetworkRadio()
        let serial = try aSerialRadio()
        let store = try scratchStore(seeding: ["radioID": serial.id, "tcpHost": "10.0.0.9", "tcpPort": 4000])
        let settings = AppSettings(defaults: store)

        XCTAssertEqual(savedPair(store, network.id).host, "10.0.0.9")
        settings.radioID = network.id
        XCTAssertEqual(settings.tcpHost, "10.0.0.9")
        XCTAssertEqual(settings.tcpPort, 4000)
    }

    func testMigrationRunsOnce() throws {
        let radio = try firstNetworkRadio()
        let store = try scratchStore(seeding: ["radioID": radio.id, "tcpHost": "10.0.0.9", "tcpPort": 4000])
        AppSettings(defaults: store).tcpHost = "10.0.0.77"
        // The legacy key now says .77 too; a second launch must not re-seed
        // from anything stale.
        store.set("stale.example", forKey: "tcpHost")
        XCTAssertEqual(AppSettings(defaults: store).tcpHost, "10.0.0.77")
    }

    // MARK: Per-radio memory

    func testEditingHostAndPortSavesUnderTheSelectedRadio() throws {
        let radio = try firstNetworkRadio()
        let store = try scratchStore(seeding: ["radioID": radio.id])
        let settings = AppSettings(defaults: store)

        settings.tcpHost = "flex.local"
        settings.tcpPort = 5000
        XCTAssertEqual(savedPair(store, radio.id).host, "flex.local")
        XCTAssertEqual(savedPair(store, radio.id).port, 5000)
    }

    func testPairSurvivesANewSettingsInstanceOnTheSameStore() throws {
        let radio = try firstNetworkRadio()
        let store = try scratchStore(seeding: ["radioID": radio.id])
        let first = AppSettings(defaults: store)
        first.tcpHost = "flex.local"
        first.tcpPort = 5000

        let second = AppSettings(defaults: store)
        XCTAssertEqual(second.tcpHost, "flex.local")
        XCTAssertEqual(second.tcpPort, 5000)
    }

    func testARadioNeverConnectedStartsOnItsDescriptorDefaults() throws {
        let radio = try firstNetworkRadio()
        let serial = try aSerialRadio()
        let settings = AppSettings(defaults: try scratchStore(seeding: ["radioID": serial.id]))

        settings.radioID = radio.id
        XCTAssertEqual(settings.tcpHost, radio.defaultHost ?? "")
        XCTAssertEqual(settings.tcpPort, Int(try XCTUnwrap(radio.defaultNetworkPort)))
    }

    /// Away to a serial radio and back: the network radio's pair is still
    /// its own, and nothing typed in between was filed under it.
    func testComingBackToARadioRestoresItsOwnPair() throws {
        let network = try firstNetworkRadio()
        let serial = try aSerialRadio()
        let store = try scratchStore(seeding: ["radioID": network.id])
        let settings = AppSettings(defaults: store)
        settings.tcpHost = "flex.local"
        settings.tcpPort = 5000

        settings.radioID = serial.id
        settings.tcpHost = "typed.while.serial"
        XCTAssertEqual(savedPair(store, network.id).host, "flex.local", "a serial radio owns no address")
        XCTAssertNil(savedPair(store, serial.id).host)

        settings.radioID = network.id
        XCTAssertEqual(settings.tcpHost, "flex.local")
        XCTAssertEqual(settings.tcpPort, 5000)
    }

    func testPickingASerialRadioLeavesTheFieldsAlone() throws {
        let network = try firstNetworkRadio()
        let serial = try aSerialRadio()
        let settings = AppSettings(defaults: try scratchStore(seeding: ["radioID": network.id]))
        settings.tcpHost = "flex.local"
        settings.tcpPort = 5000

        settings.radioID = serial.id
        XCTAssertEqual(settings.tcpHost, "flex.local")
        XCTAssertEqual(settings.tcpPort, 5000)
    }

    /// The case the feature exists for: two network radios, one pick apart.
    func testTwoNetworkRadiosKeepSeparatePairs() throws {
        try XCTSkipIf(networkRadios.count < 2, "needs two network radios in the catalog")
        let (a, b) = (networkRadios[0], networkRadios[1])
        let settings = AppSettings(defaults: try scratchStore(seeding: ["radioID": a.id]))
        settings.tcpHost = "192.168.20.40"
        settings.tcpPort = 4992

        settings.radioID = b.id
        XCTAssertEqual(settings.tcpHost, b.defaultHost ?? "")
        XCTAssertEqual(settings.tcpPort, Int(try XCTUnwrap(b.defaultNetworkPort)))
        settings.tcpHost = "shack-mac.local"
        settings.tcpPort = 50123

        settings.radioID = a.id
        XCTAssertEqual(settings.tcpHost, "192.168.20.40")
        XCTAssertEqual(settings.tcpPort, 4992)

        settings.radioID = b.id
        XCTAssertEqual(settings.tcpHost, "shack-mac.local")
        XCTAssertEqual(settings.tcpPort, 50123)
    }
}
