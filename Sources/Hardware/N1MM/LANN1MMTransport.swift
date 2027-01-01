import Foundation
import Network
import os

/// The real `N1MMTransport`: UDP and TCP on N1MM's port 12070, which it has
/// fixed. Nothing on it is encrypted, because N1MM's network is not.
///
/// No unit test (Article 5): `FakeN1MMTransport` stands in for it.
final class LANN1MMTransport: N1MMTransport, @unchecked Sendable {
    private static let retryDelay: TimeInterval = 5
    /// Longer than the 20 seconds between an N1MM station's broadcasts.
    private static let unheardLimit: TimeInterval = 30
    private static let log = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "n1mm")

    /// Everything below is touched on this queue only.
    private let queue = DispatchQueue(label: "org.b5n.QSOPartyLogger.n1mm", qos: .userInitiated)
    private let handlerLock = NSLock()
    private var handler: (@Sendable (N1MMTransportEvent) -> Void)?

    /// Raised by every start and stop: work from an earlier run is stale.
    private var run = 0
    private var isRunning = false
    /// Something has reached this Mac since `start`, so its ports work.
    private var hasHeard = false
    private var broadcast: DispatchSourceRead?
    private var broadcastSocket: Int32 = -1
    private var listener: NWListener?
    private var inbound: [UUID: NWConnection] = [:]
    private var wanted: Set<String> = []
    private var outbound: [String: NWConnection] = [:]
    private var linked: Set<String> = []

    var onEvent: (@Sendable (N1MMTransportEvent) -> Void)? {
        get { handlerLock.withLock { handler } }
        set { handlerLock.withLock { handler = newValue } }
    }

    private func emit(_ event: N1MMTransportEvent) { onEvent?(event) }

    // MARK: Start and stop

    func start() {
        queue.async { [self] in
            tearDown()
            isRunning = true
            open()
            reopenUntilHeard()
        }
    }

    func stop() {
        queue.async { [self] in tearDown() }
    }

    private func tearDown() {
        run += 1
        isRunning = false
        hasHeard = false
        closePorts()
        // This Mac's own first, the order in which N1MM closes them.
        for connection in Array(outbound.values) + Array(inbound.values) { retire(connection) }
        inbound = [:]
        outbound = [:]
        wanted = []
        linked = []
    }

    private func closePorts() {
        broadcast?.cancel()
        broadcast = nil
        broadcastSocket = -1
        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil
    }

    /// A port opened while macOS was blocking the local network seems to stay
    /// deaf once it is allowed, and nothing says so (seen 2027-01-01, just
    /// after an update). Until something is heard, open both again.
    private func reopenUntilHeard() {
        let run = self.run
        queue.asyncAfter(deadline: .now() + Self.unheardLimit) { [weak self] in
            guard let self, self.run == run, self.isRunning, !self.hasHeard, self.inbound.isEmpty else { return }
            self.closePorts()
            // They close on this queue too, and not at once.
            self.queue.asyncAfter(deadline: .now() + 0.5) { [weak self] in
                guard let self, self.run == run, self.isRunning else { return }
                self.open()
                self.reopenUntilHeard()
            }
        }
    }

    /// Close our half first, so that what was already sent still arrives.
    private func retire(_ connection: NWConnection) {
        connection.stateUpdateHandler = nil
        connection.send(content: nil, contentContext: .finalMessage, isComplete: true,
                        completion: .contentProcessed { _ in connection.cancel() })
    }

    private func open() {
        let run = self.run
        if broadcast == nil { openBroadcast() }
        if listener == nil { openListener() }
        guard broadcast == nil || listener == nil else { return }
        queue.asyncAfter(deadline: .now() + Self.retryDelay) { [weak self] in
            guard let self, self.run == run, self.isRunning else { return }
            self.open()
        }
    }

    private static let portTaken = "Another program on this Mac is using N1MM's port, 12070. Quit it to reach N1MM stations."

    // MARK: Being found, and finding

    private func openBroadcast() {
        let fd = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard fd >= 0 else { return }
        var on: Int32 = 1
        setsockopt(fd, SOL_SOCKET, SO_BROADCAST, &on, socklen_t(MemoryLayout<Int32>.size))
        _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK)
        var address = Self.address(INADDR_ANY, port: N1MMBeacon.port)
        let bound = withUnsafePointer(to: &address) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else {
            let code = errno
            Darwin.close(fd)
            Self.log.error("UDP 12070: \(String(cString: strerror(code)), privacy: .public)")
            emit(.trouble(code == EADDRINUSE ? Self.portTaken : "N1MM stations cannot be heard: \(String(cString: strerror(code)))"))
            return
        }
        let source = DispatchSource.makeReadSource(fileDescriptor: fd, queue: queue)
        source.setEventHandler { [weak self] in self?.readBroadcast(fd) }
        source.setCancelHandler { Darwin.close(fd) }
        broadcastSocket = fd
        broadcast = source
        source.resume()
    }

    private func readBroadcast(_ fd: Int32) {
        // A Score message grows with the bands and modes worked.
        var buffer = [UInt8](repeating: 0, count: 65_535)
        while true {
            var from = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &from) {
                $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    recvfrom(fd, &buffer, buffer.count, 0, $0, &length)
                }
            }
            guard count > 0 else { return }
            hasHeard = true
            emit(.heard(Data(buffer[0..<count]), host: Self.text(from.sin_addr)))
        }
    }

    func announce(_ beacon: N1MMBeacon) {
        queue.async { [self] in
            guard broadcastSocket >= 0 else { return }
            for (own, everyone) in Self.networks() {
                var beacon = beacon
                beacon.address = Self.text(own)
                var to = Self.address(UInt32(bigEndian: everyone.s_addr), port: N1MMBeacon.port)
                let data = beacon.data
                _ = data.withUnsafeBytes { bytes in
                    withUnsafePointer(to: &to) {
                        $0.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                            sendto(broadcastSocket, bytes.baseAddress, bytes.count, 0, $0,
                                   socklen_t(MemoryLayout<sockaddr_in>.size))
                        }
                    }
                }
            }
        }
    }

    /// This Mac's address on each local network, and that network's broadcast.
    private static func networks() -> [(own: in_addr, everyone: in_addr)] {
        var list: UnsafeMutablePointer<ifaddrs>?
        guard getifaddrs(&list) == 0 else { return [] }
        defer { freeifaddrs(list) }
        var out: [(in_addr, in_addr)] = []
        for entry in sequence(first: list, next: { $0?.pointee.ifa_next }) {
            guard let interface = entry?.pointee, let own = interface.ifa_addr,
                  own.pointee.sa_family == sa_family_t(AF_INET), let everyone = interface.ifa_dstaddr else { continue }
            let flags = Int32(bitPattern: interface.ifa_flags)
            guard flags & IFF_UP != 0, flags & IFF_RUNNING != 0, flags & IFF_BROADCAST != 0 else { continue }
            func address(_ p: UnsafeMutablePointer<sockaddr>) -> in_addr {
                p.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee.sin_addr }
            }
            out.append((address(own), address(everyone)))
        }
        return out
    }

    // MARK: Connections stations make to this Mac

    private func openListener() {
        let run = self.run
        guard let listener = try? NWListener(using: Self.parameters(), on: NWEndpoint.Port(rawValue: N1MMBeacon.port)!)
        else { return }
        listener.newConnectionHandler = { [weak self] in self?.adopt($0, run: run) }
        listener.stateUpdateHandler = { [weak self] state in
            guard let self, self.run == run else { return }
            switch state {
            case .ready:
                Self.log.notice("listening on 12070")
                self.emit(.trouble(nil))
                self.emit(.listening)
            case .failed(let error):
                Self.log.error("TCP 12070: \(error.localizedDescription, privacy: .public)")
                self.listener?.cancel()
                self.listener = nil
                if case .posix(.EADDRINUSE) = error {
                    self.emit(.trouble(Self.portTaken))
                } else {
                    self.emit(.trouble("N1MM stations cannot reach this Mac: \(error.localizedDescription)"))
                }
                self.queue.asyncAfter(deadline: .now() + Self.retryDelay) { [weak self] in
                    guard let self, self.run == run, self.isRunning else { return }
                    self.open()
                }
            default: break
            }
        }
        self.listener = listener
        listener.start(queue: queue)
    }

    private func adopt(_ connection: NWConnection, run: Int) {
        guard self.run == run, case .hostPort(let host, _) = connection.endpoint else {
            connection.cancel()
            return
        }
        let id = UUID(), from = Self.text(host)
        inbound[id] = connection
        connection.stateUpdateHandler = { [weak self] state in
            guard let self, self.run == run else { return }
            switch state {
            case .failed, .cancelled:
                if self.inbound.removeValue(forKey: id) != nil { self.emit(.closed(connection: id)) }
                connection.cancel()
            default: break
            }
        }
        connection.start(queue: queue)
        receive(connection) { [weak self] data in self?.emit(.received(data, host: from, connection: id)) }
    }

    private func receive(_ connection: NWConnection, _ take: @escaping @Sendable (Data) -> Void) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty { take(data) }
            if isComplete || error != nil { connection.cancel() } else { self.receive(connection, take) }
        }
    }

    // MARK: The connection this Mac makes to each

    func link(to host: String) {
        queue.async { [self] in
            guard isRunning, wanted.insert(host).inserted else { return }
            dial(host, run: run)
        }
    }

    func unlink(from host: String) {
        queue.async { [self] in
            wanted.remove(host)
            linked.remove(host)
            if let connection = outbound.removeValue(forKey: host) { retire(connection) }
        }
    }

    private func dial(_ host: String, run: Int) {
        guard self.run == run, wanted.contains(host), outbound[host] == nil else { return }
        let connection = NWConnection(host: NWEndpoint.Host(host), port: NWEndpoint.Port(rawValue: N1MMBeacon.port)!,
                                      using: Self.parameters())
        outbound[host] = connection
        connection.stateUpdateHandler = { [weak self] state in
            guard let self, self.run == run, self.outbound[host] === connection else { return }
            switch state {
            case .ready:
                self.linked.insert(host)
                self.emit(.linked(host: host))
            case .waiting, .failed, .cancelled:
                self.outbound[host] = nil
                connection.stateUpdateHandler = nil
                connection.cancel()
                if self.linked.remove(host) != nil { self.emit(.unlinked(host: host)) }
                self.queue.asyncAfter(deadline: .now() + Self.retryDelay) { [weak self] in self?.dial(host, run: run) }
            default: break
            }
        }
        connection.start(queue: queue)
        // Only to notice it close: a station answers on its own connection.
        receive(connection) { _ in }
    }

    func send(_ data: Data, to host: String) {
        queue.async { [self] in
            guard linked.contains(host), let connection = outbound[host] else { return }
            connection.send(content: data, completion: .contentProcessed { error in
                if error != nil { connection.cancel() }
            })
        }
    }

    // MARK: Small things

    private static func parameters() -> NWParameters {
        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 5
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10
        let parameters = NWParameters(tls: nil, tcp: tcp)
        parameters.allowLocalEndpointReuse = true
        if let ip = parameters.defaultProtocolStack.internetProtocol as? NWProtocolIP.Options { ip.version = .v4 }
        return parameters
    }

    private static func address(_ host: UInt32, port: UInt16) -> sockaddr_in {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = port.bigEndian
        address.sin_addr = in_addr(s_addr: host.bigEndian)
        return address
    }

    private static func text(_ address: in_addr) -> String {
        var address = address
        var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        guard inet_ntop(AF_INET, &address, &text, socklen_t(INET_ADDRSTRLEN)) != nil else { return "" }
        return String(decoding: text.prefix { $0 != 0 }.map(UInt8.init(bitPattern:)), as: UTF8.self)
    }

    private static func text(_ host: NWEndpoint.Host) -> String {
        switch host {
        case .ipv4(let address): address.rawValue.map(String.init).joined(separator: ".")
        // An IPv4 station seen through a dual-stack socket.
        case .ipv6(let address): address.asIPv4.map { $0.rawValue.map(String.init).joined(separator: ".") } ?? "\(address)"
        case .name(let name, _): name
        @unknown default: "\(host)"
        }
    }
}
