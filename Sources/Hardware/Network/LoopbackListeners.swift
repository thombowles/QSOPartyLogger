import Foundation

// Loopback listeners for talking to WSJT-X on this Mac: a UDP socket (its
// binary status/decode/reply protocol) and a TCP server (DX Lab Commander's
// radio protocol, through which WSJT-X may reach the radio: one client at a
// time).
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
//
// Lifetime argument (close-then-rebind must not race):
//  - The descriptors are closed only while holding `ReaderLife.lock`, and only
//    by the read thread — at its exit, or inline when `close()` is called from
//    one of its own callbacks. The thread never uses a descriptor after that,
//    and `send` runs under the same lock and refuses once released, so no
//    thread can touch a number the kernel has since handed to a new socket.
//  - `close()` from any other thread requests a stop, wakes the thread through
//    a private pipe (so it does not wait out a poll timeout), and WAITS for the
//    thread to exit (bounded at 2 s as a safety net). So when `close()`
//    returns, the port is free, the old thread is gone, and no callback is
//    running or will run: `init(port:)` on the same port may follow at once.
//  - Called from inside a callback, `close()` cannot wait for itself: it
//    releases the descriptors right there (port free on return), and the loop
//    then runs no further callback. Nothing is joined from the thread itself.
//  - `close()` is idempotent, safe from any thread, and never fires
//    `onClientDisconnected`.
//  - `TCPServer.dropClient()` only records the request under the lock and
//    wakes the read thread; the read thread closes the client descriptor
//    itself, so the rule above holds for it too.
//  - There is no `deinit` safety net: the read thread holds the listener
//    strongly, so deinit could not run while it was live anyway. `close()` is
//    mandatory; the owner calls it when it lets the listener go.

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
    /// Close the current client's connection, if there is one, and keep
    /// listening. Reported through `onClientDisconnected` like any drop.
    func dropClient()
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

/// The stop/wake/exit protocol shared by both listeners (see the lifetime
/// argument at the top of the file). `lock` guards the owner's descriptors as
/// well as this state, so "use a descriptor" and "close it" never overlap.
private final class ReaderLife: @unchecked Sendable {
    private let lock = NSLock()
    let wakeRead: Int32
    private let wakeWrite: Int32
    private var stopped = false
    private var released = false
    private var reader: Thread?
    private let exitCondition = NSCondition()
    private var exited = false

    /// nil when the wake pipe could not be made.
    init?() {
        var ends: [Int32] = [-1, -1]
        guard pipe(&ends) == 0 else { return nil }
        wakeRead = ends[0]
        wakeWrite = ends[1]
        makeNonBlocking(wakeRead)
        makeNonBlocking(wakeWrite)
    }

    var isStopped: Bool { lock.withLock { stopped } }

    /// Names the thread that owns the descriptors; call before starting it.
    func attach(_ thread: Thread) { lock.withLock { reader = thread } }

    /// Runs `body` only while the descriptors are still open, holding the lock
    /// so they cannot be closed underneath it. For use outside the read thread
    /// (`send`) and for the owner's descriptor bookkeeping.
    func whileLive(_ body: () -> Void) {
        lock.withLock {
            if !released && !stopped { body() }
        }
    }

    /// Like `whileLive` but for the read thread, which must keep working until
    /// it has been told to stop (and so ignores `stopped`, only `released`).
    @discardableResult
    func whileOpen<T>(_ body: () -> T) -> T? {
        lock.withLock { released ? nil : body() }
    }

    /// Records the stop request and wakes the read thread. True when the
    /// caller *is* the read thread (a callback calling `close()`).
    func requestStop() -> Bool {
        lock.withLock {
            stopped = true
            if !released {
                var byte: UInt8 = 1
                _ = Darwin.write(wakeWrite, &byte, 1)
            }
            return Thread.current === reader
        }
    }

    /// Wakes the read thread without stopping it, so it acts on a request
    /// recorded under the lock (`TCPServer.dropClient`). Nothing once stopped
    /// or released.
    func wake() {
        lock.withLock {
            guard !released, !stopped else { return }
            var byte: UInt8 = 1
            _ = Darwin.write(wakeWrite, &byte, 1)
        }
    }

    /// Empties the wake pipe. Read thread only, before it releases.
    func drainWake() {
        var bytes = [UInt8](repeating: 0, count: 16)
        while Darwin.read(wakeRead, &bytes, bytes.count) > 0 {}
    }

