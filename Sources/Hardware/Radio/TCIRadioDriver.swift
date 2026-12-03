import Foundation

/// A radio reached through a TCI server — the Transceiver Control Interface
/// an SDR program offers other programs on a WebSocket. The server this was
/// written for is AetherSDR's, which is how a FlexRadio connected over
/// SmartLink is reached at all: the radio's own network API does not cross
/// SmartLink, the SDR program's TCI port does not care how the radio is
/// reached.
///
/// Sources (Article 12), both banked or cited in `docs/research/tci_sources.md`:
///   - *TCI Protocol 2.1*, Expert Electronics, September 2026
///     (github.com/ExpertSDR3/TCI at commit 6cbccdd7) — the command grammar.
///   - AetherSDR's own server, `src/core/TciProtocol.cpp` and `TciServer.cpp`
///     at commit 0bd3a8f373 (release 26.12.1) — where it differs from the
///     document, and `active_slice`, which is its own extension.
///
/// How it works:
///   - `start` writes the WebSocket upgrade request and nothing else. Nothing
///     is sent, asked or keyed until the server has switched protocols.
///   - The server then speaks first: its whole state, unasked, ending in
///     `ready;`, and every change after that as it happens. There is no
///     polling for frequency, mode or transmit.
///   - The one thing asked for is the CW speed. The document says a server
///     sends it "on connection and on every change"; AetherSDR at this commit
///     does neither but answers a read, so the driver reads once after
///     `ready;` and once a second after that — and still takes a push from a
///     server that sends one.
///   - The receiver followed is the one AetherSDR says has focus
///     (`active_slice:<trx>,<letter>;`), as the direct driver follows the
///     active slice; a server that never says is followed on receiver 0.
///     Always channel 0 — VFO A.
///   - CW goes to the server's own macro keyer (`cw_macros`). There is no key
///     line to assert over a WebSocket, so this is an `InternalKeyerDriver`
///     (Article 11).
final class TCIRadioDriver: InternalKeyerDriver, @unchecked Sendable {

    static let defaultPort: UInt16 = 50001
    /// The server is a program, and normally one on this Mac.
    static let defaultHost = "localhost"
    /// What a link that opens and then says nothing usually means here: the
    /// port is some other program's, or the server is switched off.
    static let notAnsweringHint = "This radio is reached through a TCI server: check that the server is turned on "
        + "in the SDR program (in AetherSDR, the TCI applet's Enabled button) and that the port matches."

    /// No server has more receivers than this; a number beyond it is not a
    /// receiver, and is not given a place in the table.
    static let maxReceivers = 64

    var onStateChange: (@Sendable (RadioState) -> Void)?
    var onKeyerSpeedChange: (@Sendable (Int) -> Void)?

    // MARK: Injected in tests

    var makeHandshakeKey: () -> String = { TCIWebSocket.randomKey() }
    var makeMaskKey: () -> [UInt8] = { TCIWebSocket.randomMask() }
    var now: () -> Date = { Date() }
    /// How often the CW speed is read once the server is ready.
    var speedReadInterval: TimeInterval = 1
    /// How long after the app's own speed set a reported speed is ignored.
    /// AetherSDR applies a set on its next event-loop turn, so a read that
    /// crosses it comes back with the old number — which would otherwise put
    /// the app straight back on the speed it just left.
    var speedEchoGuard: TimeInterval = 1

    // MARK: State (all under `lock`)

    private enum Link: Equatable {
        /// Not started, stopped, refused, closed by the server, or failed.
        /// Nothing is written and nothing read is believed.
        case down
        /// The upgrade request is out; the reply is being collected.
        case upgrading(key: String)
        case up
    }

    private struct Receiver {
        var frequencyHz: Int?
        var rawMode: String?
        var transmitting = false
    }

    private let lock = NSLock()
    private var transport: (any SerialTransport)?
    private var link = Link.down
    private var handshake = Data()
    private var decoder = TCIWebSocket.Decoder()
    private var receivers: [Int: Receiver] = [:]
    /// The receiver the server last named in `active_slice`.
    private var focused: Int?
    /// The server's `modulations_list`, lower-cased. Empty until it arrives.
    private var offered: Set<String> = []
    private var lastPublished: RadioState?
    private var lastWPM: Int?
    private var lastSpeedSet: Date?
    private var speedTimer: (any DispatchSourceTimer)?
    private let timerQueue = DispatchQueue(label: "org.b5n.QSOPartyLogger.tcispeed")

    // MARK: Lifecycle

