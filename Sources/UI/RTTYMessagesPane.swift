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