    /// Closes the owner's descriptors (via `closeOwned`, under the lock) and
    /// the wake pipe, once. Only the read thread calls this, except for the
    /// failed-init path before the thread exists.
    func release(_ closeOwned: () -> Void) {
        lock.withLock {
            guard !released else { return }
            released = true
            closeOwned()
            Darwin.close(wakeRead)
            Darwin.close(wakeWrite)
        }
    }

    func readerExited() {
        exitCondition.lock()
        exited = true
        exitCondition.broadcast()
        exitCondition.unlock()
    }

    /// Blocks until the read thread has finished, at most two seconds.
    func waitForExit() {
        let deadline = Date(timeIntervalSinceNow: 2)
        exitCondition.lock()
        while !exited {
            if !exitCondition.wait(until: deadline) { break }
        }
        exitCondition.unlock()
    }
}

/// A bound loopback UDP socket with one detached read thread. Deliberately no
/// `SO_REUSEADDR` / `SO_REUSEPORT`: a port another program already holds is a
/// `ListenError.portInUse`, never a silent second owner that splits traffic.
final class UDPListener: UDPListening, @unchecked Sendable {
    private let life: ReaderLife
    private let socketFD: Int32
    private let handlerLock = NSLock()
    private var handler: (@Sendable (Data, UDPPeer) -> Void)?

    var onDatagram: (@Sendable (Data, UDPPeer) -> Void)? {
        get { handlerLock.withLock { handler } }
        set { handlerLock.withLock { handler = newValue } }
    }

    init(port: UInt16) throws {
        guard let life = ReaderLife() else { throw ListenError.failed(port: port, errno: errno) }
        let s = socket(AF_INET, SOCK_DGRAM, IPPROTO_UDP)
        guard s >= 0 else {
            let e = errno
            life.release {}
            throw ListenError.failed(port: port, errno: e)
        }
        let e = bindLoopback(s, port: port)
        guard e == 0 else {
            life.release { Darwin.close(s) }
            throw listenError(port: port, errno: e)
        }
        makeNonBlocking(s)
        self.life = life
        socketFD = s
        let thread = Thread { [self] in readLoop() }
        thread.name = "UDPListener.\(port)"
        life.attach(thread)
        thread.start()
    }

    private func readLoop() {
        let sock = socketFD
        defer {
            life.release { Darwin.close(sock) }
            life.readerExited()
        }
        var buffer = [UInt8](repeating: 0, count: 65536)
        while !life.isStopped {
            var fds = [pollfd(fd: sock, events: Int16(POLLIN), revents: 0),
                       pollfd(fd: life.wakeRead, events: Int16(POLLIN), revents: 0)]
            // The wake pipe ends the wait at once; the timeout is a backstop.
            let ready = poll(&fds, 2, 1000)
            if ready < 0 {
                if errno == EINTR { continue }
                return
            }
            if fds[1].revents != 0 { return }
            if fds[0].revents & Int16(POLLNVAL | POLLERR) != 0 { return }
            guard ready > 0, fds[0].revents & Int16(POLLIN) != 0 else { continue }
            var from = sockaddr_in()
            var length = socklen_t(MemoryLayout<sockaddr_in>.size)
            let count = withUnsafeMutablePointer(to: &from) { pointer in
                pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) { address in
                    buffer.withUnsafeMutableBytes {
                        recvfrom(sock, $0.baseAddress, $0.count, 0, address, &length)
                    }
                }
            }
            guard count >= 0 else { continue }
            var text = [CChar](repeating: 0, count: Int(INET_ADDRSTRLEN))
            var ip = from.sin_addr
            let host = inet_ntop(AF_INET, &ip, &text, socklen_t(INET_ADDRSTRLEN))
                .map { String(cString: $0) } ?? "127.0.0.1"
            let peer = UDPPeer(host: host, port: UInt16(bigEndian: from.sin_port))
            guard !life.isStopped else { return }
            onDatagram?(Data(buffer[0..<count]), peer)
        }
    }

    func send(_ data: Data, to peer: UDPPeer) {
        var address = sockaddr_in()
        address.sin_len = UInt8(MemoryLayout<sockaddr_in>.size)
        address.sin_family = sa_family_t(AF_INET)
        address.sin_port = peer.port.bigEndian
        guard inet_pton(AF_INET, peer.host, &address.sin_addr) == 1 else { return }
        let sock = socketFD
        // Non-blocking, so holding the lock for the call is brief.
        life.whileLive {
            _ = data.withUnsafeBytes { buffer in
                withUnsafePointer(to: &address) { pointer in
                    pointer.withMemoryRebound(to: sockaddr.self, capacity: 1) {
                        sendto(sock, buffer.baseAddress, buffer.count, 0, $0,
                               socklen_t(MemoryLayout<sockaddr_in>.size))
                    }
                }
            }
        }
    }

    /// Idempotent, any thread. Off the read thread it returns once the thread
    /// has exited and the port is free; from a callback it frees the port
    /// itself. No callback fires after it returns.
    func close() {
        if life.requestStop() {
            let sock = socketFD
            life.release { Darwin.close(sock) }
        } else {
            life.waitForExit()
        }
    }
}

