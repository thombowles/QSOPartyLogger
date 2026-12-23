import SwiftUI

/// The words of the W1AW states section. Pure, so they are assertable — a
/// SwiftUI body is not (`W1AWStatesTests`).
enum W1AWStatesText {
    static let heading = "W1AW STATES"

    static func count(_ states: W1AWStates) -> String {
        "\(states.worked.count) of \(states.total) worked"
    }

    /// Nil when every contact was placed.
    static func unplaced(_ states: W1AWStates) -> String? {
        switch states.unplaced {
        case 0: nil
        case 1: "1 W1AW contact has no state. Edit it and fill in State."
        default: "\(states.unplaced) W1AW contacts have no state. Edit them and fill in State."
        }
    }

    static let help = "States worked for the W1AW portable endorsement of ARRL's America250 WAS: "
        + "2026 contacts, 60 m excluded. ARRL credits only what Logbook of The World confirms, "
        + "which this app cannot see. Add states from other logs in Contest Setup."
}

/// Which states a special event log has worked W1AW in, and which are left —
/// the needed ones by call district, the way they are heard. Drawn only for
/// a log that is chasing the award (`W1AWStates.tally`).
struct W1AWStatesSection: View {
    let log: ContestLog

    var body: some View {
        if let award = W1AWAward.shared, let states = W1AWStates.tally(log: log, award: award) {
            VStack(alignment: .leading, spacing: 4) {
                HStack {
                    Text(W1AWStatesText.heading)
                        .font(.caption.weight(.bold))
                    Spacer(minLength: 4)
                    Text(W1AWStatesText.count(states))
                        .font(.caption.monospacedDigit())
                }
                .foregroundStyle(.secondary)
                if !states.needed.isEmpty {
                    Text("Needed").font(.caption.weight(.semibold))
                    Grid(alignment: .leadingFirstTextBaseline, horizontalSpacing: 8, verticalSpacing: 2) {
                        ForEach(states.needed) { district in
                            GridRow {
                                Text(district.label).foregroundStyle(.secondary)
                                Text(district.states.joined(separator: " "))
                                    .fixedSize(horizontal: false, vertical: true)
                            }
                        }
                    }
                    .font(.caption.monospaced())
                }
                if !states.worked.isEmpty {
                    Text("Worked").font(.caption.weight(.semibold))
                    Text(states.worked.joined(separator: " "))
                        .font(.caption.monospaced())
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                if let note = W1AWStatesText.unplaced(states) {
                    Text(note)
                        .font(.caption)
                        .foregroundStyle(.orange)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }
            .help(W1AWStatesText.help)
        }
    }
}
