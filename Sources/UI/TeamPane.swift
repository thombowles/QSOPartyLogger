import SwiftUI

/// The Multi-Op Network popover (⌥⌘N). Before joining it is one form with one
/// button: the network code, join. After, it is the code to give the next Mac
/// and what every station is doing. It stays open from one to the other. Who
/// is operating can wait: only logging a contact needs it (Tom, 2026-12-25).
struct TeamPane: View {
    let document: LogDocument
    let link: TeamLink
    /// Put this window's log on the network or take it off; returns why it
    /// could not.
    let setSharing: (Bool) -> String?
    let signOn: (String?) -> Void
    /// Take a teammate's Contest Setup into this log, while it is empty.
    let adopt: (TeamSetup) -> Void
    @State private var settings = AppSettings.shared
    @State private var refusal: String?
    @State private var operatorCall = ""
    @State private var code = ""
    @State private var showsAddress = false
    /// The code here was made here: this Mac starts the network.
    @State private var madeCode: String?
    @State private var justCopied = false
    /// Looked up when the pane opens: the catalogue reads files.
    @State private var hasTransmitterColumn = false
    @FocusState private var focus: Field?

    private enum Field { case call, code }

    private var isSharing: Bool { link.isSharing(document) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Multi-Op Network").font(.headline)
            if isSharing { code(toGive: settings.teamCode) } else { introduction }
            if let line = refusal ?? pausedLine { warning(line) }
            form
            address
            n1mm
            if isSharing {
                Divider()
                stations
            }
            HStack {
                Spacer()
                if isSharing {
                    Button("Leave Network") { refusal = setSharing(false) }
                        .help("This log stays as it is. It can rejoin, and then catches up")
                } else {
                    Button(code == madeCode ? "Start Network" : "Join Network", action: share)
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
            focus = isSharing ? .call : .code
        }
        .onChange(of: document.log.partyID, initial: true) {
            hasTransmitterColumn = ContestCatalog.contest(id: document.log.partyID)?.cabrillo.transmitterColumn == true
        }
        .onChange(of: soleSetup, initial: true) { if let soleSetup { adopt(soleSetup) } }
    }

    // MARK: Before sharing

    private var introduction: some View {
        Text("Every station keeps the whole log. What is logged, edited or deleted at one appears at "
             + "the others, and one that loses the network catches up when it returns.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// A log shared when it was last open, and not rejoined by itself.
    private var pausedLine: String? {
        guard !isSharing, link.isTaken(from: document) || document.teamLedger?.isShared == true else { return nil }
        return link.isTaken(from: document)
            ? "Another open log is on the network now. Joining with this one takes that one off."
            : "This log was on the network before. Join again to catch up."
    }

    /// Everything in the form at once: sign on, take the code, share.
    private func share() {
        guard takeOperator() else { return }
        let invitation = TeamInvitation.parse(code)
        settings.teamCode = invitation.code
        if let address = invitation.address {
            settings.teamOtherAddress = TeamAddress.list(settings.teamOtherAddress, replacing: .max, with: address)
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
            if !isSharing {
                GridRow {
                    Text("Network code")
                    VStack(alignment: .leading, spacing: 4) {
                        HStack {
                            uppercasingTextField("", text: $code, prompt: Text("Code or invitation"))
                                .textFieldStyle(.roundedBorder)
                                .font(.body.monospaced())
                                .focused($focus, equals: .code)
                                .onSubmit(share)
                            Button("New Code") {
                                code = TeamCode.make()
                                madeCode = code
                            }
                            .help("For the first Mac on the network. The others type it")
                        }
                        note("First Mac: make a new code. Every other Mac: type that one.")
                    }
                }
            }
            GridRow {
                Text("This Mac")
                CommittedField(prompt: "What the others call it", text: $settings.teamStationName)
            }
            GridRow {
                Text("Operator")
                VStack(alignment: .leading, spacing: 4) {
                    uppercasingTextField("", text: $operatorCall, prompt: Text("Your callsign"))
                        .textFieldStyle(.roundedBorder)
                        .font(.body.monospaced())
                        .focused($focus, equals: .call)
                        .onSubmit { if isSharing { takeOperator() } else { share() } }
                        .help("Credited with what is logged on this Mac. The station's callsign stays the one on the air")
                    if document.operatorOnDuty == nil {
                        note(isSharing ? "Sign on before you log a contact here."
                             : "This can wait. Each contact names its operator, so logging one asks for it.")
                    }
                }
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
        DisclosureGroup("Connect by IP address", isExpanded: $showsAddress) {
            VStack(alignment: .leading, spacing: 6) {
                note("Stations on one local network find each other. Over Tailscale, another VPN or some "
                     + "guest Wi-Fi they cannot, so type addresses or Tailscale names here. One is enough "
                     + "while that station is up, because it introduces the rest. Add more in case it is not.")
                let typed = TeamAddress.list(settings.teamOtherAddress)
                ForEach(Array((typed + [""]).enumerated()), id: \.offset) { index, address in
                    HStack {
                        CommittedField(prompt: typed.isEmpty ? "100.101.102.103" : "Add another", text: Binding(
                            get: { address },
                            set: { settings.teamOtherAddress =
                                TeamAddress.list(settings.teamOtherAddress, replacing: index, with: $0) }))
                        if !address.isEmpty {
                            if isSharing { reach(address) }
                            Button("Remove \(address)", systemImage: "minus.circle") {
                                settings.teamOtherAddress =
                                    TeamAddress.list(settings.teamOtherAddress, replacing: index, with: "")
                            }
                            .labelStyle(.iconOnly)
                            .buttonStyle(.borderless)
                            .help("Remove this address. Clearing the field does it too")
                        }
                    }
                }
            }
            .padding(.top, 4)
        }
        .font(.callout)
    }

    /// Off unless somebody asks for it: N1MM's network is open to the whole
    /// local network, and most teams have no Windows station.
    private var n1mm: some View {
        VStack(alignment: .leading, spacing: 4) {
            Toggle("Include N1MM Logger+ stations", isOn: $settings.teamReachesN1MM)
                .toggleStyle(.checkbox)
                .keyboardShortcut("k", modifiers: [.command, .option])
                .help("Windows stations running N1MM Logger+ on this local network (⌥⌘K)")
            if settings.teamReachesN1MM {
                note("They must be on the same local network, in the same contest and with the same station "
                     + "callsign. N1MM has no network code: any N1MM station here can join. This Mac is "
                     + "\(N1MMStationName.make(settings.teamIdentity.stationName)) to them.")
                if isSharing {
                    if link.n1mm.isContestUnknown {
                        warning("This contest cannot be kept with N1MM stations: how N1MM sends it is not known. "
                                + "The Macs still share it with each other.")
                    }
                    if let trouble = link.n1mm.trouble { warning(trouble) }
                    let sent = TeamSetup(document.log).sentText
                    if !link.n1mm.stations.isEmpty, !sent.isEmpty {
                        note("N1MM never says which county, section or state it sends, so a different one there "
                             + "cannot be pointed out. Its contacts are kept here as sent with \(sent): set N1MM "
                             + "to send the same.")
                    }
                }
            }
        }
        .font(.callout)
    }

    /// Whether anything answers there.
    private func reach(_ address: String) -> some View {
        let (text, isPlain): (String, Bool) = switch link.reach(address) {
        case .station(let name): (name, true)
        case .thisMac: ("This Mac", false)
        case .silent: ("No answer", false)
        case .trying: ("Trying…", true)
        }
        return Text(text)
            .font(.caption)
            .foregroundStyle(isPlain ? Color.secondary : .orange)
            .lineLimit(1)
            .frame(width: 90, alignment: .leading)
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
                .help("The code with this Mac's address, to send and paste as the network code (⌥⌘C)")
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
            warning(name.isEmpty ? "A station tried to join with a different network code."
                    : "\(name) could not be joined. Check that its network code is the same.")
        }
        if link.stations.isEmpty {
            ForEach(link.unanswered.keys.sorted(), id: \.self) { address in
                warning("Nothing answers at \(address). Check the address, and that the Mac there has joined.")
            }
            note("Looking for other stations… \(document.log.qsos.count) contacts here.")
        }
        // A big station's list scrolls, so that the pane fits the screen.
        if link.stations.count > 6 {
            ScrollView { VStack(alignment: .leading, spacing: 8) { peerRows } }.frame(height: 260)
        } else {
            peerRows
        }
    }

    private var peerRows: some View {
        ForEach(link.stations) { peer in
            TeamPeerRow(peer: peer, forget: { link.forget(peer) })
            if peer.problem != nil || peer.difference != nil, document.log.qsos.isEmpty, let setup = peer.setup {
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
