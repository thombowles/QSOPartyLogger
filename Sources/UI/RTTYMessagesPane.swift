import SwiftUI

/// The Messages editor's RTTY tab: F1–F8 of the Run or Search & Pounce RTTY
/// set, one labelled field per row, laid out like the CW tab. Under a field,
/// the characters RTTY cannot carry, as they are typed — inline, never a
/// modal, and nothing stops the typing (`MessageSets.rttyUnsendable`).
struct RTTYMessagesPane: View {
    @Binding var draft: MessagesDraft
    let editMode: OperatingMode

    /// The line under a field, or nil when everything in it can be sent.
    /// Lower case is not flagged: it goes out as upper case.
    nonisolated static func unsendableNote(_ template: String) -> String? {
        let characters = MessageSets.rttyUnsendable(in: template)
        guard !characters.isEmpty else { return nil }
        return "RTTY can't send \(characters.map(String.init).joined(separator: " ")) — left out when sent"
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
                        if let note = Self.unsendableNote(draft[rtty: editMode, index]) {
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

/// The RTTY tab's transmit controls, on the editor's bottom row: the level,
/// and "Send a test" — `RYRYRYRY` and the station's call, through the same
/// `sendRTTY` an F-key uses, so what it proves is the F-keys' path. Disabled,
/// with the reason beside it, while that path is not ready; Esc stops it as it
/// stops an F-key.
struct RTTYSendControls: View {
    @Bindable var settings: AppSettings
    let radio: RadioController
    let myCall: String

    /// The level as the operator reads it: percent of full scale.
    nonisolated static func levelText(_ level: Double) -> String {
        "\(Int((level * 100).rounded())) %"
    }

    var body: some View {
        let status = radio.rttyStatus
        HStack(spacing: 8) {
            Text("RTTY level")
                .font(.callout)
            Slider(value: $settings.rttyLevel, in: AppSettings.rttyLevelRange)
                .frame(width: 120)
                .accessibilityLabel("RTTY level")
                .help("The tones' peak, as a share of full scale, up to half. Set it, and the radio's own "
                      + "transmit level, for no ALC with full power out")
            Text(Self.levelText(settings.rttyLevel))
                .font(.callout.monospacedDigit())
                .frame(width: 38, alignment: .trailing)
            Button("Send a test") {
                radio.sendRTTY(RadioController.rttyTestText(myCall: myCall), settings: settings)
            }
            .keyboardShortcut("t", modifiers: [.command, .option])
            .disabled(!status.isReady)
            .help("Send \(RadioController.rttyTestText(myCall: myCall)) as RTTY, the way an F-key sends — "
                  + "into a dummy load or with the power down (⌥⌘T; Esc stops it)")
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
