import XCTest
@testable import QSOPartyLogger

/// Article 10 keeps model names, radio ids, driver types and model-specific
/// constants out of `Sources/App` and `Sources/UI`, so the app layer's radio
/// defaults come from the registry instead. These are the half of that article
/// its `grep` cannot enforce: the check matches *names*, so a bare `4992` or
/// `38400` in the UI layer never appears in its output.
final class RadioRegistryTests: XCTestCase {

    // MARK: The defaults the app layer asks for

    /// `AppSettings.init` uses this instead of naming a model. A typo here
    /// leaves a fresh install pointed at a radio that does not exist, and
    /// `RadioController.connect` refuses it with "Unknown radio".
    func testDefaultRadioIDResolvesToADescriptor() {
        XCTAssertNotNil(
            RadioRegistry.descriptor(id: RadioRegistry.defaultRadioID),
            "defaultRadioID '\(RadioRegistry.defaultRadioID)' is not in the catalog"
        )
    }

    /// Starting value for the shared `tcpPort` preference, and the number the
    /// port field's help text quotes.
    func testDefaultNetworkPortComesFromTheFirstNetworkRadio() {
        XCTAssertEqual(
            RadioRegistry.defaultNetworkPort,
            RadioRegistry.all.compactMap(\.defaultNetworkPort).first
        )
        XCTAssertNotNil(
            RadioRegistry.defaultNetworkPort,
            "no network radio in the catalog — the port field would start at 0"
        )
    }

    /// Starting value for the shared `baudRate` preference. `connect` opens
    /// the serial port at exactly this rate, so it must be a rate the default
    /// radio actually accepts — there is no range check downstream.
    func testDefaultBaudIsARateTheDefaultRadioAccepts() {
        let defaultRadio = RadioRegistry.descriptor(id: RadioRegistry.defaultRadioID)
        XCTAssertEqual(RadioRegistry.defaultBaud, defaultRadio?.defaultBaud)
        XCTAssertTrue(
            defaultRadio?.baudRates.contains(RadioRegistry.defaultBaud) ?? false,
            "defaultBaud \(RadioRegistry.defaultBaud) is not offered by \(RadioRegistry.defaultRadioID)"
        )
    }

    /// A radio reached through a program on this Mac joins the catalog after
    /// the one reached directly, so the port a fresh install's field starts
    /// on — the first network radio's — does not change under anyone.
    func testTheTCIRadioIsNotTheFirstNetworkRadio() {
        XCTAssertNotNil(RadioRegistry.descriptor(id: "tci"))
        XCTAssertNotEqual(RadioRegistry.all.first { $0.defaultNetworkPort != nil }?.id, "tci")
    }

    // MARK: Descriptor contract

    /// A default host only means something where there is a host field.
    func testOnlyNetworkRadiosOfferADefaultHost() {
        for descriptor in RadioRegistry.all where descriptor.defaultHost != nil {
            XCTAssertNotNil(descriptor.defaultNetworkPort, "\(descriptor.id) is serial but offers a host")
        }
    }

    /// `defaultNetworkPort` is the descriptor's answer to "which port?", so it
    /// exists exactly when the radio is reached over the network.
    func testDefaultNetworkPortIsPresentExactlyForNetworkRadios() {
        for descriptor in RadioRegistry.all {
            switch descriptor.connection {
            case .network(let port):
                XCTAssertEqual(descriptor.defaultNetworkPort, port, "\(descriptor.id)")
            case .serial:
                XCTAssertNil(descriptor.defaultNetworkPort, "\(descriptor.id) is serial but offers a port")
            }
        }
    }

    /// The baud picker takes its options from here rather than hardcoding one
    /// model's rates, so a serial radio that ships none leaves an empty picker.
    func testSerialRadiosSupplyTheirOwnBaudRates() {
        for descriptor in RadioRegistry.all where descriptor.connection == .serial {
            XCTAssertFalse(descriptor.baudRates.isEmpty, "\(descriptor.id) ships no baudRates")
            XCTAssertTrue(
                descriptor.baudRates.contains(descriptor.defaultBaud),
                "\(descriptor.id) defaultBaud \(descriptor.defaultBaud) is not among its baudRates"
            )
        }
    }

