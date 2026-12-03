import Foundation

/// Radio support catalog. Adding a radio = write a `RadioDriver` and append a
/// descriptor here.
struct RadioDescriptor: Identifiable, Sendable {
    /// How the app reaches the radio's CAT interface.
    enum Connection: Equatable, Sendable {
        case serial
        case network(defaultPort: UInt16)
    }

    let id: String
    let displayName: String
    let connection: Connection
    let defaultBaud: Int
    let baudRates: [Int]
    /// DTR/RTS line keying is possible (serial radios only) — and where it is,
    /// it is the *only* CW path (Article 11). A descriptor with this false
    /// must make a driver conforming to `InternalKeyerDriver`, or the radio
    /// has no way to send at all; `RadioRegistryTests` checks both halves.
    let supportsDirectKeying: Bool
    /// The address the host field starts on for this radio, where one is
    /// knowable in advance — a radio reached through a program on this Mac.
    /// `nil` leaves the field empty for the operator to fill. Network radios
    /// only; `RadioRegistryTests` checks.
    var defaultHost: String? = nil
    /// What a connected-but-silent link usually means for *this* radio, in
    /// the operator's terms. The controller appends it to its own "not
    /// answering" message, so the advice can name what to check without the
    /// app layer naming the radio (Article 10, Article 14).
    var notAnsweringHint: String? = nil
    let makeDriver: @Sendable () -> any RadioDriver
}

extension RadioDescriptor {
    /// The port this radio's CAT interface listens on, or `nil` when it is
    /// reached over a serial port. The UI asks the descriptor for the number
    /// rather than printing a model's port itself (Article 10).
    var defaultNetworkPort: UInt16? {
        if case .network(let port) = connection { port } else { nil }
    }
}

enum RadioRegistry {
    static let all: [RadioDescriptor] = [
        RadioDescriptor(
            id: "elecraft-k3",
            displayName: "Elecraft K3 / K3S",
            connection: .serial,
            defaultBaud: 38400,
            baudRates: ElecraftK3Driver.baudRates,
            supportsDirectKeying: true,
            makeDriver: { ElecraftK3Driver() }
        ),
        // Same protocol, same jacks but one: the portables' CAT jack carries no
        // key line, so they are keyed through their own keyer and this
        // descriptor says so with `supportsDirectKeying: false` (Article 11).
        // A separate entry rather than a branch inside one driver, because the
        // keying path is a *type* property — `InternalKeyerDriver` conformance
        // — and one class cannot be both.
        RadioDescriptor(
            id: "elecraft-kx",
            displayName: "Elecraft KX3 / KX2",
            connection: .serial,
            defaultBaud: 38400,
            baudRates: ElecraftKXDriver.baudRates,
            supportsDirectKeying: false,
            makeDriver: { ElecraftKXDriver() }
        ),
        RadioDescriptor(
            id: "qrplabs-qmx",
            displayName: "QRP Labs QMX+ / QMX",
            connection: .serial,
            defaultBaud: 9600,
            baudRates: QRPLabsQMXDriver.baudRates,
            supportsDirectKeying: true,
            makeDriver: { QRPLabsQMXDriver() }
        ),
        RadioDescriptor(
            id: "flex-6000",
            displayName: "FlexRadio 6000/8000 (TCP)",
            connection: .network(defaultPort: FlexRadioDriver.defaultPort),
            defaultBaud: 0,
            baudRates: [],
            supportsDirectKeying: false,
            makeDriver: { FlexRadioDriver() }
        ),
        // Not a radio but a way to one: the SDR program that holds the radio
        // offers it to other programs on a TCI port. Listed after the radio
        // reached directly, so `defaultNetworkPort` — the first network
        // radio's — stays what it was; `RadioRegistryTests` holds the order.
        RadioDescriptor(
            id: "tci",
            displayName: "TCI (AetherSDR, ExpertSDR3)",
            connection: .network(defaultPort: TCIRadioDriver.defaultPort),
            defaultBaud: 0,
            baudRates: [],
            supportsDirectKeying: false,
            defaultHost: TCIRadioDriver.defaultHost,
            notAnsweringHint: TCIRadioDriver.notAnsweringHint,
            makeDriver: { TCIRadioDriver() }
        ),
    ]

    /// The radio a fresh install starts on. It lives here rather than in
    /// `AppSettings` so that no radio `id` appears in the app layer
    /// (Article 10); `RadioRegistryTests` checks it still resolves.
    static let defaultRadioID = "elecraft-k3"

    /// Starting value for the shared serial baud preference — the default
    /// radio's own default rate. Non-optional, unlike the TCP port: `connect`
    /// opens the port at exactly this rate with no range check, so there is no
    /// later opportunity to substitute the radio's own.
    static var defaultBaud: Int {
        descriptor(id: defaultRadioID)?.defaultBaud ?? 9600
    }

    /// Starting value for the shared network-CAT port preference, and the
    /// number the port field's help text quotes — the first network radio's
    /// own port. `nil` in a serial-only catalog, which costs nothing:
    /// `RadioController.connect` substitutes the connected radio's port
    /// whenever the stored value is out of range, so no caller needs a
    /// model-specific fallback of its own.
    static var defaultNetworkPort: UInt16? {
        all.compactMap(\.defaultNetworkPort).first
    }

    static func descriptor(id: String) -> RadioDescriptor? {
        all.first { $0.id == id }
    }
}
