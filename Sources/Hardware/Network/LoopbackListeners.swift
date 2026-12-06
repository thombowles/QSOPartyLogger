import Foundation

// Loopback listeners for talking to WSJT-X on this Mac: a UDP socket (its
// binary status/decode/reply protocol) and a TCP server (a log-file feed or
// any line-oriented program that connects to us).
//
// Constitution Article 5: tests open no socket. `UDPListener` and `TCPServer`
// therefore have no unit test; the protocols exist so `FakeUDPListener` and
// `FakeTCPServer` (Tests/Hardware/LoopbackListenerFakes.swift) stand in for
// them, and the on-air bench (plan Task 10) is these two classes' proof.
//
// Both bind 127.0.0.1 only — nothing off this Mac can reach them — and both
// need the sandbox's `com.apple.security.network.server` entitlement.
// Callbacks fire on the listener's own read thread; callers hop to the main
// actor themselves.

/// Where a datagram came from, and so where a reply goes.
struct UDPPeer: Hashable, Sendable {
    let host: String
    let port: UInt16
}

enum ListenError: Error, LocalizedError, Equatable {
    /// Another program already holds the port (EADDRINUSE).
    case portInUse(UInt16)
    case failed(port: UInt16, errno: Int32)

    var errorDescription: String? {
        switch self {
        case .portInUse(let port):
            "Port \(port) is already in use by another program."
        case .failed(let port, let e):
            "Could not listen on port \(port): \(String(cString: strerror(e)))"
        }
    }
}

/// A loopback UDP socket, behind a protocol so tests inject datagrams and
/// record replies instead of binding a port.
protocol UDPListening: AnyObject, Sendable {
    var onDatagram: (@Sendable (Data, UDPPeer) -> Void)? { get set }
    func send(_ data: Data, to peer: UDPPeer)
    func close()
}

/// A loopback TCP server that serves one client at a time.
protocol TCPServing: AnyObject, Sendable {
    var onClientConnected: (@Sendable () -> Void)? { get set }
    var onReceive: (@Sendable (Data) -> Void)? { get set }
    var onClientDisconnected: (@Sendable () -> Void)? { get set }
    func send(_ data: Data)
    func close()
}

private func loopbackAddress(port: UInt16) -> sockaddr_in {
    var address = sockaddr_in()
    address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
    address.sin_family = sa_family_t(AF_INET)
    address.sin_port = port.bigEndian
    address.sin_addr = in_addr(s_addr: INADDR_LOOPBACK.bigEndian)
    return address
}

private func bindLoopback(_ fd: Int32, port: UInt16) -> Int32 {
    var address = loopbackAddress(port: port)
    let result = withUnsafePointer(to: &address) { pointer in
        pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
            Darwin.bind(fd, $0, socklen_t(MemoryLayout<sockaddr_in>.size))
        }
    }
    return result == 0 ? 0 : errno
}

private func makeNonBlocking(_ fd: Int32) {
    let flags = fcntl(fd, F_GETFL)
    _ = fcntl(fd, F_SETFL, flags | O_NONBLOCK)
}

private func listenError(port: UInt16, errno e: Int32) -> ListenError {
    e == EADDRINUSE ? .portInUse(port) : .failed(port: port, errno: e)
}

/// A bound loopback UDP socket with one detached read thread. Deliberately no
/// `SO_REUSEADDR` / `SO_REUSEPORT`: a port another program already holds is a
/// `ListenError.portInUse`, never a silent second owner that splits traffic.
final class UDPListener: UDPListening, @unchecked Sendable {
    private let lock = NSLock()
    private var fd: Int32
    private var handler: (@Sendable (Data, UDPPeer) -> Void)?

    var onDatagram: (@Sendable (Data, UDPPeer) -> Void)? {
        get { lock.withLock { handler } }
        set { lock.withLock { handler = newValue } }
    }

    init(port: UInt16) throws {
        let s = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard s >= 0 else { throw ListenError.failed(port: port, errno: errno) }
        let e = bindLoopback(s, port: port)
        guard e == 0 else {
            Darwin.close(s)
            throw listenError(port: port, errno: e)
        }
        makeNonBlocking(s)
        fd = s
        let thread = Thread { [weak self] in self?.readLoop() }
        thread.name = "UDPListener.\(port)"
        thread.start()
    }

    private func currentFD() -> Int32 { lock.withLock { fd } }

    private func readLoop() {
        var buffer = [UInt8](repeating: 0, count: 65536)
        while true {
            let handle = currentFD()
            guard handle >= 0 else { return }
            var pfd = pollfd(fd: handle, events: Int16(POLLIN), revents: 0)
            // A short timeout bounds how long this thread outlives `close()`.
            let ready = poll(&pfd, 1, 200)
            if ready < 0 {
                if errno == EINTR { continue }
                return
            }
            if pfd.revents & Int16(POLLNVAL | POLLERR) != 0 { return }
            guard ready > 0, pfd.revents & Int16(POLLIN) != 0 else { continue }
            var from = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &from) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                    buffer.withUnsafeMutableBytes {
                        recvfrom(handle, $0.baseAddress, $0.count, 0, address, &length)
                    }
                }
            }
            guard count >= 0 else { continue }
            var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            var ip = from.sin_addr
            let host = inet_ntop(AF_INET, &ip, &text, socklen_t(INET_ADDRSTRLEN))
                .map { String(cString: $0) } ?? "127.0.0.1"
            let peer = UDPPeer(host: host, port: UInt16(bigEndian: from.sin_port))
            onDatagram?(Data(buffer[0..<count]), peer)
        }
    }

    func send(_ data: Data, to peer: UDPPeer) {
        let handle = currentFD()
        guard handle >= 0 else { return }
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = peer.port.bigEndian
        guard inet_pton(AF_INET, peer.host, &address.sin_addr) == 1 else { return }
        _ = data.withUnsafeBytes { buffer in
            withUnsafePointer(to: &address) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                    sendto(handle, buffer.baseAddress, buffer.count, 0, $0,
                           socklen_t(MemoryLayout<sockaddr_in>.size))
                }
            }
        }
    }

    /// Idempotent; frees the port at once and joins nothing — the read thread
    /// notices within its poll timeout and exits.
    func close() {
        let handle: Int32 = lock.withLock {
            defer { fd = -1 }
            return fd
        }
        if handle >= 0 { Darwin.close(handle) }
    }

    deinit { close() }
}

