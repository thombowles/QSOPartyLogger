import Foundation

// The radio link: WSJT-X using this app as its radio, through DX Lab
// Commander's protocol on a loopback TCP port (design 2026-12-06, "The radio
// link" and "Keying"). Queries are answered from `RadioController`; commands
// are relayed to it; the key is relayed through `setRelayedTransmit`.
//
// The key (Article 11, amended 2026-12-06) is taken only on `CmdTX` from the
// one connected client, while WSJT-X's heartbeat is arriving, on a radio the
// app can key over CAT. It is let go, without being asked, when: the client
// drops, a second connection appears, or the client sends bytes that are not
// Commander's (the connection is then dropped); heartbeats stop; WSJT-X says it is
// closing; `haltTransmit()` (Esc); `stop()`; a config change restarts the
// link. The radio's own disconnect, the operator's Esc and any message the
// operator sends end it inside `RadioController`, which is why "is it
// transmitting" is answered from what the radio holds, never from a flag here.
//
// Nothing radio-specific: no model, maker or radio id (Article 10).

extension DigitalLink {

    nonisolated static let noRadioNote = "The radio is not connected to the app"
    nonisolated static let cannotKeyNote = "This radio cannot be keyed from the app — set WSJT-X's PTT to VOX"
    nonisolated static let splitNote =
        "WSJT-X asked for rig split, which the app does not do — set its Split to “Fake It” or “None”"
    nonisolated static let noHeartbeatNote = "Not keyed: no heartbeat is arriving over UDP"
    nonisolated static let secondClientNote = "Not keyed: a second connection reached the radio-link port"
    nonisolated static let strayClientNote =
        "Dropped a radio-link connection that did not speak DX Lab Commander's protocol"
    /// The notes a key that then goes through makes stale.
    nonisolated static let notKeyedNotes: Set<String> = [noRadioNote, cannotKeyNote, noHeartbeatNote, secondClientNote]

    /// The modes WSJT-X's Commander client writes; anything else is never
    /// handed to the radio.
    nonisolated static let commanderModesIn: Set<String> = [
        "USB", "LSB", "CW", "CW-R", "AM", "FM", "RTTY", "RTTY-R", "DATA-U", "DATA-L",
    ]

    /// A frequency WSJT-X could mean, in hertz; anything else goes nowhere.
    nonisolated static let commandableHz = 1...10_000_000_000

    // MARK: The listener

