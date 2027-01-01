import Foundation

/// Where a station can be reached when it cannot be discovered. Bonjour finds
/// only what is on the same local network: Tailscale and other VPNs do not
/// carry its multicast, and some guest Wi-Fi keeps devices apart. One address
/// is enough — the station there says where the others are (`TeamStatus.known`).
struct TeamAddress: Equatable, Sendable {
    /// Where a station listens, so that an address alone is enough to type.
    static let defaultPort: UInt16 = 52_770

    var host: String
    var port: UInt16

    init(host: String, port: UInt16 = TeamAddress.defaultPort) {
        self.host = host
        self.port = port
    }

    /// "100.101.102.103", "shack-mac:52771", or an IPv6 address; nil for
    /// what cannot be one.
    init?(_ text: String) {
        let text = text.trimmingCharacters(in: .whitespaces)
        guard !text.isEmpty else { return nil }
        // One colon is a port; more is an IPv6 address.
        let parts = text.split(separator: ":", omittingEmptySubsequences: false)
        guard parts.count == 2 else {
            self.init(host: text)
            return
        }
        guard let port = UInt16(parts[1]), port > 0, !parts[0].isEmpty else { return nil }
        self.init(host: String(parts[0]), port: port)
    }

    /// The port only when it is not the usual one.
    var text: String { port == Self.defaultPort ? host : "\(host):\(port)" }

    /// The addresses in a field, however they are separated.
    static func list(_ text: String) -> [String] {
        text.split(whereSeparator: { $0 == "," || $0 == ";" || $0.isWhitespace }).map(String.init)
    }

    /// The field after its entry `index` was retyped as `typed`: emptied takes
    /// it out, several put several in, and an index past the end adds. Each
    /// address is kept once.
    static func list(_ text: String, replacing index: Int, with typed: String) -> String {
        var all = list(text)
        let new = list(typed)
        if all.indices.contains(index) { all.replaceSubrange(index...index, with: new) } else { all += new }
        var seen = Set<String>()
        return all.filter { seen.insert($0.lowercased()).inserted }.joined(separator: " ")
    }
}