    /// Article 11's structural invariant: **every radio has exactly one way to
    /// send CW.** A radio with key lines is keyed directly and only directly;
    /// one without them keys through its own keyer and must say so by
    /// conforming to `InternalKeyerDriver`.
    ///
    /// Both failure modes are real and neither is loud on its own. A driver
    /// that offers both paths reintroduces the keyer preference this article
    /// withdrew; one that offers neither builds no sender at all, and the
    /// symptom is a radio that connects, polls, displays its frequency, and
    /// silently transmits nothing when you press F1.
    func testEveryRadioHasExactlyOneWayToSendCW() {
        for descriptor in RadioRegistry.all {
            let keysItself = descriptor.makeDriver() is any InternalKeyerDriver
            XCTAssertNotEqual(
                descriptor.supportsDirectKeying, keysItself,
                descriptor.supportsDirectKeying
                    ? "\(descriptor.id) is keyed directly, so its driver must not also be an "
                        + "InternalKeyerDriver"
                    : "\(descriptor.id) has no key lines, so its driver must be an "
                        + "InternalKeyerDriver or the radio cannot send at all"
            )
        }
    }

    /// A program linked to the app — WSJT-X — talks to the app, and the app
    /// turns what it asks into the connected radio's own commands. The app
    /// holds the radio's connection, which for a serial radio is the only one
    /// it has, so a radio the app cannot key is one the linked program cannot
    /// transmit on. Every radio must therefore be keyable for it: over CAT
    /// (`TransmitControlCapable`) or by its driver's own key for a program
    /// (`ProgramTransmitCapable`).
    func testEveryRadioCanBeKeyedForALinkedProgram() {
        for descriptor in RadioRegistry.all {
            let driver = descriptor.makeDriver()
            XCTAssertTrue(
                driver is any TransmitControlCapable || driver is any ProgramTransmitCapable,
                "\(descriptor.id) cannot be keyed for a linked program"
            )
        }
    }

    /// A capability is claimed by a driver, never assumed. Two radios hand the
    /// app their receive audio — the Flex, over its own `dax_rx` stream, and a
    /// radio behind a TCI server, over TCI's audio stream. Those two state
    /// their RTTY tones and dial relation, and so do two heard through a sound
    /// card: the K3 and the KX3 / KX2 in AFSK A, and the QMX in Digi mode. The
    /// task that gives another radio either changes this expectation for
    /// that radio alone.
    func testWhichRadiosReceiveAudioAndWhichStateRTTYTones() {
        let receiving = RadioRegistry.all.filter { $0.makeDriver() is any ReceiveAudioCapable }.map(\.id)
        XCTAssertEqual(receiving, ["flex-6000", "tci"])
        let stating = RadioRegistry.all.filter { $0.makeDriver() is any RTTYTonesCapable }.map(\.id)
        XCTAssertEqual(stating, ["elecraft-k3", "elecraft-kx", "qrplabs-qmx", "flex-6000", "tci"])
    }

    /// A radio's own modem — text over CAT, sent and read by the radio — is
    /// claimed by its driver, never assumed (Article 11, "RTTY"). The KX3 /
    /// KX2 claims it (its modem over CAT), and the K3 / K3S beside the app's
    /// tones; the task that gives another radio its modem changes this
    /// expectation for that radio alone.
    func testTheRadiosWithATextModem() {
        let modems = RadioRegistry.all.filter { $0.makeDriver() is any TextModemCapable }.map(\.id)
        XCTAssertEqual(Set(modems), ["elecraft-k3", "elecraft-kx"])
        XCTAssertEqual(modems.count, 2)
    }

    /// `descriptor(id:)` is a lookup by id; two radios sharing one would make
    /// it silently return whichever was listed first.
    func testRadioIDsAreUnique() {
        let ids = RadioRegistry.all.map(\.id)
        XCTAssertEqual(Set(ids).count, ids.count, "duplicate radio id in RadioRegistry.all: \(ids)")
    }
}
