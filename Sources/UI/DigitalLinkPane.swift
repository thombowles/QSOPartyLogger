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
    /// The port fields as typed: text, so a non-numeric entry is seen — and
    /// said — rather than silently kept as the last good number.
    @State private var udpPortText: String
    @State private var radioPortText: String
    @State private var configuration: String

    init(link: DigitalLink, ownership: DecodeListOwnership) {
        self.link = link
        self.ownership = ownership
        // Built only when the popover opens — never at launch.
        let settings = AppSettings.shared
        _settings = State(initialValue: settings)
        _udpPortText = State(initialValue: String(settings.digitalLinkUDPPort))
        _radioPortText = State(initialValue: String(settings.digitalLinkRadioPort))
        _configuration = State(initialValue: settings.digitalLinkConfiguration)
    }

    /// The inline error for a port field's text, or nil when it is a port.
    nonisolated static let notAPortText = "Not a port number — 1 to 65535"

    /// A port field's text as a port, or nil: blank, non-numeric and out of
    /// range all fail, and each shows `notAPortText` by the field.
    nonisolated static func port(fromText text: String) -> Int? {
        guard let value = Int(text.trimmingCharacters(in: .whitespaces)) else { return nil }
        return DigitalLink.port(value).map { Int($0) }
    }

    private var draft: DigitalLink.Config? {
        guard let udp = Self.port(fromText: udpPortText), let radio = Self.port(fromText: radioPortText) else {
            return nil
        }
        return DigitalLink.Config(udpPort: udp, radioPort: radio,
                                  configuration: configuration.trimmingCharacters(in: .whitespacesAndNewlines))
    }

    private func apply() {
        guard let draft else { return }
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

            portRow("UDP port", text: $udpPortText, placeholder: "\(AppSettings.defaultDigitalLinkUDPPort)",
                    help: "WSJT-X's Settings › Reporting › UDP Server port (2237 unless changed)",
                    failure: failureText)
            portRow("Radio-link port", text: $radioPortText,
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
                          + "letting go. Blank leaves WSJT-X's configuration as it is. A WSJT-X started "
                          + "with a rig name is never switched.")
            }

            HStack(spacing: 8) {
                Button("Apply", action: apply)
                    .keyboardShortcut(.defaultAction)
                    .disabled(draft == nil || draft == settings.digitalLink)
                if ownership.linkInUse {
                    Button("Disconnect") { ownership.disconnect() }
                        .help("Let go of WSJT-X and hide the list: put its configuration back, and close it if "
                              + "this app opened it. Also Help › Disconnect WSJT-X; ⇧⌘F connects again")
                } else {
                    Button("Connect") { ownership.connect() }
                        .help("Show the decode list again, which starts the link")
                }
            }

            Toggle("Sound when a needed station calls CQ", isOn: $settings.digitalLinkAlertSound)
                .font(.callout)
                .help("Plays once as the station starts calling, at the Mac's alert volume, on the output chosen "
                      + "for sound effects in System Settings › Sound. The decode list shows the station either way")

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
    private func portRow(_ label: String, text: Binding<String>, placeholder: String, help: String,
                         failure: String?) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text(label)
                    .font(.callout)
                TextField(placeholder, text: text)
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 70)
                    .onSubmit(apply)
                    .help(help)
            }
            if Self.port(fromText: text.wrappedValue) == nil {
                inlineError(Self.notAPortText, help: "“\(text.wrappedValue)” is not a port. \(help)")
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
            statement("Reporting › “Log automatically” on and “Contesting only” off",
                      "This app cannot see it. Set like that, WSJT-X logs each contact without "
                      + "asking. With “Contesting only” on (WSJT-X's own default), or with “Prompt "
                      + "me to log QSO”, it puts up its Log QSO window and waits for OK. Either way, "
                      + "every contact WSJT-X logs is logged here as received.")
            statement("General › “Double-click on call sets Tx enable”",
                      "This app cannot see it. Without it, ⇧⌘Return selects the station and "
                      + "Tx is enabled in WSJT-X.")
            statement("Several slices: one WSJT-X for each, started with a rig name",
                      "Every WSJT-X that reports to this UDP port is listed together. Give each its own "
                      + "receive audio channel and its own CAT port in the SDR program; only the plain WSJT-X, "
                      + "started with no rig name, can reach the radio through this app.")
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
