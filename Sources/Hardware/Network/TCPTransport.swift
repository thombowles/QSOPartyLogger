import Foundation
import Network

/// `SerialTransport` over TCP — used for FlexRadio CAT and the DX cluster.
/// Control lines don't exist over TCP, so `set(line:)` is a no-op; the baud
/// rate passed to `open` is ignored. Writes issued before the connection is
/// ready are queued and flushed on connect, so callers can fire-and-forget
/// their setup commands exactly like they do on a serial port.
final class TCPTransport: NetworkTransport, DrainableTransport, @unchecked Sendable {

    private let host: NWEndpoint.Host
    /// The host as given, so a driver can open a datagram channel to the
    /// same radio (`NetworkTransport`).
    let hostName: String
    private let endpointPort: NWEndpoint.Port
    /// The port this transport actually dials (`NetworkTransport`).
    var port: UInt16 { endpointPort.rawValue }
    private let queue = DispatchQueue(label: "org.b5n.QSOPartyLogger.tcp", qos: .userInitiated)
    private let lock = NSLock()
    private var connection: NWConnection?
    private var ready = false
    private var pending: [Data] = []
    /// Writes given to the connection that it has not yet reported processed
    /// — handed to the system, or failed. `drain` waits for this to reach 0.
    private let flight = NSCondition()
    private var inFlight = 0

    var onReceive: (@Sendable (Data) -> Void)?
    /// Connection failed or was closed by the remote end (TCP-specific — the
    /// SerialTransport protocol has no equivalent signal).
    var onDisconnect: (@Sendable (String) -> Void)?
    /// Connection is stalled waiting for a viable path (Local Network
    /// permission, DNS, cable). Transient — the connection keeps retrying.
    var onWaiting: (@Sendable (String) -> Void)?

    var isOpen: Bool {
        lock.withLock { connection != nil }
    }

    init(host: String, port: UInt16) {
        self.hostName = host
        self.host = NWEndpoint.Host(host)
        self.endpointPort = NWEndpoint.Port(rawValue: port) ?? NWEndpoint.Port(rawValue: 4992)!
    }

    func open(baudRate: Int) throws {
        let conn = NWConnection(host: host, port: endpointPort, using: .tcp)
        lock.withLock {
            connection = conn
            ready = false
        }
        conn.stateUpdateHandler = { [weak self] state in
            guard let self else { return }
            switch state {
            case .ready:
                let queued: [Data] = self.lock.withLock {
                    self.ready = true
                    let p = self.pending
                    self.pending = []
                    return p
                }
                for data in queued {
                    self.send(data, on: conn)
                }
                self.receiveLoop(conn)
            case .failed(let error):
                self.onDisconnect?(error.localizedDescription)
                self.close()
            case .waiting(let error):
                // NOT fatal: .waiting covers "no viable path *yet*" — most
                // importantly the unanswered macOS Local Network permission
                // prompt, plus DNS hiccups and unplugged interfaces.
                // NWConnection retries by itself when the path changes (e.g.
                // the user clicks Allow), so keep the connection alive and
                // just report why it's stalled.
                self.onWaiting?(error.localizedDescription)
            default:
                break
            }
        }
        conn.start(queue: queue)
    }

    func close() {
        let conn: NWConnection? = lock.withLock {
            let c = connection
            connection = nil
            ready = false
            pending = []
            return c
        }
        conn?.stateUpdateHandler = nil
        conn?.cancel()
    }

    func write(_ data: Data) {
        let conn: NWConnection? = lock.withLock {
            guard ready else {
                pending.append(data)
                return nil
            }
            return connection
        }
        if let conn { send(data, on: conn) }
    }

    /// One write, counted until the connection reports it processed — which
    /// it does for every send, a cancelled one included.
    private func send(_ data: Data, on conn: NWConnection) {
        flight.withLock { inFlight += 1 }
        conn.send(content: data, completion: .contentProcessed { [flight, weak self] _ in
            flight.withLock {
                self?.inFlight -= 1
                flight.broadcast()
            }
        })
    }

    /// `DrainableTransport`. Writes still queued for a connection that is not
    /// ready have nowhere to go and are not waited for.
    @discardableResult
    func drain(timeout: TimeInterval) -> Bool {
        let deadline = Date().addingTimeInterval(timeout)
        return flight.withLock {
            while inFlight > 0 {
                if !flight.wait(until: deadline) { return inFlight == 0 }
            }
            return true
        }
    }

    /// No control lines over TCP.
    func set(line: SerialLine, active: Bool) {}

    private func receiveLoop(_ conn: NWConnection) {
        conn.receive(minimumIncompleteLength: 1, maximumLength: 65536) { [weak self] data, _, isComplete, error in
            guard let self else { return }
            if let data, !data.isEmpty {
                self.onReceive?(data)
            }
            if isComplete || error != nil {
                if self.isOpen {
                    self.onDisconnect?(error?.localizedDescription ?? "Connection closed by remote host")
                    self.close()
                }
                return
            }
            self.receiveLoop(conn)
        }
    }
}
