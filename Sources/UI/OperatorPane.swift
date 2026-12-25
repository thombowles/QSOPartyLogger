import SwiftUI

/// Who is at the key, on the status strip in every multi-operator log: the
/// one thing a relief operator must see before touching the paddle. Click, or
/// ⌃O, or `OPON` in the call field — N1MM's own two ways.
struct OperatorBadge: View {
    let call: String?
    /// Nothing can be logged here until somebody signs on.
    var isRequired = false
    let action: () -> Void

    var body: some View {
        Button(action: action) {
            Label(call.map { "Op \($0)" } ?? (isRequired ? "Sign on to log" : "Sign on"), systemImage: "person.wave.2.fill")
                .font(.callout.weight(.bold).monospaced())
                .padding(.horizontal, 7)
                .padding(.vertical, 2)
                .foregroundStyle(call == nil ? Color.orange : Color.accentColor)
                .background((call == nil ? Color.orange : Color.accentColor).opacity(0.15), in: Capsule())
        }
        .buttonStyle(.plain)
        .help(call.map { "\($0) is operating — contacts logged here are credited to them. Click to change (⌃O, or type OPON)" }
              ?? (isRequired ? "On a multi-op network each contact names its operator: sign on before you log (⌃O, or type OPON)" : nil)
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
    /// This log is on a multi-op network: nobody signed on, nothing logged.
    var isRequired = false
    /// The call of a contact waiting for somebody to sign on.
    var waiting: String? = nil
    /// On to the network's pane, while this log is not on it.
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
            if let waiting {
                Label("\(waiting) is not logged yet. On a multi-op network each contact names its operator.",
                      systemImage: "person.fill.questionmark")
                    .font(.caption)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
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
                    .help(isRequired ? "Nothing can be logged here until the next operator signs on"
                          : "Later contacts are credited to \(fallback)")
            }
            if let openTeam {
                Divider()
                Button("Join a multi-op network…", action: openTeam)
                    .buttonStyle(.link)
                    .help("Keep one log with the other stations (⌥⌘N)")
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
