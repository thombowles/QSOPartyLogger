import SwiftUI

/// The Messages editor's RTTY tab: F1–F8 of the Run or Search & Pounce RTTY
/// set, one labelled field per row, laid out like the CW tab. Under a field,
/// the characters RTTY cannot carry, as they are typed — inline, never a
/// modal, and nothing stops the typing (`MessageSets.rttyUnsendable`).
struct RTTYMessagesPane: View {
    @Binding var draft: MessagesDraft
    let editMode: OperatingMode
    /// On the radio's own modem, what it will not be handed; nil otherwise.
    var modemRefuses: ((String) -> [Character])? = nil

    /// The line under a field, or nil when everything in it can be sent.
    /// Lower case is not flagged: it goes out as upper case.
    nonisolated static func unsendableNote(_ template: String) -> String? {
        let characters = MessageSets.rttyUnsendable(in: template)
        guard !characters.isEmpty else { return nil }
        return "RTTY can't send \(characters.map(String.init).joined(separator: " ")) — left out when sent"
    }

    /// On the radio's own modem (`modemRefuses` non-nil — the controller's
    /// `rttyModemUnsendable`), what that modem will not be handed as well,
    /// in the order typed: both are left out of what is sent.
    nonisolated static func unsendableNote(_ template: String, modemRefuses: ((String) -> [Character])?) -> String? {
        guard let modemRefuses else { return unsendableNote(template) }
        let characters = MessageSets.rttyUnsendable(in: template, modemRefuses: modemRefuses)
        guard !characters.isEmpty else { return nil }
        return "The radio's modem won't send \(characters.map(String.init).joined(separator: " ")) — left out when sent"
    }

    var body: some View {
        Grid(alignment: .leading, horizontalSpacing: 8, verticalSpacing: 6) {
            ForEach(0..<MessagesDraft.slotCount, id: \.self) { index in
                GridRow(alignment: .firstTextBaseline) {
                    Text("F\(index + 1)")
                        .font(.callout.weight(.bold))
                        .frame(width: 30, alignment: .trailing)
                    // No gap between field and note: with every row noted the
                    // tab must still fit the editor's 560-point floor
                    // (`RTTYMessagesPaneTests` measures it).
                    VStack(alignment: .leading, spacing: 0) {
                        TextField("", text: binding(index))
                            .font(.body.monospaced())
                            .frame(width: 360)
                            .accessibilityLabel("RTTY F\(index + 1)")
                        if let note = Self.unsendableNote(draft[rtty: editMode, index], modemRefuses: modemRefuses) {
                            Text(note)
                                .font(.caption)
                                .foregroundStyle(.orange)
                        }
                    }
                }
            }
        }
    }

    private func binding(_ index: Int) -> Binding<String> {
        Binding(
            get: { draft[rtty: editMode, index] },
            set: { draft[rtty: editMode, index] = $0 }
        )
    }
}

/// The rows of a device picker on the RTTY tab: *Not chosen*, each device
/// listed, and a device chosen but not listed (unplugged) kept in its place by
/// its UID as *Not connected*, so the picker never shows a blank.
enum RTTYDevicePicker {
    struct Row: Hashable {
        let uid: String?
        let label: String
    }

    static func rows(devices: [AudioDevice], chosen: String?) -> [Row] {
        var rows = [Row(uid: nil, label: "Not chosen")] + devices.map { Row(uid: $0.uid, label: $0.name) }
        if let chosen, !devices.contains(where: { $0.uid == chosen }) {
            rows.append(Row(uid: chosen, label: "Not connected"))
        }
        return rows
    }
}

/// The RTTY tab's "Radio audio in": the sound-card input a radio with no
/// audio stream of its own is heard through. "Not chosen" until chosen —
/// never the Mac's default input. Shown only for such a radio. From the
/// keyboard, ⌥⌘I steps to the next device (and round to "Not chosen"); with
/// Full Keyboard Access, Tab reaches the menu too. The choice is put to use
/// once stepping rests (`RadioController.rttyInputDeviceDidChange`), so a
/// device stepped past — the Mac's own microphone among them — is never
/// opened on the way. The list follows devices plugged in and out.
struct RTTYAudioInRow: View {
    @Bindable var settings: AppSettings
    let radio: RadioController
    @State private var devices: [AudioDevice] = []
    @State private var deviceWatch: AnyObject?

    /// The key that steps the input.
    static let stepShortcut = KeyboardShortcut("i", modifiers: [.command, .option])

    /// The picker's help, naming the key from the constant it is bound to.
    static let help = "The sound-card input the radio's receive audio is wired to — never the Mac's microphone "
        + "(\(KeyCaps.text(stepShortcut)) steps through them)"

    /// The device after `uid` in `devices`, nil after the last (Not chosen);
    /// from Not chosen, or a device no longer listed, the first.
    nonisolated static func next(after uid: String?, in devices: [AudioDevice]) -> String? {
        guard let uid, let i = devices.firstIndex(where: { $0.uid == uid }) else { return devices.first?.uid }
        return i + 1 < devices.count ? devices[i + 1].uid : nil
    }

