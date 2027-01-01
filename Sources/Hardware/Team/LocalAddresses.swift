import Foundation

/// This Mac's own IPv4 addresses, for the other stations to reach it at.
///
/// A Tailscale that runs without a network interface of its own (`tailscaled
/// --tun=userspace-networking`) has an address nothing here can see.
enum LocalAddresses {
    /// A VPN's first: it is the one that works from anywhere on the VPN.
    static func current() -> [String] {
        let (vpn, local) = all()
        return vpn + local
    }

    /// Where a station that no VPN reaches finds this Mac: N1MM's.
    static func onLocalNetwork() -> String? { all().local.first }

    private static func all() -> (vpn: [String], local: [String]) {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return ([], []) }
        defer { freeifaddrs(list) }
        var vpn: [String] = [], local: [String] = []
        for entry in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let interface = entry?.pointee, let address = interface.ifa_addr,
                  address.pointee.sa_family == sa_family_t(AF_INET) else { continue }
            let flags = Int32(bitPattern: interface.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_RUNNING != 0, flags & IFF_LOOPBACK == 0 else { continue }
            var host = [CChar](repeating: 0, count: Int(NI_MAXHOST))
            guard getnameinfo(address, socklen_t(address.pointee.sa_len), &host, socklen_t(host.count),
                              nil, 0, NI_NUMERICHOST) == 0 else { continue }
            let text = String(decoding: host.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
            // Self-assigned: nobody gave this interface an address.
            guard !text.hasPrefix("169.254.") else { continue }
            if flags & IFF_POINTOPOINT != 0 { vpn.append(text) } else { local.append(text) }
        }
        return (vpn, local)
    }
}
