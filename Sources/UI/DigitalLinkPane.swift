import AppKit
import SwiftUI

/// The decode list's Setup popover (the gear, or Help › WSJT-X Link Setup…):
/// the link's settings and the WSJT-X settings it needs, each ticked
/// only from what the link has actually observed (design 2026-12-06).
///
/// The settings are edited here and applied with Return or Apply, never per
/// keystroke: a running link restarts on every change, and a half-typed
/// configuration name must never be sent to WSJT-X as one to switch to.
/// Every error is inline beside its control, the detail in its tooltip.
///
/// With several slices the checklist is one group for each, naming the exact
/// values its WSJT-X takes. This app cannot enter them there itself (see
/// `DigitalLink+Slices.swift`), so it says what to enter and whether the
/// reports show it to be right. The number of slices and their CAT ports are
/// kept as they are changed: no listener depends on either.
struct DigitalLinkPane: View {
    let link: DigitalLink
    let ownership: DecodeListOwnership
    @State private var settings: AppSettings
    /// The port fields as typed: text, so a non-numeric entry is seen — and
    /// said — rather than silently kept as the last good number.
    @State private var udpPortText: String
    @State private var radioPortText: String
    @State private var configuration: String
    /// Each slice's CAT port as typed.
    @State private var catPortTexts: [String]
    /// What went wrong handing a command to Terminal, and which command.
    @State private var terminalNote: (command: String, text: String)?
    /// Whether the script that starts the other slices' WSJT-X is in place.
    /// Read again when the app comes forward: Terminal is where it is put there.
    @State private var starterIsInstalled: Bool