    func start(transport: any SerialTransport) {
        let key = makeHandshakeKey()
        lock.withLock {
            self.transport = transport
            link = .upgrading(key: key)
            handshake = Data()
            decoder = TCIWebSocket.Decoder()
        }
        transport.onReceive = { [weak self] data in
            self?.ingest(data)
        }
        let network = transport as? any NetworkTransport
        // The upgrade request, and only that (Article 11): no command, no
        // read, no stream until the server has answered and something asks.
        transport.write(TCIWebSocket.upgradeRequest(
            host: network?.hostName ?? Self.defaultHost,
            port: network?.port ?? Self.defaultPort,
            key: key
        ))
    }

    func stop() {
        closeLink()
        lock.withLock {
            transport = nil
            handshake = Data()
            decoder = TCIWebSocket.Decoder()
            receivers = [:]
            focused = nil
            offered = []
            lastPublished = nil
            lastWPM = nil
            lastSpeedSet = nil
        }
    }

    /// Takes the link down, saying so to the server if it was up. Safe to
    /// call in any state, any number of times.
    private func closeLink() {
        let open: (any SerialTransport)? = lock.withLock {
            speedTimer?.cancel()
            speedTimer = nil
            defer { link = .down }
            return link == .up ? transport : nil
        }
        open?.write(TCIWebSocket.frame(.close, payload: Data(), maskKey: makeMaskKey()))
    }

    // MARK: Sending

    /// The receiver commands are addressed to.
    var followedReceiver: Int { lock.withLock { focused ?? 0 } }

    /// One command, as one masked text frame. Dropped unless the server has
    /// switched protocols and the link is still up.
    func sendCommand(_ text: String) {
        send(.text, Data(text.utf8))
    }

    private func send(_ opcode: TCIWebSocket.Opcode, _ payload: Data) {
        let open: (any SerialTransport)? = lock.withLock { link == .up ? transport : nil }
        open?.write(TCIWebSocket.frame(opcode, payload: payload, maskKey: makeMaskKey()))
    }

    // MARK: RadioDriver commands

    func setFrequency(hz: Int) {
        sendCommand(TCIProtocol.vfo(trx: followedReceiver, hz: hz))
    }

    func setMode(rawMode: String) {
        let (trx, frequency, offered): (Int, Int, Set<String>) = lock.withLock {
            let trx = focused ?? 0
            return (trx, receivers[trx]?.frequencyHz ?? 14_000_000, self.offered)
        }
        guard let name = TCIProtocol.tciName(forAppMode: rawMode, frequencyHz: frequency, offered: offered) else {
            return
        }
        sendCommand(TCIProtocol.modulation(trx: trx, name: name))
    }

    /// Both speeds, at once. The document keeps the macro speed and the
    /// paddle keyer's speed as two settings; AetherSDR maps both to the
    /// radio's one.
    func setKeyerSpeed(wpm: Int) {
        let clamped = min(50, max(8, wpm))
        let time = now()
        lock.withLock {
            lastWPM = clamped
            lastSpeedSet = time
        }
        sendCommand(TCIProtocol.macroSpeed(clamped))
        sendCommand(TCIProtocol.keyerSpeed(clamped))
    }

    func sendInternalKeyerText(_ text: String) {
        guard let command = TCIProtocol.cwMacro(trx: followedReceiver, text: text) else { return }
        sendCommand(command)
    }

    func stopInternalKeyer() {
        sendCommand(TCIProtocol.cwStop)
    }

    /// Asks the server its macro speed. The timer calls this; the answer
    /// arrives like any other command.
    func readSpeedNow() {
        sendCommand(TCIProtocol.readMacroSpeed)
    }

    // MARK: Receiving

    private func ingest(_ data: Data) {
        lock.lock()
        var frames = data
        switch link {
        case .down:
            lock.unlock()
            return
        case .upgrading(let key):
            handshake.append(data)
            switch TCIWebSocket.parseUpgradeResponse(handshake, key: key) {
            case nil:
                lock.unlock()
                return
            case .rejected:
                // Not a TCI server, or not our connection. Say nothing more:
                // the controller's validation reports a radio that connects
                // and never answers, with this radio's own hint.
                link = .down
                handshake = Data()
                lock.unlock()
                return
            case .accepted(let remainder):
                link = .up
                handshake = Data()
                // A TCI server speaks first, so its state can share a read
                // with the 101.
                frames = remainder
            }
        case .up:
            break
        }
        let messages = decoder.feed(frames)
        if decoder.failed {
            // A frame that cannot be valid: nothing after it can be trusted
            // to start where a frame starts.
            link = .down
            speedTimer?.cancel()
            speedTimer = nil
        }
        lock.unlock()

        for message in messages {
            handle(message)
        }
    }

