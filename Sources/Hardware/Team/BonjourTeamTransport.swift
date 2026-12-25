import CryptoKit
import Foundation
import Network
import os

/// The real `TeamTransport`: Bonjour finds the stations, TCP under TLS joins
/// them. The TLS key is made from the team code, so a station with another
/// code cannot connect at all, and nothing on the network can read the log.
///
/// Every station listens and every station looks. Of two that see each other,
/// the one with the lower id dials, so there is one connection and not two.
/// An address, typed by hand or heard from a teammate, is always dialed;
/// `TeamLink` drops a duplicate.
///
/// No unit test (Article 5): `FakeTeamTransport` stands in for it.
final class BonjourTeamTransport: TeamTransport, @unchecked Sendable {
    static let serviceType = "_qsopartylog._tcp"
    /// If the usual port is taken — a second copy on one Mac — any other will
    /// do: Bonjour, the invitation and the introductions carry the real one.
    static let preferredPort = TeamAddress.defaultPort
    private static let retryDelay: TimeInterval = 5
    /// How long a dialed station has to finish the TLS handshake. One with
    /// another team code drops the handshake and the dialing side is never
    /// told: the connection stays `.preparing` for good (seen on macOS 26,
    /// 2026-12-24). TCP's own timeout, below, is shorter, so a station that
    /// cannot be reached at all is not mistaken for one with another code.
    private static let handshakeLimit: TimeInterval = 9
    /// A second way to a station already joined is kept in reserve: tried
    /// again this often, in case the first has gone for good.
    private static let duplicateRetryDelay: TimeInterval = 30

