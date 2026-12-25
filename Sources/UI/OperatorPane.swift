import SwiftUI

/// Who is at the key, on the status strip in every multi-operator log: the
/// one thing a relief operator must see before touching the paddle. Click, or
/// ⌃O, or `OPON` in the call field — N1MM's own two ways.
struct OperatorBadge: View {
    let call: String?
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(call.map { "Op \($0)" } ?? "Sign on", systemImage: "person.wave.2.fill")
                .font(.callout.weight(.bold).monospaced())
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .foregroundStyle(call == nil ? Color.orange : Color.accentColor)
                .background((call == nil ? Color.orange : Color.accentColor).opacity(0.15), in: Capsule())
        }
        .buttonStyle(.plain)
        .help(call.map { "\($0) is operating — contacts logged here are credited to them. Click to change (⌃O, or type OPON)" }
              ?? "Nobody has signed on, so contacts are credited to the station's callsign (⌃O, or type OPON)")
        .accessibilityLabel(call.map { "Operator \($0)" } ?? "No operator signed on")
        .shortcutHint("⌃O")
    }
}

/// The sign-on popover: type a call and press Return, or click one of the
/// people who have operated this log.
struct OperatorPane: View {
    let stationCall: String
    let current: String?
    /// Who gets the credit with nobody signed on.
    let fallback: String
    let tallies: [OperatorSignOn.Tally]
    /// Others likely to sit down: Contest Setup's list, the team's operators.
    let roster: [String]
    let signOn: (String?) -> Void
    /// On to the team's pane, while this log is not shared.
    var openTeam: (() -> Void)? = nil

    @State private var typed = ""
    @State private var refusal: String?
    @FocusState private var isFocused: Bool

    private var people: [OperatorSignOn.Tally] {
        let known = Set(tallies.map(\.call))
        var seen = known
        return tallies + roster.filter { seen.insert($0).inserted }.map { .init(call: $0, contacts: 0) }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text("Who is operating?")
                .font(.headline)
            HStack {
                uppercasingTextField("", text: $typed, prompt: Text("Your callsign"))
                    .font(.title3.monospaced())
                    .textFieldStyle(.roundedBorder)
                    .focused($isFocused)
                    .onSubmit(submit)
                    .onChange(of: typed) { refusal = nil }
                Button("Sign On", action: submit)
                    .disabled(typed.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            if let refusal {
                Label(refusal, systemImage: "xmark.circle.fill")
                    .font(.caption)
                    .foregroundStyle(.red)
            }
            Text("On the air you are still \(stationCall.isEmpty ? "the station’s callsign" : stationCall). "
                 + "The operator is written on each contact logged here from now on, and their own "
                 + "recordings and F-key messages come with them.")
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)

            if !people.isEmpty {
                Divider()
                ForEach(people) { person in
                    Button { signOn(person.call) } label: {
                        HStack {
                            Image(systemName: person.call == current ? "checkmark" : "person")
                                .frame(width: 18)
                            Text(person.call).font(.body.monospaced())
                            Spacer()
                            if person.contacts > 0 {
                                Text("\(person.contacts) QSOs")
                                    .monospacedDigit()
                                    .foregroundStyle(.secondary)
                            }
                        }
                        .contentShape(Rectangle())
                    }
                    .buttonStyle(.plain)
                    .accessibilityLabel("Sign on as \(person.call), \(person.contacts) contacts")
                }
            }
            if let current {
                Divider()
                Button("Sign Off \(current)") { signOn(nil) }
                    .help("Later contacts are credited to \(fallback)")
            }
            if let openTeam {
                Divider()
                Button("Share this log with other Macs…", action: openTeam)
                    .buttonStyle(.link)
                    .help("Team log (⌥⌘N) — you can sign on there too")
            }
        }
        .padding(14)
        .frame(width: 300)
        .onAppear { isFocused = true }
    }

    private func submit() {
        guard let call = OperatorSignOn.call(from: typed) else {
            refusal = "That does not look like a callsign."
            return
        }
        signOn(call)
    }
}