/// A loopback TCP server: one client at a time, a second connection is closed
/// the moment it is accepted. One detached thread polls the listening socket
/// and the current client together.
final class TCPServer: TCPServing, @unchecked Sendable {
    private let life: ReaderLife
    private let listenFD: Int32
    /// Guarded by `life`'s lock (via `whileOpen` / `whileLive`).
    private var clientFD: Int32 = -1
    /// `dropClient` was called; the read thread acts on it. Same lock.
    private var dropAsked = false
    private let handlerLock = NSLock()
    private var connectedHandler: (@Sendable () -> Void)?
    private var receiveHandler: (@Sendable (Data) -> Void)?
    private var disconnectedHandler: (@Sendable () -> Void)?

    var onClientConnected: (@Sendable () -> Void)? {
        get { handlerLock.withLock { connectedHandler } }
        set { handlerLock.withLock { connectedHandler = newValue } }
    }

    var onReceive: (@Sendable (Data) -> Void)? {
        get { handlerLock.withLock { receiveHandler } }
        set { handlerLock.withLock { receiveHandler = newValue } }
    }

    var onClientDisconnected: (@Sendable () -> Void)? {
        get { handlerLock.withLock { disconnectedHandler } }
        set { handlerLock.withLock { disconnectedHandler = newValue } }
    }

    init(port: UInt16) throws {
        guard let life = ReaderLife() else { throw ListenError.failed(port: port, errno: errno) }
        let s = socket(AF_INET, SOCK_STREAM, IPPROTO_TCP)
        guard s >= 0 else {
            let e = errno
            life.release {}
            throw ListenError.failed(port: port, errno: e)
        }
        // Lets a restart rebind through TIME_WAIT; a live listener still
        // refuses with EADDRINUSE (no SO_REUSEPORT).
        var on: Int32 = 1
        _ = setsockopt(s, SOL_SOCKET, SO_REUSEADDR, &on, socklen_t(MemoryLayout<Int32>.size))
        let e = bindLoopback(s, port: port)
        guard e == 0, Darwin.listen(s, 1) == 0 else {
            let failure = e != 0 ? e : errno
            life.release { Darwin.close(s) }
            throw listenError(port: port, errno: failure)
        }
        makeNonBlocking(s)
        self.life = life
        listenFD = s
        let thread = Thread { [self] in serveLoop() }
        thread.name = "TCPServer.\(port)"
        life.attach(thread)
        thread.start()
    }

    private func closeDescriptors() {
        Darwin.close(listenFD)
        if clientFD >= 0 { Darwin.close(clientFD) }
        clientFD = -1
    }

    /// The most reads of the client in one wake: enough to reach a close that
    /// follows a command or two, bounded so a client that never stops sending
    /// cannot keep the loop from accepting or stopping.
    static let readsPerWake = 8

    /// One thing a wake of the serve loop does.
    enum ServeStep: Equatable, Sendable { case dropClient, readClient, accept }

    /// What one wake of the serve loop does, in order. The held client is
    /// dealt with before a new connection is accepted: a dropped client goes
    /// first, then the client's own read — which is where its EOF is seen —
    /// so a reconnect that arrives in the same wake as the old connection's
    /// close is taken as the client, not refused as a second one. A client
    /// being dropped is not read.
    static func steps(dropRequested: Bool, clientReadable: Bool, listenerReadable: Bool)
        -> [ServeStep] {
        var out: [ServeStep] = []
        if dropRequested { out.append(.dropClient) }
        if clientReadable, !dropRequested { out.append(.readClient) }
        if listenerReadable { out.append(.accept) }
        return out
    }

