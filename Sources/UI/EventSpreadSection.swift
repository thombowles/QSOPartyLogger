import SwiftUI

/// The words a special event log's sidebar uses in place of a score. Pure,
/// so they are assertable — a SwiftUI body is not (`EventSpreadTests`).
enum EventSpread {
    static let heading = "SPECIAL EVENT"

    /// What the totals card is headed with where another log says SCORE:
    /// the figure under it is the contact count.
    static let totalHeading = "QSOS"

    /// "12 states · 3 DX" — nil while nothing has been worked, so the
    /// section is not drawn around two zeros.
    static func line(states: Int, dx: Int) -> String? {
        guard states > 0 || dx > 0 else { return nil }
        return "\(states) state\(states == 1 ? "" : "s") · \(dx) DX"
    }

    static let help = "Distinct states worked in this log, and DXCC entities "
        + "other than your own — from the State field, the callbook, and the calls."
}

/// How far a special event log has reached: distinct states and DX
/// entities, the same line a POTA activation's panel carries — the QSL
/// story of the event. Whole log; hidden until there is something to say.
struct EventSpreadSection: View {
    let log: ContestLog

    var body: some View {
        let stats = PotaStats.compute(qsos: log.qsos, ownParks: [], now: Date(),
                                      myCall: log.station.callsign)
        if let line = EventSpread.line(states: stats.distinctStates, dx: stats.dxEntities) {
            VStack(alignment: .leading, spacing: 4) {
                Text(EventSpread.heading)
                    .font(.caption.weight(.bold))
                    .foregroundStyle(.secondary)
                Text(line)
                    .font(.caption.monospacedDigit())
                    .foregroundStyle(.secondary)
                    .help(EventSpread.help)
            }
        }
    }
}