    private func handle(_ message: TCIWebSocket.Message) {
        switch message {
        case .text(let text):
            for command in TCIProtocol.parse(text) {
                handle(command)
            }
        case .ping(let payload):
            // RFC 6455 §5.5.3: a pong carries the ping's own payload. The
            // server pings a client that has been quiet and drops one that
            // does not answer.
            send(.pong, payload)
        case .close:
            closeLink()
        case .binary, .pong:
            break
        }
    }

    private func handle(_ command: TCIProtocol.Command) {
        let args = command.args
        switch command.name {
        case "vfo":
            // Receiver, channel, Hz. Channel 1 is VFO B, which the app does
            // not follow.
            guard args.count >= 3, let trx = receiverNumber(args[0]), Int(args[1]) == 0,
                  let hz = Int(args[2]), hz > 0 else { return }
            update { $0[trx, default: Receiver()].frequencyHz = hz }
        case "modulation":
            guard args.count >= 2, let trx = receiverNumber(args[0]) else { return }
            update { $0[trx, default: Receiver()].rawMode = TCIProtocol.appRawMode(tciName: args[1]) }
        case "trx":
            guard args.count >= 2, let trx = receiverNumber(args[0]) else { return }
            update { $0[trx, default: Receiver()].transmitting = TCIProtocol.bool(args[1]) }
        case "active_slice":
            guard let first = args.first, let trx = receiverNumber(first) else { return }
            lock.lock()
            focused = trx
            let state = publishableStateLocked()
            lock.unlock()
            if let state { onStateChange?(state) }
        case "modulations_list":
            lock.withLock { offered = Set(args.map { $0.lowercased() }) }
        case "ready":
            // The initial state is complete. Now, and not before, ask the
            // one thing this server does not volunteer.
            readSpeedNow()
            startSpeedTimer()
        case "cw_macros_speed", "cw_keyer_speed":
            guard args.count == 1, let wpm = Int(args[0]), (1...60).contains(wpm) else { return }
            reportSpeed(wpm)
        default:
            break
        }
    }

    private func receiverNumber(_ text: String) -> Int? {
        guard let number = Int(text), (0..<Self.maxReceivers).contains(number) else { return nil }
        return number
    }

    /// Changes the receiver table and publishes if the app-facing state moved.
    private func update(_ mutate: (inout [Int: Receiver]) -> Void) {
        lock.lock()
        mutate(&receivers)
        let state = publishableStateLocked()
        lock.unlock()
        if let state { onStateChange?(state) }
    }

    /// The followed receiver as the app sees it; nil until it has both a
    /// frequency and a mode, and nil when nothing changed. Caller holds the lock.
    private func publishableStateLocked() -> RadioState? {
        guard let followed = receivers[focused ?? 0], let frequency = followed.frequencyHz,
              let mode = followed.rawMode else { return nil }
        let state = RadioState(
            frequencyHz: frequency,
            rawMode: mode,
            // One transmitter behind every receiver: whichever one the server
            // names, the radio is on the air.
            isTransmitting: receivers.values.contains { $0.transmitting }
        )
        guard state != lastPublished else { return nil }
        lastPublished = state
        return state
    }

    // MARK: Speed sync

    private func reportSpeed(_ wpm: Int) {
        let time = now()
        let changed: Bool = lock.withLock {
            if let set = lastSpeedSet {
                let elapsed = time.timeIntervalSince(set)
                // A clock that stepped backwards is not "inside the guard".
                if elapsed >= 0, elapsed < speedEchoGuard { return false }
            }
            guard wpm != lastWPM else { return false }
            lastWPM = wpm
            return true
        }
        if changed { onKeyerSpeedChange?(wpm) }
    }

    private func startSpeedTimer() {
        lock.lock()
        defer { lock.unlock() }
        // Created only while the link is up, and resumed where it is stored,
        // so a stop that lands in between leaves no timer running.
        guard link == .up else { return }
        speedTimer?.cancel()
        let timer = DispatchSource.makeTimerSource(queue: timerQueue)
        timer.schedule(deadline: .now() + speedReadInterval, repeating: speedReadInterval)
        timer.setEventHandler { [weak self] in
            self?.readSpeedNow()
        }
        speedTimer = timer
        timer.resume()
    }
}
