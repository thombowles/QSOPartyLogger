import SwiftUI

/// What Contest Setup says about the gaps between this app and the selected
/// contest's rules, as data so a test can read it.
///
/// It says as little as it can. A contest with a gap that moves the total gets
/// one quiet line, with the particulars in its tooltip; only a log the sponsor
/// will not take as it stands is worth an orange line of its own. Inferred
/// readings, stale sources and the rules' provenance are for whoever maintains
/// the contest file, and stay in that file and `docs/`.
struct ContestNotice: Equatable {

    struct Row: Identifiable, Equatable {
        let id: String
        let text: String
        /// Carries the tone where colour cannot.
        let systemImage: String
        let isWarning: Bool
        /// The tooltip. `nil` when the line already says everything.
        let help: String?
    }

    static let estimate = "Score is an estimate. The sponsor's final score may differ."

    /// Empty for a contest with nothing the operator needs to know.
    let rows: [Row]

    init(party: PartyDefinition) { self.init(caveats: party.caveats) }

    init(contest: ContestDefinition) { self.init(caveats: contest.caveats) }

    private init(caveats: [PartyDefinition.Caveat]) {
        var rows = caveats.filter { $0.kind == .exportBlocking }.enumerated().map { index, caveat in
            Row(id: "export.\(index)", text: caveat.summary,
                systemImage: "exclamationmark.triangle.fill", isWarning: true, help: nil)
        }
        let scoring = caveats.filter { $0.kind == .scoreAffecting }.map(\.summary)
        if !scoring.isEmpty {
            rows.append(Row(id: "estimate", text: Self.estimate, systemImage: "info.circle",
                            isWarning: false, help: scoring.joined(separator: "\n")))
        }
        self.rows = rows
    }
}