    /// What ⌥⌘I does: the chosen input steps to the next device.
    static func step(_ settings: AppSettings, devices: [AudioDevice]) {
        settings.rttyInputDeviceUID = next(after: settings.rttyInputDeviceUID, in: devices)
    }

    var body: some View {
        HStack(spacing: 8) {
            Picker("Radio audio in", selection: $settings.rttyInputDeviceUID) {
                ForEach(RTTYDevicePicker.rows(devices: devices, chosen: settings.rttyInputDeviceUID), id: \.self) { row in
                    Text(row.label).tag(row.uid)
                }
            }
            .frame(maxWidth: 360)
            .help(Self.help)
            .onChange(of: settings.rttyInputDeviceUID) { radio.rttyInputDeviceDidChange(settings: settings) }
            Button("Next input") {
                devices = AudioDevices.inputDevices()
                Self.step(settings, devices: devices)
            }
            .keyboardShortcut(Self.stepShortcut)
            .buttonStyle(.plain)
            .frame(width: 0, height: 0)
            .opacity(0)
            .accessibilityHidden(true)
        }
        .onAppear {
            devices = AudioDevices.inputDevices()
            deviceWatch = radio.watchAudioDevices { devices = AudioDevices.inputDevices() }
        }
        .onDisappear { deviceWatch = nil }
    }
}

/// The RTTY tab's choice of modem, shown only on a radio that has its own and
/// takes this app's tones too (`RadioController.rttyOffersBothModems`): which
/// one sends and reads RTTY. The radio's own is the default. Chosen, never
/// fallen back to (Article 11, "RTTY"); changing it commands nothing on the
/// radio — the pane says what to change there. The picker is the setting's
/// only writer and puts it to use itself (`refreshRTTYPath`). From the
/// keyboard, ⌥⌘O switches to the other; with Full Keyboard Access, Tab
/// reaches the picker too.
struct RTTYModemRow: View {
    @Bindable var settings: AppSettings
    let radio: RadioController

    /// The key that switches to the other modem.
    static let switchShortcut = KeyboardShortcut("o", modifiers: [.command, .option])

    /// The picker's words: its accessibility label, and the start of its help.
    static let title = "RTTY is sent and read by"

    /// The picker's help, opening with its words — it shows no label, to
    /// leave the title beside it the room (review 10-3) — and naming the key
    /// from the constant it is bound to.
    static let help = "\(title) the radio's own modem, which sends the text and hands back what it reads, or this "
        + "app's, which makes the tones and decodes the radio's audio. Never one in place of the other "
        + "(\(KeyCaps.text(switchShortcut)) switches)"

    /// The picker's words for a choice. No maker's mode name (Article 10).
    nonisolated static func label(_ choice: RTTYModemChoice) -> String {
        switch choice {
        case .radioModem: "The radio's own modem"
        case .appModem: "This app's modem"
        }
    }

    /// What ⌥⌘O does: the other modem.
    static func switchModem(_ settings: AppSettings) {
        settings.rttyModemChoice = settings.rttyModemChoice == .radioModem ? .appModem : .radioModem
    }

    var body: some View {
        HStack(spacing: 8) {
            Picker(Self.title, selection: $settings.rttyModemChoice) {
                ForEach(RTTYModemChoice.allCases, id: \.self) { choice in
                    Text(Self.label(choice)).tag(choice)
                }
            }
            .pickerStyle(.segmented)
            // No visible label: the words stay the picker's accessibility
            // label (its title) and open its help.
            .labelsHidden()
            .fixedSize()
            .help(Self.help)
            .onChange(of: settings.rttyModemChoice) { radio.refreshRTTYPath(settings: settings) }
            Button("Other modem") { Self.switchModem(settings) }
                .keyboardShortcut(Self.switchShortcut)
                .buttonStyle(.plain)
                .frame(width: 0, height: 0)
                .opacity(0)
                .accessibilityHidden(true)
        }
    }
}

/// On the RTTY tab of a sound-card radio, the output device and PTT its tones
/// go out with — the very settings the Phone tab's recordings use, shown here
/// too (design 2026-12-09, "Transmit": the output device is shared with phone
/// and the level is not). The lead is set on the Phone tab. The list follows
/// devices plugged in and out; one chosen but unplugged shows as *Not
/// connected*.
struct RTTYAudioOutRow: View {
    @Bindable var settings: AppSettings
    let radio: RadioController
    @State private var devices: [AudioDevice] = []
    @State private var deviceWatch: AnyObject?

