import SwiftUI

/// The Team popover (⌥⌘N). Before sharing it is one form with one button:
/// who you are, the team code, share. After, it is the code to give the next
/// Mac and what every station is doing. It stays open from one to the other.
struct TeamPane: View {
    let document: LogDocument
    let link: TeamLink
    /// Turn sharing on or off for this window's log; returns why it could not.
    let setSharing: (Bool) -> String?
    let signOn: (String?) -> Void
    /// Take a teammate's Contest Setup into this log, while it is empty.
    let adopt: (TeamSetup) -> Void
    @State private var settings = AppSettings.shared
    @State private var refusal: String?
    @State private var operatorCall = ""
    @State private var code = ""
    @State private var showsAddress = false
    @State private var justCopied = false
    /// Looked up when the pane opens: the catalogue reads files.
    @State private var hasTransmitterColumn = false
    @FocusState private var focus: Field?

    private enum Field { case call, code }

    private var isSharing: Bool { link.isSharing(document) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Team Log").font(.headline)
            if isSharing { code(toGive: settings.teamCode) } else { introduction }
            if let line = refusal ?? pausedLine { warning(line) }
            form
            address
            if isSharing {
                Divider()
                stations
            }
            HStack {
                Spacer()
                if isSharing {
                    Button("Stop Sharing") { refusal = setSharing(false) }
                        .help("This log stays as it is. It can rejoin, and then catches up")
                } else {
                    Button("Share This Log", action: share)
                        .keyboardShortcut(.defaultAction)
                }
            }
        }
        .padding(14)
        .frame(width: 400)
        .onAppear {
            operatorCall = document.operatorOnDuty ?? ""
            code = settings.teamCode
            showsAddress = !settings.teamOtherAddress.isEmpty
            focus = operatorCall.isEmpty ? .call : .code
        }
        .onChange(of: document.log.partyID, initial: true) {
            hasTransmitterColumn = ContestCatalog.contest(id: document.log.partyID)?.cabrillo.transmitterColumn == true
        }
        .onChange(of: soleSetup, initial: true) { if let soleSetup { adopt(soleSetup) } }
    }

    // MARK: Before sharing

    private var introduction: some View {
        Text("Every Mac on the team keeps the whole log. What is logged, edited or deleted on one "
             + "appears on the others, and one that loses the network catches up when it returns.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A log shared when it was last open, and not rejoined by itself.
    private var pausedLine: String? {
        guard !isSharing, link.isTaken(from: document) || document.teamLedger?.isShared == true else { return nil }
        return link.isTaken(from: document)
            ? "Another log is shared now. Sharing this one stops that."
            : "This log was shared before. Share it again to rejoin the team."
    }

    /// Everything in the form at once: sign on, take the code, share.
    private func share() {
        guard takeOperator() else { return }
        let invitation = TeamInvitation.parse(code)
        settings.teamCode = invitation.code
        if let address = invitation.address {
            settings.teamOtherAddress = address
            showsAddress = true
        }
        code = invitation.code
        refusal = setSharing(true)
    }

    /// Sign on whoever is typed, or off if the field was emptied. False, and
    /// says so, when what is typed is no callsign.
    @discardableResult
    private func takeOperator() -> Bool {
        refusal = nil
        let typed = operatorCall.trimmingCharacters(in: .whitespaces)
        let call = OperatorSignOn.call(from: typed)
        guard typed.isEmpty || call != nil else {
            refusal = "“\(typed)” does not look like a callsign."
            focus = .call
            return false
        }
        operatorCall = call ?? ""
        if call != document.operatorOnDuty { signOn(call) }
        return true
    }

    // MARK: The form

    private var form: some View {
        Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 8) {
            GridRow {
                Text("Operator")
                uppercasingTextField("", text: $operatorCall, prompt: Text("Your callsign"))
                    .textFieldStyle(.roundedBorder)
                    .font(.body.monospaced())
                    .focused($focus, equals: .call)
                    .onSubmit { if isSharing { takeOperator() } else { share() } }
                    .help("Credited with what is logged on this Mac. The station's callsign stays the one on the air")
            }
            if !isSharing {
                GridRow {
                    Text("Team code")
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            uppercasingTextField("", text: $code, prompt: Text("Code or invitation"))
                                .textFieldStyle(.roundedBorder)
                                .font(.body.monospaced())
                                .focused($focus, equals: .code)
                                .onSubmit(share)
                            Button("New Code") { code = TeamCode.make() }
                                .help("For the first Mac on the team. The others type it")
                        }
                        note("First Mac: make a new code. Every other Mac: type that one.")
                    }
                }
            }
            GridRow {
                Text("This Mac")
                CommittedField(prompt: "What the others call it", text: $settings.teamStationName)
            }
            if hasTransmitterColumn {
                GridRow {
                    Text("Transmitter")
                    VStack(alignment: .leading, spacing: 4) {
                        Picker("Transmitter", selection: $settings.teamTransmitter) {
                            Text("First").tag(0)
                            Text("Second").tag(1)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .frame(width: 160)
                        note("In this contest the log you submit says which of your two transmitters made "
                             + "each contact. Leave it on First unless this Mac is at the second one.")
                    }
                }
            }
        }
        .font(.callout)
    }

    private var address: some View {
        DisclosureGroup("On Tailscale, or stations not showing up?", isExpanded: $showsAddress) {
            VStack(alignment: .leading, spacing: 6) {
                note("Macs find each other by themselves only on one local network. Tailscale, other VPNs "
                     + "and some guest Wi-Fi do not carry that. Type the address or Tailscale name of one "
                     + "Mac that is sharing, and it introduces the rest.")
                CommittedField(prompt: "100.101.102.103", text: $settings.teamOtherAddress)
            }
            .padding(.top, 4)
        }
        .font(.callout)
    }

    private func note(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    private func warning(_ text: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.orange)
            .fixedSize(horizontal: false, vertical: true)
    }

    // MARK: While sharing

    private func code(toGive code: String) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text(TeamCode.display(code))
                    .font(.title2.weight(.semibold).monospaced())
                    .textSelection(.enabled)
                Spacer()
                Button(justCopied ? "Copied" : "Copy Invitation", systemImage: "doc.on.doc") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(link.invitation, forType: .string)
                    justCopied = true
                }
                .keyboardShortcut("c", modifiers: [.command, .option])
                .help("The code with this Mac's address, to send and paste as the team code (⌥⌘C)")
            }
            note("On the next Mac press ⌥⌘N and type this code."
                 + (link.ownAddresses.first.map { " The invitation adds this Mac's address, \($0), for one that "
                     + "cannot find it: paste it as the code." } ?? ""))
        }
    }

    /// What teammates offer a log nobody has set up yet. With one entry on
    /// the air there is nothing to ask: joining is what this Mac came for.
    private var soleSetup: TeamSetup? {
        guard isSharing, !document.log.setupCompleted, document.log.qsos.isEmpty else { return nil }
        guard let setup = TeamSetup.agreed(link.peers.compactMap(\.setup)),
              ContestCatalog.contest(id: setup.contestID) != nil else { return nil }
        return setup
    }

    @ViewBuilder
    private var stations: some View {
        if let trouble = link.trouble { warning(trouble) }
        ForEach(link.otherCodes.keys.sorted(), id: \.self) { name in
            warning(name.isEmpty ? "A station tried to join with a different team code."
                    : "\(name) could not be joined. Check that its team code is the same.")
        }
        if link.peers.isEmpty {
            ForEach(link.unanswered.keys.sorted(), id: \.self) { address in
                warning("Nothing answers at \(address). Check the address, and that its log is being shared.")
            }
            note("Looking for other stations… \(document.log.qsos.count) contacts here.")
        }
        ForEach(link.peers) { peer in
            TeamPeerRow(peer: peer, forget: { link.forget(peer) })
            if peer.problem != nil, document.log.qsos.isEmpty, let setup = peer.setup {
                if ContestCatalog.contest(id: setup.contestID) != nil {
                    Button("Join as \(setup.station.callsign), with \(peer.name)’s Contest Setup") { adopt(setup) }
                        .padding(.leading, 22)
                } else {
                    warning("This Mac does not have the rules for that contest.")
                        .padding(.leading, 22)
                }
            }
        }
    }
}

/// A field whose value is taken on Return or on leaving it, not per letter:
/// each change of these restarts the link.
private struct CommittedField: View {
    let prompt: String
    @Binding var text: String
    @State private var draft = ""
    @FocusState private var isFocused: Bool

    var body: some View {
        TextField(prompt, text: $draft)
            .textFieldStyle(.roundedBorder)
            .focused($isFocused)
            .onAppear { draft = text }
            .onChange(of: text) { draft = text }
            .onSubmit(commit)
            .onChange(of: isFocused) { if !isFocused { commit() } }
            .onDisappear(perform: commit)
    }

    private func commit() {
        if draft != text { text = draft }
    }
}