    func openRadioLink(_ port: Int, session: UUID) {
        guard let tcpPort = Self.port(port) else {
            radioNote = "\(port) is not a port number. Change the radio-link port in Setup."
            return
        }
        let server: any TCPServing
        do {
            server = try makeTCP(tcpPort)
        } catch {
            radioNote = Self.portFailure(error, port: tcpPort, setting: "radio-link port")
            return
        }
        tcp = server
        server.onClientConnected = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.session == session else { return }
                self.clientDidConnect()
            }
        }
        server.onReceive = { [weak self] data in
            Task { @MainActor [weak self] in
                guard let self, self.session == session else { return }
                self.clientDidSend(data)
            }
        }
        server.onClientDisconnected = { [weak self] in
            Task { @MainActor [weak self] in
                guard let self, self.session == session else { return }
                self.clientDidDisconnect()
            }
        }
    }

    /// Closes the server. `TCPServer.close()` reports no disconnect, so the
    /// key is let go here rather than in the drop handler.
    func closeRadioLink() {
        releaseKey()
        tcp?.onClientConnected = nil
        tcp?.onReceive = nil
        tcp?.onClientDisconnected = nil
        tcp?.close()
        tcp = nil
        forgetClient()
    }

    private func forgetClient() {
        hasClient = false
        clientIsAmbiguous = false
        commander = CommanderParser()
        radioPath = .ownConnection
    }

    private func clientDidConnect() {
        if hasClient {
            // The real server closes a second connection unreported, so this
            // is the two views disagreeing: let go, and key nothing until a
            // clean reconnect.
            releaseKey()
            clientIsAmbiguous = true
            commander = CommanderParser()
            return
        }
        hasClient = true
        clientIsAmbiguous = false
        commander = CommanderParser()
        radioNote = nil
        radioPath = .throughApp
    }

    /// Tolerates a repeated or spurious drop: unkeying with nothing held
    /// sends nothing.
    private func clientDidDisconnect() {
        releaseKey()
        guard hasClient else { return }
        forgetClient()
    }

    private func clientDidSend(_ data: Data) {
        guard hasClient else { return }
        let requests = commander.feed(data)
        // Bytes WSJT-X never writes — a web page's HTTP request aimed at this
        // port, say — end the connection, and nothing in that read is acted
        // on (ruling R13).
        if commander.violated { return dropStrayClient() }
        for request in requests {
            // A request may end the session (nothing does today), so re-check.
            guard hasClient else { return }
            handle(request)
        }
    }

    /// As any client drop: the key let go, the client forgotten. Then the
    /// server closes the connection; its report of the drop finds no client.
    private func dropStrayClient() {
        releaseKey()
        forgetClient()
        radioNote = Self.strayClientNote
        tcp?.dropClient()
    }

    // MARK: Requests

    private func handle(_ request: CommanderRequest) {
        switch request {
        case .getFrequency:
            if let hz = answerableFrequency() { tcp?.send(CommanderReply.frequency(hz: hz)) }
        case .getTXFrequency:
            if let hz = answerableFrequency() { tcp?.send(CommanderReply.txFrequency(hz: hz)) }
        case .getSplit:
            tcp?.send(CommanderReply.split(false))
        case .getMode:
            guard radio.isConnected else { return noteNoRadio() }
            tcp?.send(CommanderReply.mode(CommanderMode.commanderMode(forRadio: radio.radioState?.rawMode)))
        case .getTX:
            tcp?.send(CommanderReply.tx(radio.relayedTransmitLabel != nil))
        case .setFrequency(let hz):
            setRadioFrequency(hz)
        case .setFrequencyAndMode(let hz, let mode):
            setRadioFrequency(hz)
            setRadioMode(mode)
        case .setMode(let mode):
            setRadioMode(mode)
        case .transmit(true):
            keyIfAllowed()
        case .transmit(false):
            releaseKey()
        case .split:
            radioNote = Self.splitNote
        case .unknown:
            break
        }
    }

    /// The frequency to answer, preferring one this link just commanded over
    /// the poll; nil (and no answer) with no radio — nothing is invented.
    private func answerableFrequency() -> Int? {
        guard let hz = radio.reckonedFrequencyHz(now: now()) else {
            noteNoRadio()
            return nil
        }
        if radioNote == Self.noRadioNote { radioNote = nil }
        return hz
    }

    private func noteNoRadio() {
        radioNote = Self.noRadioNote
    }

    private func setRadioFrequency(_ hz: Int) {
        guard radio.isConnected else { return noteNoRadio() }
        guard Self.commandableHz.contains(hz) else { return }
        radio.setFrequency(kHz: Double(hz) / 1000)
    }

    private func setRadioMode(_ commanderMode: String) {
        guard radio.isConnected else { return noteNoRadio() }
        guard Self.commanderModesIn.contains(commanderMode) else { return }
        radio.setMode(rawMode: CommanderMode.radioMode(for: commanderMode))
    }

    // MARK: The key

    /// `CmdTX`: keyed only for the one client, while the program is heard,
    /// on a radio the app can key. Otherwise nothing, and the reason.
    private func keyIfAllowed() {
        guard hasClient, !clientIsAmbiguous else {
            radioNote = Self.secondClientNote
            return
        }
        // Heartbeats are the dead man's handle: with none arriving, nothing
        // would notice the program dying with the key down.
        guard phase == .linked else {
            radioNote = Self.noHeartbeatNote
            return
        }
        guard radio.isConnected else { return noteNoRadio() }
        guard radio.canRelayTransmit else {
            radioNote = Self.cannotKeyNote
            return
        }
        guard radio.setRelayedTransmit(true, label: Self.programName) else { return }
        // Keyed: a note that said the last request was not keyed is stale.
        // Notes about something else — the split, a dropped stray — stay.
        if let note = radioNote, Self.notKeyedNotes.contains(note) { radioNote = nil }
    }

    /// Unkey if the relay holds the key for this link. Sends nothing when it
    /// does not — so every trigger can call it freely.
    func releaseKey() {
        guard radio.relayedTransmitLabel == Self.programName else { return }
        radio.setRelayedTransmit(false, label: Self.programName)
    }
}