    private func serveLoop() {
        defer {
            life.release { closeDescriptors() }
            life.readerExited()
        }
        var buffer = [UInt8](repeating: 0, count: 16384)
        while !life.isStopped {
            // Only this thread changes `clientFD` (besides the final release).
            guard let client = life.whileOpen({ clientFD }) else { return }
            var fds = [pollfd(fd: listenFD, events: Int16(POLLIN), revents: 0),
                       pollfd(fd: life.wakeRead, events: Int16(POLLIN), revents: 0)]
            if client >= 0 { fds.append(pollfd(fd: client, events: Int16(POLLIN), revents: 0)) }
            // The wake pipe ends the wait at once; the timeout is a backstop.
            let ready = poll(&fds, nfds_t(fds.count), 1000)
            if ready < 0 {
                if errno == EINTR { continue }
                return
            }
            // The pipe wakes the thread to stop, or to drop the client.
            if fds[1].revents != 0 {
                if life.isStopped { return }
                life.drainWake()
            }
            if fds[0].revents & Int16(POLLNVAL | POLLERR) != 0 { return }
            guard ready > 0 else { continue }
            let dropRequested = life.whileOpen { () -> Bool in
                let asked = dropAsked
                dropAsked = false
                return asked
            } ?? false
            let plan = Self.steps(dropRequested: dropRequested,
                                  clientReadable: fds.count > 2 && fds[2].revents != 0,
                                  listenerReadable: fds[0].revents & Int16(POLLIN) != 0)
            for step in plan {
                switch step {
                case .dropClient: dropCurrentClient()
                case .readClient: readClient(client, into: &buffer)
                case .accept: acceptClient()
                }
                // A callback may have closed the server: touch nothing more.
                if life.isStopped { return }
            }
        }
    }

    /// Asks the read thread to close the current client and report it.
    func dropClient() {
        life.whileLive { dropAsked = true }
        life.wake()
    }

    /// Read thread only: the held client closed and reported, once.
    private func dropCurrentClient() {
        var dropped = false
        life.whileOpen {
            if clientFD >= 0 {
                Darwin.close(clientFD)
                clientFD = -1
                dropped = true
            }
        }
        guard dropped, !life.isStopped else { return }
        onClientDisconnected?()
    }

    private func acceptClient() {
        let accepted = Darwin.accept(listenFD, nil, nil)
        guard accepted >= 0 else { return }
        var on: Int32 = 1
        _ = setsockopt(accepted, SOL_SOCKET, SO_NOSIGPIPE, &on, socklen_t(MemoryLayout<Int32>.size))
        makeNonBlocking(accepted)
        var taken = false
        life.whileLive {
            if clientFD < 0 {
                clientFD = accepted
                taken = true
            }
        }
        guard taken else {
            Darwin.close(accepted)
            return
        }
        guard !life.isStopped else { return }
        onClientConnected?()
    }

    /// Reads what the client has sent, a few times over, so data followed by
    /// the client's close is all taken in one wake and the close is seen
    /// before the next connection is accepted (`steps`).
    private func readClient(_ client: Int32, into buffer: inout [UInt8]) {
        var reads = 0
        var count = 0
        while true {
            count = buffer.withUnsafeMutableBytes { Darwin.recv(client, $0.baseAddress, $0.count, 0) }
            guard count > 0 else { break }
            guard !life.isStopped else { return }
            onReceive?(Data(buffer[0..<count]))
            // A callback may have closed the server, and with it this client.
            reads += 1
            if life.isStopped || reads >= Self.readsPerWake { return }
        }
        if count < 0, errno == EAGAIN || errno == EINTR { return }
        // EOF or a hard error: the client is gone. Reported exactly once, by
        // this thread, and not at all once a stop has been requested.
        var dropped = false
        life.whileOpen {
            if clientFD == client {
                Darwin.close(client)
                clientFD = -1
                dropped = true
            }
        }
        guard dropped, !life.isStopped else { return }
        onClientDisconnected?()
    }

    func send(_ data: Data) {
        // Holds the lock while writing so `close()` cannot free the descriptor
        // mid-write; retries are bounded (about 100 ms) and the socket is
        // non-blocking.
        life.whileLive {
            let client = clientFD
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
    }

    /// Idempotent, any thread. Off the read thread it returns once the thread
    /// has exited and the port is free; from a callback it frees the port
    /// itself. No callback fires after it returns, and it never reports the
    /// client as disconnected.
    func close() {
        if life.requestStop() {
            life.release { closeDescriptors() }
        } else {
            life.waitForExit()
        }
    }
}