    init(link: DigitalLink, ownership: DecodeListOwnership) {
        self.link = link
        self.ownership = ownership
        // Built only when the popover opens — never at launch.
        let settings = AppSettings.shared
        _settings = State(initialValue: settings)
        _udpPortText = State(initialValue: String(settings.digitalLinkUDPPort))
        _radioPortText = State(initialValue: String(settings.digitalLinkRadioPort))
        _configuration = State(initialValue: settings.digitalLinkConfiguration)
        _catPortTexts = State(initialValue: settings.digitalLinkCATPorts.map { String($0) })
        _starterIsInstalled = State(initialValue: link.canLaunchNamed())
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
                                  configuration: configuration.trimmingCharacters(in: .whitespacesAndNewlines),
                                  slices: settings.digitalLinkSlices)
    }

    private func apply() {
        guard let draft else { return }
        settings.digitalLinkUDPPort = draft.udpPort
        settings.digitalLinkRadioPort = draft.radioPort
        settings.digitalLinkConfiguration = draft.configuration
    }

    var body: some View {
        // Several slices make it taller than a small screen: it scrolls.
        ScrollView {
            content
        }
        .frame(width: 420)
        .frame(maxHeight: 640)
    }

    private var content: some View {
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
            Stepper(value: $settings.digitalLinkSlices, in: 1...DigitalLink.instanceLimit) {
                Text("Slices to monitor: \(settings.digitalLinkSlices)")
                    .font(.callout)
            }
            .help("One WSJT-X decodes one slice (receiver). With more than one, the setup of each is below, "
                  + "and their decodes share the list")
            if settings.digitalLinkSlices > 1 {
                slicesChecklist
            } else {
                checklist
            }
        }
        .padding(14)
        .frame(width: 420, alignment: .leading)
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
            commonStatements
            statement("Several slices: one WSJT-X for each",
                      "Raise “Slices to monitor” above for the setup of each one.")
        }
    }

    // MARK: Several slices

    private var slicesChecklist: some View {
        let slices = link.sliceSetup(count: settings.digitalLinkSlices)
        return VStack(alignment: .leading, spacing: 10) {
            Text("Each slice needs a WSJT-X, a CAT port and an audio channel of its own. Set these once; "
                 + "each WSJT-X keeps its own settings.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            starterSection
            Divider()
            ForEach(slices) { slice in
                sliceGroup(slice)
                Divider()
            }
            VStack(alignment: .leading, spacing: 8) {
                Text("In every WSJT-X (Settings)")
                    .font(.subheadline.weight(.semibold))
                commonStatements
            }
        }
    }

    /// The one-time step that lets Connect start every slice's WSJT-X.
    private var starterSection: some View {
        VStack(alignment: .leading, spacing: 4) {
            item(observed: starterIsInstalled,
                 "Connect starts every slice's WSJT-X",
                 starterIsInstalled
                 ? "Each one not already open is started. When some are open, the rest follow after about "
                 + "\(Int(DigitalLink.reportingGrace)) s. Disconnect closes the ones this app started."
                 : "Set up once: press the button, then ⌘V and Return in Terminal. It puts a small script in the "
                 + "folder macOS keeps for this app's scripts, which this app can run but not change. The script "
                 + "starts WSJT-X with a slice's name and does nothing else.")
            if !starterIsInstalled {
                if let folder = DigitalLink.starterFolder {
                    let command = DigitalLink.starterInstallCommand(folder: folder.path)
                    Button("Copy Setup Command and Open Terminal") { copyAndOpenTerminal(command) }
                        .controlSize(.small)
                        .help(command)
                        .padding(.leading, 20)
                    terminalError(for: command)
                }
            } else if let failed = link.startNote {
                inlineError(failed, help: failed)
                    .padding(.leading, 20)
            }
        }
        .onAppear { starterIsInstalled = link.canLaunchNamed() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            starterIsInstalled = link.canLaunchNamed()
        }
    }

    private func sliceGroup(_ slice: DigitalLink.Slice) -> some View {
        let number = slice.index + 1
        return VStack(alignment: .leading, spacing: 8) {
            Text("Slice \(slice.letter) — \(slice.index == 0 ? "the main WSJT-X" : slice.program)")
                .font(.subheadline.weight(.semibold))
            Text(Self.reportText(slice))
                .font(.caption)
                .foregroundStyle(Self.needsAttention(slice.report) ? Color.orange : Color.secondary)
                .fixedSize(horizontal: false, vertical: true)
            statement("In the SDR program: slice \(slice.letter) open on its band, in its data mode (DIGU), "
                      + "audio channel (DAX) \(number)",
                      "This app cannot see it. Its CAT port must be tied to slice \(slice.letter).")
            if slice.index > 0 {
                if !starterIsInstalled, slice.report != .reporting, slice.report != .silent {
                    startRow(slice)
                } else if starterIsInstalled, slice.report == .notRunning {
                    startButton(slice)
                }
            }
            item(observed: slice.report == .reporting,
                 "Reporting › UDP Server 127.0.0.1, port \(settings.digitalLinkUDPPort); Accept UDP requests on",
                 "Ticked while its reports arrive. The address must be this Mac's own, 127.0.0.1: a network "
                 + "or broadcast address does not reach this app.")
            catPortRow(slice)
            item(observed: slice.radioIsRight,
                 "Radio › Rig “Hamlib NET rigctl”, Network Server 127.0.0.1:\(catPortTexts[slice.index]), PTT CAT",
                 slice.index == 0
                 ? "Ticked while it reports and is not using this app as its radio. This app's radio follows "
                 + "the slice picked in the SDR program, so it would not stay on slice A."
                 : "Ticked while it is on a frequency of its own. The same frequency as another WSJT-X means "
                 + "both are on one slice.")
            statement("Audio › Input: the SDR program's channel \(number); Output: its transmit device",
                      "This app cannot see it. In AetherSDR they are “AetherSDR DAX \(number)” and “AetherSDR TX”.")
        }
    }

    /// One line on whether this slice's WSJT-X is there.
    nonisolated static func reportText(_ slice: DigitalLink.Slice) -> String {
        switch slice.report {
        case .notLinked: "Not known until connected: press Connect above, or ⇧⌘F in the log"
        case .notRunning: slice.index == 0 ? "Not running. ⇧⌘F starts it when no WSJT-X is open" : "Not running"
        case .starting: "Starting…"
        case .notReporting: "Running, but not reporting here. Check its Reporting settings below"
        case .notHeard: "Not heard yet"
        case .silent: "Nothing heard from it for \(Int(DigitalLink.silenceLimit)) s"
        case .reporting: ["Reporting", slice.place].compactMap { $0 }.joined(separator: "  ·  ")
        }
    }

    nonisolated static func needsAttention(_ report: DigitalLink.Slice.Report) -> Bool {
        report == .notReporting || report == .silent
    }

    private func startButton(_ slice: DigitalLink.Slice) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            Button("Start \(slice.program)") { link.startSlice(slice.index) }
                .controlSize(.small)
                .help("Start this slice's WSJT-X now. Connect does it by itself")
            firstTimeNote
        }
        .padding(.leading, 20)
    }

    private var firstTimeNote: some View {
        Text("The first time, it opens with WSJT-X's own defaults: enter your call and grid under General too.")
            .font(.caption)
            .foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)
    }

    /// The command that starts a slice's WSJT-X, and the way to run it.
    private func startRow(_ slice: DigitalLink.Slice) -> some View {
        let command = DigitalLink.startCommand(rigName: slice.program, appPath: Self.programPath)
        return VStack(alignment: .leading, spacing: 3) {
            Text("Or start it from Terminal each time:")
                .font(.callout)
            Text(command)
                .font(.caption.monospaced())
                .textSelection(.enabled)
                .fixedSize(horizontal: false, vertical: true)
            Button("Copy Command and Open Terminal") { copyAndOpenTerminal(command) }
                .controlSize(.small)
                .help("Then press ⌘V and Return in Terminal. Without the script above, macOS does not let "
                      + "this app start a WSJT-X with a name of its own")
            terminalError(for: command)
            firstTimeNote
        }
        .padding(.leading, 20)
    }

    @ViewBuilder private func terminalError(for command: String) -> some View {
        if let terminalNote, terminalNote.command == command {
            inlineError(terminalNote.text, help: terminalNote.text)
        }
    }

    private static var programPath: String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: DigitalLink.bundleIdentifier)?.path
            ?? "/Applications/wsjtx.app"
    }

    private func copyAndOpenTerminal(_ command: String) {
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(command, forType: .string)
        terminalNote = nil
        guard let terminal = NSWorkspace.shared.urlForApplication(withBundleIdentifier: "com.apple.Terminal") else {
            terminalNote = (command, "Copied, but Terminal was not found. Open it and paste the command")
            return
        }
        NSWorkspace.shared.openApplication(at: terminal, configuration: .init()) { _, error in
            guard error != nil else { return }
            Task { @MainActor in
                terminalNote = (command, "Copied, but Terminal did not open. Open it and paste the command")
            }
        }
    }

    private func catPortRow(_ slice: DigitalLink.Slice) -> some View {
        let text = catPortTexts[slice.index]
        let help = "The CAT port the SDR program gives slice \(slice.letter), as its own CAT settings list it"
        return VStack(alignment: .leading, spacing: 2) {
            HStack(spacing: 6) {
                Text("Slice \(slice.letter)'s CAT port")
                    .font(.callout)
                TextField("\(AppSettings.defaultDigitalLinkCATPorts[slice.index])", text: $catPortTexts[slice.index])
                    .textFieldStyle(.roundedBorder)
                    .frame(width: 70)
                    .help(help)
                    .onChange(of: catPortTexts[slice.index]) { _, new in
                        if let port = Self.port(fromText: new) { settings.digitalLinkCATPorts[slice.index] = port }
                    }
            }
            if let error = Self.catPortError(catPortTexts, slice: slice.index, of: settings.digitalLinkSlices) {
                inlineError(error, help: "“\(text)”: \(help)")
            }
        }
        .padding(.leading, 20)
    }

    /// Not a port, or another slice's: one CAT port keeps to one slice.
    nonisolated static func catPortError(_ texts: [String], slice: Int, of count: Int) -> String? {
        guard let port = port(fromText: texts[slice]) else { return notAPortText }
        let same = texts.prefix(count).indices.first { $0 != slice && Self.port(fromText: texts[$0]) == port }
        return same.map { "The same port as slice \(DigitalLink.sliceLetter($0)) — each slice needs its own" }
    }

    // MARK: Lines

    /// What this app cannot see and every WSJT-X needs.
    @ViewBuilder private var commonStatements: some View {
        statement("Reporting › “Log automatically” on and “Contesting only” off",
                  "This app cannot see it. Set like that, WSJT-X logs each contact without "
                  + "asking. With “Contesting only” on (WSJT-X's own default), or with “Prompt "
                  + "me to log QSO”, it puts up its Log QSO window and waits for OK. Either way, "
                  + "every contact WSJT-X logs is logged here as received.")
        statement("General › “Double-click on call sets Tx enable”",
                  "This app cannot see it. Without it, ⇧⌘Return selects the station and "
                  + "Tx is enabled in WSJT-X.")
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