/// A loopback TCP server: one client at a time, a second connection is closed
/// the moment it is accepted. One detached thread polls the listening socket
/// and the current client together.
final class TCPServer: TCPServing, @unchecked Sendable {
    private let lock = NSLock()
    private var listenFD: Int32
    private var clientFD: Int32 = -1
    private var connectedHandler: (@Sendable () -> Void)?
    private var receiveHandler: (@Sendable (Data) -> Void)?
    private var disconnectedHandler: (@Sendable () -> Void)?

    var onClientConnected: (@Sendable () -> Void)? {
        get { lock.withLock { connectedHandler } }
        set { lock.withLock { connectedHandler = newValue } }
    }

    var onReceive: (@Sendable (Data) -> Void)? {
        get { lock.withLock { receiveHandler } }
        set { lock.withLock { receiveHandler = newValue } }
    }

    var onClientDisconnected: (@Sendable () -> Void)? {
        get { lock.withLock { disconnectedHandler } }
        set { lock.withLock { disconnectedHandler = newValue } }
    }

    init(port: UInt16) throws {
        let s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard s >= 0 else { throw ListenError.failed(port: port, errno: errno) }
        // Lets a restart rebind through TIME_WAIT; a live listener still
        // refuses with EADDRINUSE (no SO_REUSEPORT).
        var on: Int32 = 1
        _ = setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
        let e = bindLoopback(s, port: port)
        guard e == 0, Darwin.listen(s, 1) == 0 else {
            let failure = e != 0 ? e : errno
            Darwin.close(s)
            throw listenError(port: port, errno: failure)
        }
        makeNonBlocking(s)
        listenFD = s
        let thread = Thread { [weak self] in self?.serveLoop() }
        thread.name = "TCPServer.\(port)"
        thread.start()
    }

    private func descriptors() -> (listen: Int32, client: Int32) {
        lock.withLock { (listenFD, clientFD) }
    }

    private func serveLoop() {
        var buffer = [UInt8](repeating: 0, count: 16384)
        while true {
            let (listening, client) = descriptors()
            guard listening >= 0 else { return }
            var fds = [pollfd(fd: listening, events: Int16(POLLIN), revents: 0)]
            if client >= 0 { fds.append(pollfd(fd: client, events: Int16(POLLIN), revents: 0)) }
            let ready = poll(&fds, nfds_t(fds.count), 200)
            if ready < 0 {
                if errno == EINTR { continue }
                return
            }
            guard ready > 0 else { continue }
            if fds[0].revents & Int16(POLLNVAL | POLLERR) != 0 { return }
            if fds[0].revents & Int16(POLLIN) != 0 { accept(listening) }
            if fds.count > 1, fds[1].revents != 0 { read(client, into: &buffer) }
        }
    }

    private func accept(_ listening: Int32) {
        let accepted = Darwin.accept(listening, nil, nil)
        guard accepted >= 0 else { return }
        var on: Int32 = 1
        _ = setsockopt(accepted, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        let taken: Bool = lock.withLock {
            guard clientFD < 0, listenFD >= 0 else { return false }
            clientFD = accepted
            return true
        }
        guard taken else {
            Darwin.close(accepted)
            return
        }
        makeNonBlocking(accepted)
        onClientConnected?()
    }

    private func read(_ client: Int32, into buffer: inout [UInt8]) {
        let count = buffer.withUnsafeMutableBytes { Darwin.recv(client, $0.baseAddress, $0.count, 0) }
        if count > 0 {
            onReceive?(Data(buffer[0..<count]))
            return
        }
        if count < 0, errno == EAGAIN || errno == EINTR { return }
        // EOF or a hard error: the client is gone.
        let dropped: Bool = lock.withLock {
            guard clientFD == client else { return false }
            clientFD = -1
            return true
        }
        guard dropped else { return }
        Darwin.close(client)
        onClientDisconnected?()
    }

    func send(_ data: Data) {
        let client = lock.withLock { clientFD }
        guard client >= 0 else { return }
        data.withUnsafeBytes { buffer in
            var offset = 0
            var spins = 0
            while offset < buffer.count {
                let n = Darwin.send(client, buffer.baseAddress! + offset, buffer.count - offset, 0)
                if n > 0 {
                    offset += n
                } else if n < 0, errno == EAGAIN, spins < 50 {
                    spins += 1
                    usleep(2000)
                } else if n < 0, errno == EINTR {
                    continue
                } else {
                    return
                }
            }
        }
    }

    /// Idempotent; closes the listener and any client, joins nothing, and does
    /// not report the client as disconnected.
    func close() {
        let (listening, client): (Int32, Int32) = lock.withLock {
            defer {
                listenFD = -1
                clientFD = -1
            }
            return (listenFD, clientFD)
        }
        if listening >= 0 { Darwin.close(listening) }
        if client >= 0 { Darwin.close(client) }
    }

    deinit { close() }
}
