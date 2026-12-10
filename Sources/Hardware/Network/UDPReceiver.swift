import Foundation

/// A UDP socket that sends to one host and also hears it — what a radio that
/// streams back to "the UDP port … on the client" needs, where `UDPSending`
/// only sends. Behind a protocol so tests deliver datagrams instead of
/// opening a socket (Article 5).
protocol UDPReceiving: UDPSending {
    /// Each datagram from the host the socket was opened to, on the socket's
    /// own read thread. Datagrams from any other address are not delivered.
    var onDatagram: (@Sendable (Data) -> Void)? { get set }
    /// The socket stopped reading by itself — an error from the kernel, not
    /// a `close()` — with the reason. Nothing more will be delivered. Called
    /// once, on the read thread.
    var onReadFailure: (@Sendable (String) -> Void)? { get set }
}

/// A BSD UDP socket bound to a port the kernel picks on every interface,
/// sending to one host and port with `sendto` and reading on one detached
/// thread. Not connected: a connected socket hears only the exact address and
/// port it sends to, and nothing says which port a radio streams *from*; so
/// it is filtered by the sender's address instead, and only that host is
/// heard.
///
/// It needs the sandbox's `com.apple.security.network.server` entitlement to
/// receive. Tests never open one; `FakeUDP` in the driver tests stands in.
///
/// Lifetime: the read thread owns the descriptor and is the only one to close
/// it, under `lock`, on its way out; `send` uses it under the same lock and
/// refuses once it is gone, so no thread touches a number the kernel has
/// handed to another socket. `close()` asks the thread to stop — it notices
/// within one poll interval — and no datagram that arrives after it returns
/// is delivered (one already being handed over may finish).
/// The thread holds the socket strongly until then, so `close()` is
/// mandatory; the owner calls it when it lets the socket go.
final class UDPReceiver: UDPReceiving, @unchecked Sendable {
    private let lock = NSLock()
    private var fd: Int32
    private var stopped = false
    private var handler: (@Sendable (Data) -> Void)?
    private var failureHandler: (@Sendable (String) -> Void)?
    private var failureCount = 0
    private var lastFailure: Int32?
    private let destination: sockaddr_in
    let localPort: UInt16
    let localDescription: String

    var onDatagram: (@Sendable (Data) -> Void)? {
        get { lock.withLock { handler } }
        set { lock.withLock { handler = newValue } }
    }

    var onReadFailure: (@Sendable (String) -> Void)? {
        get { lock.withLock { failureHandler } }
        set { lock.withLock { failureHandler = newValue } }
    }

    var sendFailures: (count: Int, lastErrno: Int32?) {
        lock.withLock { (failureCount, lastFailure) }
    }

    init(host: String, port: UInt16) throws {
        var hints = addrinfo()
        hints.ai_family = AF_INET
        hints.ai_socktype = SOCK_DGRAM
        hints.ai_protocol = IPPROTO_UDP
        var info: UnsafeMutablePointer<addrinfo>?
        guard getaddrinfo(host, String(port), &hints, &info) == 0, let first = info,
              let resolved = first.pointee.ai_addr else {
            throw UDPSender.UDPError.resolve(host)
        }
        let remote = resolved.withMemoryRebound(to: sockaddr_in.self, capacity: 1) { $0.pointee }
        freeaddrinfo(info)

        let s = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard s >= 0 else { throw UDPSender.UDPError.socket(errno) }
        var any = sockaddr_in()
        any.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        any.sin_family = sa_family_t(AF_INET)
        any.sin_port = 0
        any.sin_addr = in_addr(s_addr: INADDR_ANY)
        let bound = withUnsafePointer(to: &any) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.bind(s, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard bound == 0 else {
            let e = errno
            Darwin.close(s)
            throw UDPSender.UDPError.socket(e)
        }
        // Blocking, as `UDPSender`'s is: the read thread only reads after
        // `poll` says a datagram is waiting, and sends go out as they did.

        var local = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &local) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                _ = getsockname(s, $0, &length)
            }
        }
        fd = s
        destination = remote
        localPort = UInt16(bigEndian: local.sin_port)
        // The address the kernel would send from to that host, for the
        // transcript — a wrong interface (a VPN, a second NIC) shows up here.
        localDescription = "\(Self.sourceAddress(toward: remote) ?? "?"):\(localPort)"

        let thread = Thread { [self] in readLoop() }
        thread.name = "UDPReceiver.\(localPort)"
        thread.start()
    }

    /// The local address a connected probe socket gets toward `remote`. The
    /// probe sends nothing.
    private static func sourceAddress(toward remote: sockaddr_in) -> String? {
        let probe = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard probe >= 0 else { return nil }
        defer { Darwin.close(probe) }
        var target = remote
        let connected = withUnsafePointer(to: &target) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                Darwin.connect(probe, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
            }
        }
        guard connected == 0 else { return nil }
        var local = sockaddr_in()
        var length = socklen_t(MemoryLayout<sockaddr_in>.size)
        withUnsafeMutablePointer(to: &local) { pointer in
            pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                _ = getsockname(probe, $0, &length)
            }
        }
        var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
        return inet_ntop(AF_INET, &local.sin_addr, &text, socklen_t(INET_ADDRSTRLEN)).map { String(cString: $0) }
    }

    private func readLoop() {
        let sock: Int32 = lock.withLock { fd }
        let expected = destination.sin_addr.s_addr
        var buffer = [UInt8](repeating: 0, count: 65536)
        // Why the loop ended by itself, when it did; nil after a `close()`.
        var failure: String?
        while !lock.withLock({ stopped }) {
            var poller = pollfd(fd: sock, events: Int16(POLLIN), revents: 0)
            // A quarter second bounds how long a close waits for the thread
            // to notice; nothing else depends on it.
            let ready = poll(&poller, 1, 250)
            if ready < 0 {
                let e = errno
                if e == EINTR { continue }
                failure = String(cString: strerror(e))
                break
            }
            if poller.revents & Int16(POLLNVAL | POLLERR) != 0 {
                failure = poller.revents & Int16(POLLNVAL) != 0 ? "the socket is no longer valid" : "the socket reported an error"
                break
            }
            guard ready > 0 else { continue }
            var from = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &from) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                    buffer.withUnsafeMutableBytes {
                        recvfrom(sock, $0.baseAddress, $0.count, 0, address, &length)
                    }
                }
            }
            guard count > 0, from.sin_addr.s_addr == expected else { continue }
            let deliver: (@Sendable (Data) -> Void)? = lock.withLock { stopped ? nil : handler }
            deliver?(Data(buffer[0..<count]))
        }
        // Told only when the socket failed while still wanted: a `close()`
        // that raced the failure has already let it go.
        let tell: (@Sendable (String) -> Void)? = lock.withLock {
            let wanted = !stopped
            stopped = true
            if fd >= 0 { Darwin.close(fd) }
            fd = -1
            return wanted && failure != nil ? failureHandler : nil
        }
        if let tell, let failure { tell(failure) }
    }

    func send(_ data: Data) {
        var target = destination
        lock.withLock {
            guard fd >= 0, !stopped else { return }
            let sent = data.withUnsafeBytes { buffer in
                withUnsafePointer(to: &target) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(fd, buffer.baseAddress, buffer.count, 0, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
            if sent < 0 {
                failureCount += 1
                lastFailure = errno
            }
        }
    }

    /// Idempotent, any thread, including the read thread's own callback. The
    /// read thread closes the descriptor within one poll interval.
    func close() {
        lock.withLock {
            stopped = true
            handler = nil
            failureHandler = nil
        }
    }
}
