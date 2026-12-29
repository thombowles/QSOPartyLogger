import Foundation

// The radio link: WSJT-X using this app as its radio, through DX Lab
// Commander's protocol on a loopback TCP port (design 2026-12-06, "The radio
// link" and "Keying"). Queries are answered from `RadioController`; commands
// are relayed to it; the key is relayed through `setRelayedTransmit`.
//
// The key (Article 11, amended 2026-12-06 and 2026-12-07) is taken only on
// `CmdTX` from the one connected client, while WSJT-X's heartbeat is
// arriving, on a radio the app can key for a linked program — over CAT, or
// by its driver's own key for one. It is let go, without being asked, when: the client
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
    /// For a radio whose driver has no key for a linked program. No radio in
    /// the registry is one (`testEveryRadioCanBeKeyedForALinkedProgram`), so
    /// this is what a driver still being written shows. It does not send
    /// WSJT-X to its own radio connection: the link exists so the radio
    /// needs only one.
    nonisolated static let cannotKeyNote = "This radio cannot be keyed from the app — set WSJT-X's PTT to VOX "
        + "if the radio keys on audio"
    nonisolated static let splitNote =
        "WSJT-X asked for rig split, which the app does not do — set its Split to “Fake It” or “None”"
    nonisolated static let noHeartbeatNote = "Not keyed: no heartbeat is arriving over UDP"
    nonisolated static let secondClientNote = "Not keyed: a second connection reached the radio-link port"
    nonisolated static let strayClientNote =
        "Dropped a radio-link connection that did not speak DX Lab Commander's protocol"
    /// The notes a key that then goes through makes stale.
    nonisolated static let notKeyedNotes: Set<String> = [noRadioNote, cannotKeyNote, noHeartbeatNote, secondClientNote,
                                                    sameSliceNote]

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
            Self.digitalLog.notice("radio-link port \(port, privacy: .public) is not a port number; radio link not opened")
            return
        }
        let server: any TCPServing
        do {
            server = try makeTCP(tcpPort)
        } catch {
            radioNote = Self.portFailure(error, port: tcpPort, setting: "radio-link port")
            Self.digitalLog.notice("radio-link port \(tcpPort, privacy: .public) could not be opened: \(error.localizedDescription, privacy: .public)")
            return
        }
        tcp = server
        radio.onRelayedTransmitLost = { [weak self] reason in
            guard let self, self.session == session else { return }
            self.keyWasLost(reason)
        }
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
        releaseKey(cause: "link closed")
        if tcp != nil { radio.onRelayedTransmitLost = nil }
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
        lastAnsweredHz = nil
        lastAnsweredMode = nil
    }

    private func clientDidConnect() {
        if hasClient {
            // The real server closes a second connection unreported, so this
            // is the two views disagreeing: let go, and key nothing until a
            // clean reconnect.
            releaseKey(cause: "second connection")
            clientIsAmbiguous = true
            commander = CommanderParser()
            Self.digitalLog.notice("radio-link: a second connection was reported while one is held; the key is let go and nothing is keyed until a clean reconnect")
            return
        }
        hasClient = true
        clientIsAmbiguous = false
        commander = CommanderParser()
        radioNote = nil
        radioPath = .throughApp
        Self.digitalLog.notice("radio-link: client connected")
    }

    /// Tolerates a repeated or spurious drop: unkeying with nothing held
    /// sends nothing.
    private func clientDidDisconnect() {
        releaseKey(cause: "client dropped")
        guard hasClient else { return }
        forgetClient()
        Self.digitalLog.notice("radio-link: client dropped")
    }

    private func clientDidSend(_ data: Data) {
        guard hasClient else { return }
        let requests = commander.feed(data)
        // Bytes WSJT-X never writes — a web page's HTTP request aimed at this
        // port, say — end the connection, and nothing in that read is acted
        // on (ruling R13).
        if commander.violated { return dropStrayClient(offending: data) }
        for request in requests {
            // A request may end the session (nothing does today), so re-check.
            guard hasClient else { return }
            handle(request)
        }
    }

    /// As any client drop: the key let go, the client forgotten. Then the
    /// server closes the connection; its report of the drop finds no client.
    /// `offending` is for the log only: its first bytes are shown as hex.
    private func dropStrayClient(offending: Data = Data()) {
        releaseKey(cause: "protocol violation")
        forgetClient()
        radioNote = Self.strayClientNote
        tcp?.dropClient()
        let hex = offending.prefix(16).map { String(format: "%02X", $0) }.joined(separator: " ")
        Self.digitalLog.notice("radio-link: protocol violation, client dropped; first bytes \(hex, privacy: .public)")
    }

    // MARK: Requests

    private func handle(_ request: CommanderRequest) {
        switch request {
        case .getFrequency:
            Self.digitalLog.debug("radio-link: CmdGetFreq")
            guard let hz = answerableFrequency() else { return refuseForNoRadio("CmdGetFreq") }
            if hz != lastAnsweredHz {
                // The poll itself stays at debug; what it is told is logged
                // each time it changes, so a bench log shows what WSJT-X saw.
                lastAnsweredHz = hz
                Self.digitalLog.notice("radio-link: frequency now answered as \(hz, privacy: .public) Hz")
            }
            tcp?.send(CommanderReply.frequency(hz: hz))
        case .getTXFrequency:
            Self.digitalLog.debug("radio-link: CmdGetTXFreq")
            guard let hz = answerableFrequency() else { return refuseForNoRadio("CmdGetTXFreq") }
            tcp?.send(CommanderReply.txFrequency(hz: hz))
        case .getSplit:
            Self.digitalLog.debug("radio-link: CmdSendSplit")
            tcp?.send(CommanderReply.split(false))
        case .getMode:
            Self.digitalLog.debug("radio-link: CmdSendMode")
            guard radio.isConnected else { return refuseForNoRadio("CmdSendMode") }
            let mode = CommanderMode.commanderMode(forRadio: radio.radioState?.rawMode)
            if mode != lastAnsweredMode {
                lastAnsweredMode = mode
                Self.digitalLog.notice("radio-link: mode now answered as \(mode, privacy: .public)")
            }
            tcp?.send(CommanderReply.mode(mode))
        case .getTX:
            Self.digitalLog.debug("radio-link: CmdSendTx")
            tcp?.send(CommanderReply.tx(radio.relayedTransmitLabel != nil))
        case .setFrequency(let hz):
            Self.digitalLog.notice("radio-link: CmdSetFreq \(hz, privacy: .public) Hz")
            setRadioFrequency(hz)
        case .setFrequencyAndMode(let hz, let mode):
            Self.digitalLog.notice("radio-link: CmdSetFreqMode \(hz, privacy: .public) Hz, mode \(mode, privacy: .public)")
            setRadioFrequency(hz)
            setRadioMode(mode)
        case .setMode(let mode):
            Self.digitalLog.notice("radio-link: CmdSetMode \(mode, privacy: .public)")
            setRadioMode(mode)
        case .transmit(true):
            Self.digitalLog.notice("radio-link: CmdTX")
            keyIfAllowed()
        case .transmit(false):
            Self.digitalLog.notice("radio-link: CmdRX")
            releaseKey(cause: "CmdRX")
        case .split:
            Self.digitalLog.notice("radio-link: split requested; the app does not do split")
            radioNote = Self.splitNote
        case .splitOff:
            // WSJT-X writes this with every mode change when its Split is
            // None or Fake It. The app never has split on, so there is
            // nothing to do — and a note that said split was asked for is
            // answered by it.
            Self.digitalLog.debug("radio-link: CmdSplit off")
            if radioNote == Self.splitNote { radioNote = nil }
        case .unknown(let name):
            // CmdSetTXFreq and any other setter WSJT-X sends that the app does
            // not act on; the polling ones stay at debug.
            if name.hasPrefix("CmdSet") {
                Self.digitalLog.notice("radio-link: \(name, privacy: .public) not acted on")
            } else {
                Self.digitalLog.debug("radio-link: \(name, privacy: .public) not acted on")
            }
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

    /// A query that has no answer because the app has no radio. WSJT-X's
    /// Commander client waits 30 s, four times, for each reply
    /// (`command_with_reply`, DXLabSuiteCommanderTransceiver.cpp 417–440), so
    /// saying nothing is a Test CAT that looks dead for two minutes (bench,
    /// 2026-12-06). Closing the connection makes WSJT-X report at once, and
    /// still invents nothing (ruling R18). As any client drop: the key let
    /// go, the client forgotten; WSJT-X's next connection starts clean.
    private func refuseForNoRadio(_ query: String) {
        releaseKey(cause: "no radio")
        forgetClient()
        radioNote = Self.noRadioNote
        tcp?.dropClient()
        Self.digitalLog.notice("radio-link: \(query, privacy: .public) refused: \(Self.noRadioNote, privacy: .public); client dropped so WSJT-X reports it at once")
    }

    /// The radio would not key for WSJT-X, or left transmit under it — the
    /// driver's own report, on a radio whose driver makes one. WSJT-X asks
    /// whether the radio is transmitting only in the second after `CmdTX`,
    /// so answering `OFF` from here on would tell it nothing: it would send
    /// the rest of its transmission into a radio in receive. Closing the
    /// connection makes it stop and say so at once, as for a query with no
    /// radio (ruling R18). The key is already gone; the reason is the note.
    private func keyWasLost(_ reason: String) {
        Self.digitalLog.notice("radio-link: the key held for \(Self.programName, privacy: .public) was lost: \(reason, privacy: .public)")
        guard hasClient else { return }
        forgetClient()
        radioNote = reason
        tcp?.dropClient()
        Self.digitalLog.notice("radio-link: client dropped so WSJT-X stops and reports it at once")
    }

    private func setRadioFrequency(_ hz: Int) {
        guard radio.isConnected else {
            Self.digitalLog.notice("radio-link: frequency \(hz, privacy: .public) Hz not set: \(Self.noRadioNote, privacy: .public)")
            return noteNoRadio()
        }
        guard Self.commandableHz.contains(hz) else {
            Self.digitalLog.notice("radio-link: frequency \(hz, privacy: .public) Hz not set: out of range")
            return
        }
        radio.setFrequency(kHz: Double(hz) / 1000)
        Self.digitalLog.notice("radio-link: radio frequency set to \(hz, privacy: .public) Hz")
    }

    private func setRadioMode(_ commanderMode: String) {
        guard radio.isConnected else {
            Self.digitalLog.notice("radio-link: mode \(commanderMode, privacy: .public) not set: \(Self.noRadioNote, privacy: .public)")
            return noteNoRadio()
        }
        guard Self.commanderModesIn.contains(commanderMode) else {
            Self.digitalLog.notice("radio-link: mode \(commanderMode, privacy: .public) not set: not a mode the link hands the radio")
            return
        }
        radio.setMode(rawMode: CommanderMode.radioMode(for: commanderMode))
        Self.digitalLog.notice("radio-link: radio mode set to \(commanderMode, privacy: .public)")
    }

    // MARK: The key

    /// `CmdTX`: keyed only for the one client, while the program is heard,
    /// on a radio the app can key. Otherwise nothing, and the reason.
    private func keyIfAllowed() {
        guard hasClient, !clientIsAmbiguous else {
            radioNote = Self.secondClientNote
            Self.digitalLog.notice("radio-link: key refused: \(Self.secondClientNote, privacy: .public)")
            return
        }
        // Heartbeats are the dead man's handle: with none arriving, nothing
        // would notice the program dying with the key down.
        guard keyedInstanceIsHeard else {
            radioNote = Self.noHeartbeatNote
            Self.digitalLog.notice("radio-link: key refused: \(Self.noHeartbeatNote, privacy: .public)")
            return
        }
        guard radio.isConnected else {
            Self.digitalLog.notice("radio-link: key refused: \(Self.noRadioNote, privacy: .public)")
            return noteNoRadio()
        }
        guard radio.canRelayTransmit else {
            radioNote = Self.cannotKeyNote
            Self.digitalLog.notice("radio-link: key refused: \(Self.cannotKeyNote, privacy: .public)")
            return
        }
        // The app's radio follows the slice picked in the SDR program. Where
        // another WSJT-X is listening is not where this one means to transmit.
        if let hz = radio.reckonedFrequencyHz(now: now()), anotherIsOn(hz) {
            radioNote = Self.sameSliceNote
            Self.digitalLog.notice("radio-link: key refused: the radio is at \(hz, privacy: .public) Hz, where another WSJT-X is")
            return
        }
        guard radio.setRelayedTransmit(true, label: Self.programName) else {
            Self.digitalLog.notice("radio-link: key refused: the radio would not key")
            return
        }
        Self.digitalLog.notice("radio-link: keyed for \(Self.programName, privacy: .public)")
        // Keyed: a note that said the last request was not keyed is stale.
        // Notes about something else — the split, a dropped stray — stay.
        if let note = radioNote, Self.notKeyedNotes.contains(note) { radioNote = nil }
    }

    /// Unkey if the relay holds the key for this link. Sends nothing when it
    /// does not — so every trigger can call it freely.
    /// `cause` is for the log only: why the key is being let go.
    func releaseKey(cause: String = "not given") {
        guard radio.relayedTransmitLabel == Self.programName else { return }
        radio.setRelayedTransmit(false, label: Self.programName)
        Self.digitalLog.notice("radio-link: unkeyed: \(cause, privacy: .public)")
    }
}
