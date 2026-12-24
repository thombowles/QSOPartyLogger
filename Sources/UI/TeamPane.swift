import SwiftUI

/// The Team toolbar popover (⌥⌘N): share this log with the team's other Macs,
/// the code they join by, and who is on the network with what they are doing.
struct TeamPane: View {
    let document: LogDocument
    let link: TeamLink
    /// Turn sharing on or off for this window's log; returns why it could not.
    let setSharing: (Bool) -> String?
    let changeOperator: () -> Void
    /// Take a teammate's Contest Setup into this log, while it is empty.
    let adopt: (TeamSetup) -> Void
    @State private var settings = AppSettings.shared
    @State private var refusal: String?

    private var isSharing: Bool { link.isSharing(document) }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Team Log")
                .font(.headline)
            Text("Every Mac on the team keeps the whole log. Contacts, edits and "
                 + "deletions made on one appear on the others, and a Mac that "
                 + "loses the network catches up when it returns.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            Toggle("Share this log with the team", isOn: Binding(
                get: { isSharing },
                set: { refusal = setSharing($0) }
            ))
            if let line = refusal ?? pausedLine {
                Text(line)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }

            Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 6) {
                GridRow {
                    Text("Team code")
                    HStack {
                        CommittedField(prompt: "Same on every Mac", text: $settings.teamCode)
                            .font(.body.monospaced())
                        Button("New Code") { settings.teamCode = TeamCode.make() }
                            // Everyone would have to type it again.
                            .disabled(isSharing)
                    }
                }
                GridRow {
                    Text("Station")
                    CommittedField(prompt: "This Mac", text: $settings.teamStationName)
                }
                GridRow {
                    Text("Operator")
                    OperatorBadge(call: document.operatorOnDuty, action: changeOperator)
                }
                GridRow {
                    Text("Transmitter")
                    Picker("Transmitter", selection: $settings.teamTransmitter) {
                        Text("0").tag(0)
                        Text("1").tag(1)
                    }
                    .pickerStyle(.segmented)
                    .labelsHidden()
                    .frame(width: 90)
                    .help("The last column of the Cabrillo line, in contests that have one: which of an entry's two transmitters this station is")
                }
                GridRow {
                    Text("Other address")
                    CommittedField(prompt: "Only if stations are not found", text: $settings.teamOtherAddress)
                }
            }
            .font(.callout)

            Divider()
            stations
        }
        .padding(14)
        .frame(width: 400)
    }

    /// A log shared when it was last open, and not rejoined by itself.
    private var pausedLine: String? {
        guard !isSharing, document.teamLedger?.isShared == true else { return nil }
        return link.isTaken(from: document)
            ? "Another open log is shared now. Turn that one off to share this one."
            : "This log was shared before. Turn it on to rejoin the team."
    }

    @ViewBuilder
    private var stations: some View {
        if !isSharing {
            Text("Off — nothing is sent.")
                .font(.caption)
                .foregroundStyle(.secondary)
        } else {
            if let trouble = link.trouble {
                Text(trouble)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(link.otherCodes.keys.sorted(), id: \.self) { name in
                Text(name.isEmpty ? "A station tried to join with a different team code."
                     : "\(name) could not be joined. Check that its team code is the same.")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if link.peers.isEmpty {
                Text("Looking for other stations… \(document.log.qsos.count) contacts here.")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(link.peers) { peer in
                TeamPeerRow(peer: peer, forget: { link.forget(peer) })
                if peer.problem != nil, document.log.qsos.isEmpty, let setup = peer.setup {
                    if ContestCatalog.contest(id: setup.contestID) != nil {
                        Button("Join as \(setup.station.callsign), with \(peer.name)’s Contest Setup") { adopt(setup) }
                            .padding(.leading, 22)
                    } else {
                        Text("This Mac does not have the rules for that contest.")
                            .font(.caption)
                            .foregroundStyle(.orange)
                            .padding(.leading, 22)
                    }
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