    private static let log = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "team")

    /// Everything below is touched on this queue only.
    private let queue = DispatchQueue(label: "org.b5n.QSOPartyLogger.team", qos: .userInitiated)
    private let handlerLock = NSLock()
    private var handler: (@Sendable (TeamTransportEvent) -> Void)?

    private struct Target {
        let endpoint: NWEndpoint
        let name: String
        /// As typed or heard; nil for a station Bonjour found.
        var address: String?
        /// Heard from a teammate: tried once, and no complaint if it fails.
        /// The teammate offers it again.
        var isOnce = false
    }

    private var configuration: TeamTransportConfiguration?
    /// Raised by every start and stop, so work left over from an earlier run
    /// knows it is stale.
    private var run = 0
    private var listener: NWListener?
    private var browser: NWBrowser?
    private var connections: [TeamConnectionID: NWConnection] = [:]
    private var opened: Set<TeamConnectionID> = []
    /// Stations to keep a connection to, by service name or typed address.
    private var targets: [String: Target] = [:]
    private var dialing: [String: TeamConnectionID] = [:]

    var onEvent: (@Sendable (TeamTransportEvent) -> Void)? {
        get { handlerLock.withLock { handler } }
        set { handlerLock.withLock { handler = newValue } }
    }

    private func emit(_ event: TeamTransportEvent) { onEvent?(event) }

    // MARK: Start and stop

    func start(_ configuration: TeamTransportConfiguration) {
        queue.async { [self] in
            tearDown()
            self.configuration = configuration
            startListener(port: NWEndpoint.Port(rawValue: Self.preferredPort)!)
            startBrowser()
            TeamAddress.list(configuration.otherAddress).forEach(addTypedAddress)
        }
    }

    func stop() {
        queue.async { [self] in tearDown() }
    }

    private func tearDown() {
        run += 1
        configuration = nil
        listener?.stateUpdateHandler = nil
        listener?.newConnectionHandler = nil
        listener?.cancel()
        listener = nil
        browser?.stateUpdateHandler = nil
        browser?.browseResultsChangedHandler = nil
        browser?.cancel()
        browser = nil
        targets = [:]
        dialing = [:]
        opened = []
        // `cancel` lets what was already handed over go out first.
        for connection in connections.values {
            connection.stateUpdateHandler = nil
            connection.cancel()
        }
        connections = [:]
    }

    // MARK: TLS from the team code

    private static func parameters(teamCode: String) -> NWParameters {
        let tls = NWProtocolTLS.Options()
        let key = HMAC<SHA256>.authenticationCode(
            for: Data("QSOPartyLogger team 1".utf8), using: SymmetricKey(data: Data(teamCode.utf8)))
        let secret = key.withUnsafeBytes { DispatchData(bytes: $0) }
        let identity = Data("QSOPartyLogger".utf8).withUnsafeBytes { DispatchData(bytes: $0) }
        let options = tls.securityProtocolOptions
        sec_protocol_options_add_pre_shared_key(options, secret as __DispatchData, identity as __DispatchData)
        // Pre-shared keys in Network.framework are a TLS 1.2 suite.
        sec_protocol_options_append_tls_ciphersuite(
            options, tls_ciphersuite_t(rawValue: UInt16(TLS_PSK_WITH_AES_128_GCM_SHA256))!)
        sec_protocol_options_set_min_tls_protocol_version(options, .TLSv12)
        sec_protocol_options_set_max_tls_protocol_version(options, .TLSv12)
        // A resumed session skips the key: a Mac whose code was changed while
        // running still got in to the old team (seen on macOS 26, 2026-12-24).
        sec_protocol_options_set_tls_resumption_enabled(options, false)
        sec_protocol_options_set_tls_tickets_enabled(options, false)

        let tcp = NWProtocolTCP.Options()
        tcp.noDelay = true
        tcp.connectionTimeout = 6
        tcp.enableKeepalive = true
        tcp.keepaliveIdle = 10
        return NWParameters(tls: tls, tcp: tcp)
    }

    // MARK: Being found

    private func startListener(port: NWEndpoint.Port) {
        guard let configuration else { return }
        let run = self.run
        do {
            let parameters = Self.parameters(teamCode: configuration.teamCode)
            let listener = try NWListener(using: parameters, on: port)
            var txt = NWTXTRecord()
            txt["name"] = configuration.stationName
            listener.service = NWListener.Service(name: configuration.stationID, type: Self.serviceType, txtRecord: txt)
            listener.newConnectionHandler = { [weak self] connection in
                self?.adopt(connection, target: nil, run: run)
            }
            listener.stateUpdateHandler = { [weak self] state in
                guard let self, self.run == run else { return }
                switch state {
                case .ready:
                    let actual = self.listener?.port?.rawValue ?? port.rawValue
                    Self.log.notice("listening on \(actual)")
                    self.emit(.listening(port: actual))
                    self.emit(.trouble(nil))
                case .failed(let error):
                    Self.log.error("listener failed: \(error.localizedDescription, privacy: .public)")
                    self.listener?.cancel()
                    self.listener = nil
                    if port != .any, case .posix(.EADDRINUSE) = error {
                        self.startListener(port: .any)
                    } else {
                        self.emit(.trouble("Other stations cannot reach this Mac: \(error.localizedDescription)"))
                        self.queue.asyncAfter(deadline: .now() + Self.retryDelay) { [weak self] in
                            guard let self, self.run == run, self.listener == nil else { return }
                            self.startListener(port: NWEndpoint.Port(rawValue: Self.preferredPort)!)
                        }
                    }
                case .waiting(let error):
                    self.emit(.trouble(Self.advice(error)))
                default: break
                }
            }
            self.listener = listener
            listener.start(queue: queue)
        } catch {
            emit(.trouble("Other stations cannot reach this Mac: \(error.localizedDescription)"))
        }
    }

    // MARK: Finding

    private func startBrowser() {
        guard let configuration else { return }
        let run = self.run
        let browser = NWBrowser(for: .bonjourWithTXTRecord(type: Self.serviceType, domain: nil), using: .tcp)
        browser.browseResultsChangedHandler = { [weak self] results, _ in
            guard let self, self.run == run else { return }
            var found: [String: Target] = [:]
            for result in results {
                guard case .service(let id, _, _, _) = result.endpoint, id != configuration.stationID else { continue }
                // Only one of the two dials: the lower id.
                guard configuration.stationID < id else { continue }
                var name = id
                if case .bonjour(let txt) = result.metadata, let given = txt["name"], !given.isEmpty { name = given }
                found[id] = Target(endpoint: result.endpoint, name: name)
            }
            let addressed = self.targets.filter { $0.value.address != nil }
            self.targets = found.merging(addressed) { a, _ in a }
            for key in found.keys { self.dial(key, run: run) }
        }
        browser.stateUpdateHandler = { [weak self] state in
            guard let self, self.run == run else { return }
            switch state {
            case .waiting(let error):
                self.emit(.trouble(Self.advice(error)))
            case .failed(let error):
                Self.log.error("browser failed: \(error.localizedDescription, privacy: .public)")
                self.browser?.cancel()
                self.browser = nil
                self.queue.asyncAfter(deadline: .now() + Self.retryDelay) { [weak self] in
                    guard let self, self.run == run, self.browser == nil else { return }
                    self.startBrowser()
                }
            default: break
            }
        }
        self.browser = browser
        browser.start(queue: queue)
    }

    private func addTypedAddress(_ text: String) {
        guard let address = TeamAddress(text) else {
            emit(.trouble("“\(text)” is not an address."))
            return
        }
        aim(at: address, as: text, isOnce: false)
    }

    func dial(_ address: String) {
        queue.async { [self] in
            guard let parsed = TeamAddress(address), targets[Self.key(parsed)] == nil else { return }
            aim(at: parsed, as: address, isOnce: true)
        }
    }

    private static func key(_ address: TeamAddress) -> String { "address:\(address.host):\(address.port)" }

    private func aim(at address: TeamAddress, as text: String, isOnce: Bool) {
        guard configuration != nil else { return }
        let endpoint = NWEndpoint.hostPort(host: NWEndpoint.Host(address.host), port: NWEndpoint.Port(rawValue: address.port)!)
        let key = Self.key(address)
        targets[key] = Target(endpoint: endpoint, name: text, address: text, isOnce: isOnce)
        dial(key, run: run)
    }

    // MARK: Connections

    private func dial(_ key: String, run: Int) {
        guard self.run == run, let configuration, let target = targets[key], dialing[key] == nil else { return }
        let connection = NWConnection(to: target.endpoint, using: Self.parameters(teamCode: configuration.teamCode))
        dialing[key] = adopt(connection, target: (key, target), run: run)
    }

    @discardableResult
    private func adopt(_ connection: NWConnection, target: (key: String, value: Target)?, run: Int) -> TeamConnectionID? {
        guard self.run == run else {
            connection.cancel()
            return nil
        }
        let id = TeamConnectionID()
        connections[id] = connection
        connection.stateUpdateHandler = { [weak self] state in
            guard let self, self.run == run, self.connections[id] != nil else { return }
            switch state {
            case .ready:
                self.opened.insert(id)
                self.emit(.opened(id, isDialed: target != nil, address: target?.value.address))
                self.receive(id, connection)
            case .waiting(let error), .failed(let error):
                // `.waiting` is a dialed station not answering: drop it and
                // dial afresh. A TLS error is a wrong code — nothing else in
                // the handshake can differ between two copies of this app.
                if case .tls = error {
                    if target?.value.isOnce != true { self.emit(.codeRefused(name: target?.value.name)) }
                } else if let target, !target.value.isOnce, let address = target.value.address, !self.opened.contains(id) {
                    self.emit(.unanswered(address: address))
                }
                self.finish(id, redial: target?.key, run: run)
            case .cancelled:
                self.finish(id, redial: target?.key, run: run)
            default: break
            }
        }
        connection.start(queue: queue)
        if let target {
            queue.asyncAfter(deadline: .now() + Self.handshakeLimit) { [weak self] in
                guard let self, self.run == run, self.connections[id] != nil, !self.opened.contains(id) else { return }
                if !target.value.isOnce { self.emit(.codeRefused(name: target.value.name)) }
                self.finish(id, redial: target.key, run: run)
            }
        }
        return id
    }

    private func receive(_ id: TeamConnectionID, _ connection: NWConnection) {
        connection.receive(minimumIncompleteLength: 1, maximumLength: 256 * 1024) { [weak self] data, _, isComplete, error in
            guard let self, self.connections[id] != nil else { return }
            if let data, !data.isEmpty { self.emit(.received(id, data)) }
            if isComplete || error != nil {
                connection.cancel()
            } else {
                self.receive(id, connection)
            }
        }
    }

    private func finish(_ id: TeamConnectionID, redial key: String?, run: Int) {
        guard let connection = connections.removeValue(forKey: id) else { return }
        connection.stateUpdateHandler = nil
        connection.cancel()
        if opened.remove(id) != nil { emit(.closed(id)) }
        if let key { redial(key, after: Self.retryDelay, replacing: id, run: run) }
    }

    private func redial(_ key: String, after delay: TimeInterval, replacing id: TeamConnectionID, run: Int) {
        if targets[key]?.isOnce == true, dialing[key] == id {
            targets[key] = nil
            dialing[key] = nil
            return
        }
        queue.asyncAfter(deadline: .now() + delay) { [weak self] in
            guard let self, self.run == run, self.dialing[key] == id else { return }
            self.dialing[key] = nil
            self.dial(key, run: run)
        }
    }

    func send(_ data: Data, to id: TeamConnectionID) {
        queue.async { [self] in
            guard let connection = connections[id] else { return }
            connection.send(content: data, completion: .contentProcessed { error in
                if error != nil { connection.cancel() }
            })
        }
    }

    func close(_ id: TeamConnectionID, isDuplicate: Bool) {
        queue.async { [self] in
            guard let connection = connections.removeValue(forKey: id) else { return }
            opened.remove(id)
            connection.stateUpdateHandler = nil
            connection.cancel()
            guard let key = dialing.first(where: { $0.value == id })?.key else { return }
            redial(key, after: isDuplicate ? Self.duplicateRetryDelay : Self.retryDelay, replacing: id, run: run)
        }
    }

    // MARK: Words

    private static func advice(_ error: NWError) -> String {
        if case .dns(let code) = error, code == DNSServiceErrorType(kDNSServiceErr_PolicyDenied) {
            // As System Settings lists it, whatever this build is called.
            let key = "CFBundleDisplayName"
            let name = (Bundle.main.localizedInfoDictionary?[key] ?? Bundle.main.infoDictionary?[key]) as? String
            return "macOS is blocking the local network. Allow \(name ?? "this app") in System Settings → Privacy & Security → Local Network."
        }
        return "Waiting for the network: \(error.localizedDescription)"
    }
}
