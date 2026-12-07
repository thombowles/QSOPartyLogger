import Foundation
@testable import QSOPartyLogger

/// A `UDPListening` that opens no socket (Constitution Article 5): it records
/// what the code under test sends and lets a test inject datagrams.
final class FakeUDPListener: UDPListening, @unchecked Sendable {
    private let lock = NSLock()
    private var handler: (@Sendable (Data, UDPPeer) -> Void)?
    private var sentLog: [(Data, UDPPeer)] = []
    private var closedFlag = false

    var onDatagram: (@Sendable (Data, UDPPeer) -> Void)? {
        get { lock.withLock { handler } }
        set { lock.withLock { handler = newValue } }
    }

    var sent: [(Data, UDPPeer)] { lock.withLock { sentLog } }
    var isClosed: Bool { lock.withLock { closedFlag } }

    func send(_ data: Data, to peer: UDPPeer) {
        lock.withLock { sentLog.append((data, peer)) }
    }

    func close() {
        lock.withLock { closedFlag = true }
    }

    /// A datagram arriving from `peer`.
    func receive(_ data: Data, from peer: UDPPeer) {
        let callback = onDatagram
        callback?(data, peer)
    }
}

/// A `TCPServing` that opens no socket: records sends, and a test plays the
/// client's side with `connect()`, `receive(_:)` and `drop()`.
final class FakeTCPServer: TCPServing, @unchecked Sendable {
    private let lock = NSLock()
    private var connectedHandler: (@Sendable () -> Void)?
    private var receiveHandler: (@Sendable (Data) -> Void)?
    private var disconnectedHandler: (@Sendable () -> Void)?
    private var sentLog: [Data] = []
    private var closedFlag = false
    private var dropCount = 0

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

    var sent: [Data] { lock.withLock { sentLog } }
    var isClosed: Bool { lock.withLock { closedFlag } }
    /// How many times the code under test dropped the client.
    var drops: Int { lock.withLock { dropCount } }

    func send(_ data: Data) {
        lock.withLock { sentLog.append(data) }
    }

    /// As the real server: the client is closed and the drop reported.
    func dropClient() {
        lock.withLock { dropCount += 1 }
        onClientDisconnected?()
    }

    func close() {
        lock.withLock { closedFlag = true }
    }

    /// A client connecting.
    func connect() { onClientConnected?() }

    /// Bytes arriving from the client.
    func receive(_ data: Data) { onReceive?(data) }

    /// The client going away.
    func drop() { onClientDisconnected?() }
}
