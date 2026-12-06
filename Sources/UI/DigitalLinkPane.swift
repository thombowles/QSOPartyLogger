import SwiftUI

/// The decode list's Setup popover (the gear, or Help › WSJT-X Link Setup…):
/// the link's three settings and the WSJT-X settings it needs, each ticked
/// only from what the link has actually observed (design 2026-12-06).
///
/// The settings are edited here and applied with Return or Apply, never per
/// keystroke: a running link restarts on every change, and a half-typed
/// configuration name must never be sent to WSJT-X as one to switch to.
/// Every error is inline beside its control, the detail in its tooltip.
struct DigitalLinkPane: View {
    let link: DigitalLink
    let ownership: DecodeListOwnership
    @State private var settings: AppSettings
    @State private var udpPort: Int
    @State private var radioPort: Int
    @State private var configuration: String

    init(link: DigitalLink, ownership: DecodeListOwnership) {
        self.link = link
        self.ownership = ownership
        // Built only when the popover opens — never at launch.
        let settings = AppSettings.shared
        _settings = State(initialValue: settings)
        _udpPort = State(initialValue: settings.digitalLinkUDPPort)
        _radioPort = State(initialValue: settings.digitalLinkRadioPort)
        _configuration = State(initialValue: settings.digitalLinkConfiguration)
    }

    private var draft: DigitalLink.Config {
        DigitalLink.Config(udpPort: udpPort, radioPort: radioPort,
                           configuration: configuration.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private var draftIsValid: Bool {
        DigitalLink.port(udpPort) != nil && DigitalLink.port(radioPort) != nil
    }

    private func apply() {
        guard draftIsValid else { return }
        settings.digitalLinkUDPPort = draft.udpPort
        settings.digitalLinkRadioPort = draft.radioPort
        settings.digitalLinkConfiguration = draft.configuration
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("WSJT-X link")
                .font(.headline)
            Text("WSJT-X decodes and transmits; this app shows who is calling CQ, "
                 + "answers from the keyboard and logs every contact WSJT-X completes.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            portRow("UDP port", value: $udpPort, placeholder: "\(AppSettings.defaultDigitalLinkUDPPort)",
                    help: "WSJT-X's Settings › Reporting › UDP Server port (2237 unless changed)",
                    failure: failureText)
            portRow("Radio-link port", value: $radioPort,
                    placeholder: "\(AppSettings.defaultDigitalLinkRadioPort)",
                    help: "The Network Server port of WSJT-X's “DX Lab Suite Commander” rig, "
                        + "when WSJT-X reaches the radio through this app",
                    failure: link.radioNote)
            HStack(spacing: 6) {
                Text("WSJT-X configuration")
                    .font(.callout)
                TextField("blank: leave it alone", text: $configuration)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 170)
                    .onSubmit(apply)
                    .help("The WSJT-X configuration to switch to while linked, switched back on "
                          + "letting go. Blank leaves WSJT-X's configuration as it is.")
            }

            HStack(spacing: 8) {
                Button("Apply", action: apply)
                    .keyboardShortcut(.defaultAction)
                    .disabled(!draftIsValid || draft == settings.digitalLink)
                if ownership.linkInUse {
                    Button("Disconnect") { ownership.stopLink() }
                        .help("Let go of WSJT-X: put its configuration back, and close it if this app opened it")
                } else {
                    Button("Connect") { ownership.connect() }
                        .help("Show the decode list again, which starts the link")
                }
            }

            Divider()
            checklist
        }
        .padding(14)
        .frame(width: 400)
    }

    /// Only a UDP failure (or WSJT-X not being installed) fails the link.
    private var failureText: String? {
        if case .failed(let why) = link.phase { return why }
        return nil
    }

    /// One labelled field per row; its error under it.
    private func portRow(_ label: String, value: Binding<Int>, placeholder: String, help: String,
                         failure: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(label)
                    .font(.callout)
                TextField(placeholder, value: value, format: .number.grouping(.never))
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 70)
                    .onSubmit(apply)
                    .help(help)
            }
            if DigitalLink.port(value.wrappedValue) == nil {
                inlineError("Not a port number — 1 to 65535", help: help)
            } else if let failure {
                inlineError(failure, help: failure)
            }
        }
    }

    private func inlineError(_ text: String, help: String) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(.orange)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .help(help)
    }

    // MARK: The checklist

    /// What WSJT-X needs, once. Ticked only from what the link has seen; what
    /// it cannot see is stated, never ticked.
    private var checklist: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text("In WSJT-X (Settings)")
                .font(.subheadline.weight(.semibold))
            item(observed: link.phase == .linked,
                 "Reporting › UDP Server 127.0.0.1, port \(settings.digitalLinkUDPPort); "
                 + "Accept UDP requests on",
                 "Ticked when WSJT-X's heartbeat arrives. Required: the decode list, answering, "
                 + "logging — and transmitting through this app, which keys the radio only while "
                 + "these reports are arriving.")
            item(observed: link.radioPath == .throughApp,
                 "Radio, through this app: Rig “DX Lab Suite Commander”, Network Server "
                 + "127.0.0.1:\(settings.digitalLinkRadioPort), PTT CAT, Split “Fake It” or “None”",
                 "Ticked when WSJT-X connects. Or leave WSJT-X on its own radio connection — "
                 + "nothing to set; the list then reads “WSJT-X is using its own radio connection”.")
            statement("Reporting › “Log automatically” or “Prompt me to log QSO”",
                      "This app cannot see it. Every contact WSJT-X logs is logged here as received.")
            statement("General › “Double-click on call sets Tx enable”",
                      "This app cannot see it. Without it, ⇧⌘Return selects the station and "
                      + "Tx is enabled in WSJT-X.")
        }
    }

    private func item(observed: Bool, _ title: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Image(systemName: observed ? "checkmark.circle.fill" : "circle")
                .foregroundStyle(observed ? Color.green : Color.secondary)
                .accessibilityLabel(observed ? "seen" : "not seen yet")
            explained(title, detail)
        }
    }

    private func statement(_ title: String, _ detail: String) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text("–")
                .foregroundStyle(.secondary)
            explained(title, detail)
        }
    }

    private func explained(_ title: String, _ detail: String) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            Text(title)
                .font(.callout)
                .fixedSize(horizontal: false, vertical: true)
            Text(detail)
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }
}