    var body: some View {
        HStack(spacing: 12) {
            Picker("Radio audio out", selection: $settings.voiceOutputDeviceUID) {
                ForEach(RTTYDevicePicker.rows(devices: devices, chosen: settings.voiceOutputDeviceUID), id: \.self) { row in
                    Text(row.label).tag(row.uid)
                }
            }
            .frame(maxWidth: 260)
            .help("Where the tones go — the same output as phone recordings (Messages → Phone)")
            .onChange(of: settings.voiceOutputDeviceUID) { radio.refreshVoicePath(settings: settings) }
            Picker("PTT", selection: $settings.voicePTT) {
                Text("Radio command").tag(VoicePTTMode.radioCommand)
                Text("VOX").tag(VoicePTTMode.vox)
            }
            .frame(maxWidth: 220)
            .help("How the radio is keyed around the tones — the same choice as phone recordings")
            .onChange(of: settings.voicePTT) { radio.refreshVoicePath(settings: settings) }
        }
        .onAppear {
            devices = AudioDevices.outputDevices()
            // The output plugged back in: listed again, and the path ready
            // again — `resolveOutputDevice` reads the list as it is now.
            deviceWatch = radio.watchAudioDevices {
                devices = AudioDevices.outputDevices()
                radio.refreshVoicePath(settings: settings)
            }
        }
        .onDisappear { deviceWatch = nil }
    }
}

/// The RTTY tab's transmit controls, on the editor's bottom row: the level,
/// and "Send a test" — `RYRYRYRY` and the station's call, through the same
/// `sendRTTY` an F-key uses, so what it proves is the F-keys' path. Disabled,
/// with the reason beside it, while that path is not ready; Esc stops it as it
/// stops an F-key.
struct RTTYSendControls: View {
    @Bindable var settings: AppSettings
    let radio: RadioController
    let myCall: String

    /// The level as the operator reads and types it: whole percent of full
    /// scale.
    nonisolated static func percent(_ level: Double) -> Int {
        Int((AppSettings.boundedRTTYLevel(level) * 100).rounded())
    }

    /// A typed percent as the level, held inside `rttyLevelRange` — 0 to 50.
    nonisolated static func level(percent: Int) -> Double {
        AppSettings.boundedRTTYLevel(Double(percent) / 100)
    }

    /// What stands where the level control would, on a radio that states
    /// its own level.
    nonisolated static func radioLevelText(_ level: Double) -> String {
        "\(Int((level * 100).rounded())) %, set for this radio"
    }

    private var percentBinding: Binding<Int> {
        Binding(
            get: { Self.percent(settings.rttyLevel) },
            set: { settings.rttyLevel = Self.level(percent: $0) }
        )
    }

    var body: some View {
        let status = radio.rttyStatus
        HStack(spacing: 8) {
            Text("RTTY level")
                .font(.callout)
            if let fixed = radio.rttyRadioLevel {
                // The radio states the level it must be given: nothing to set.
                Text(Self.radioLevelText(fixed))
                    .font(.callout.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .help("This radio keys on the tones' level, so they are sent at the level it needs. "
                          + "Set the Mac's output volume for the radio's sound card to full")
            } else {
                Slider(value: $settings.rttyLevel, in: AppSettings.rttyLevelRange)
                    .frame(width: 120)
                    .accessibilityLabel("RTTY level")
                    .help("The tones' peak, as a share of full scale, up to half. Set it, and the radio's own "
                          + "transmit level, for no ALC with full power out")
                // The keyboard's way to the level: Tab reaches this field from
                // the F-key fields, with or without Full Keyboard Access.
                HStack(spacing: 2) {
                    TextField("", value: percentBinding, format: .number)
                        .font(.callout.monospacedDigit())
                        .multilineTextAlignment(.trailing)
                        .frame(width: 34)
                        .accessibilityLabel("RTTY level in percent")
                        .help("The level in percent, 0 to 50 — Tab here, type it, and Tab on")
                    Text("%")
                        .font(.callout)
                }
            }
            Button("Send a test") {
                radio.sendRTTY(RadioController.rttyTestText(myCall: myCall), settings: settings)
            }
            .keyboardShortcut("t", modifiers: [.command, .option])
            .disabled(!status.isReady)
            .help("Send \(RadioController.rttyTestText(myCall: myCall)) as RTTY, the way an F-key sends — "
                  + "into a dummy load or with the power down (⌥⌘T; Esc stops it and leaves this editor open)")
            .shortcutHint("⌥⌘T")
            if let reason = status.reason {
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .lineLimit(1)
                    .truncationMode(.tail)
                    .frame(maxWidth: 220, alignment: .leading)
                    .help(reason)
            }
        }
    }
}

/// A shortcut as the keys an operator reads — "⌥⌘O" — so a control's help
/// names the key from the very constant the control is bound to.
enum KeyCaps {
    /// Modifiers in the order macOS menus print them — ⌃ ⌥ ⇧ ⌘ — then the
    /// key, upper case.
    static func text(_ shortcut: KeyboardShortcut) -> String {
        let order: [(EventModifiers, String)] = [(.control, "⌃"), (.option, "⌥"), (.shift, "⇧"), (.command, "⌘")]
        let modifiers = order.filter { shortcut.modifiers.contains($0.0) }.map(\.1).joined()
        return modifiers + String(shortcut.key.character).uppercased()
    }
}
