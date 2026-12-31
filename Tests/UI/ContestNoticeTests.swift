import XCTest
@testable import QSOPartyLogger

/// Contest Setup's notice. A SwiftUI body cannot be asserted on, so what it
/// draws is decided in `ContestNotice` and pinned here: one quiet line when the
/// total may be off, an orange one only when the log cannot be sent as it is,
/// and nothing about how the rules were researched.
final class ContestNoticeTests: XCTestCase {

    private func party(_ id: String) throws -> PartyDefinition {
        try XCTUnwrap(PartyCatalog.party(id: id), "\(id) is not bundled")
    }

    /// Vermont was the operator's example: six bullets, two headings and a page
    /// of provenance. Its rules are all scored now, so it says nothing.
    func testVermontDrawsNothing() throws {
        XCTAssertTrue(ContestNotice(party: try party("vtqp")).rows.isEmpty)
    }

    func testAScoreGapDrawsOneQuietLine() throws {
        let contest = Self.contest(caveats: [.init(kind: .scoreAffecting, summary: "A score gap.", detail: nil)])
        let rows = ContestNotice(contest: contest).rows
        XCTAssertEqual(rows.map(\.text), [ContestNotice.estimate])
        XCTAssertEqual(rows.map(\.isWarning), [false])
        XCTAssertEqual(rows.first?.help, "A score gap.", "what is not scored is still one hover away")
        XCTAssertTrue(ContestNotice(party: try party("paqp")).rows.isEmpty, "its bonus station has a row in Setup instead")
    }

    /// Inferences, stale sources and cosmetic notes are the maintainer's.
    func testAContestWithOnlyMaintainersNotesDrawsNothing() throws {
        let okqp = try party("okqp")
        XCTAssertFalse(okqp.caveats.isEmpty)
        XCTAssertTrue(okqp.blockingCaveats.isEmpty)
        XCTAssertTrue(ContestNotice(party: okqp).rows.isEmpty)
        XCTAssertTrue(ContestNotice(party: try party("alqp")).rows.isEmpty, "nothing to say at all")
    }

    /// Field Day's entry is not the Cabrillo file, which an entrant must know.
    func testALogThatCannotBeSentAsItIsWarnsInOrangeFirst() throws {
        let rows = ContestNotice(contest: Self.contest(caveats: [
            .init(kind: .ruleInference, summary: "An inference.", detail: nil),
            .init(kind: .scoreAffecting, summary: "A score gap.", detail: nil),
            .init(kind: .scoreAffecting, summary: "Another.", detail: nil),
            .init(kind: .exportBlocking, summary: "An export gap.", detail: nil),
        ])).rows
        XCTAssertEqual(rows.map(\.text), ["An export gap.", ContestNotice.estimate])
        XCTAssertEqual(rows.map(\.isWarning), [true, false])
        XCTAssertEqual(rows.last?.help, "A score gap.\nAnother.")

        let fieldDay = try XCTUnwrap(ContestCatalog.contest(id: "arrlfd"))
        XCTAssertEqual(ContestNotice(contest: fieldDay).rows.first?.isWarning, true)
    }

    /// The rule for the whole catalogue: no party draws more than one line, none
    /// is orange without a log that cannot be sent, and ids never collide.
    func testNoBundledContestDrawsMoreThanItMust() {
        for party in PartyCatalog.loadBundled() {
            let rows = ContestNotice(party: party).rows
            XCTAssertEqual(rows.count, party.blockingCaveats.isEmpty ? 0 : 1, party.id)
            XCTAssertFalse(rows.contains(where: \.isWarning), party.id)
        }
        for contest in ContestCatalog.standalone() {
            let rows = ContestNotice(contest: contest).rows
            XCTAssertEqual(rows.filter(\.isWarning).count,
                           contest.caveats.filter { $0.kind == .exportBlocking }.count, contest.id)
            XCTAssertLessThanOrEqual(rows.count, 2, contest.id)
            XCTAssertEqual(Set(rows.map(\.id)).count, rows.count, contest.id)
        }
    }

    /// "Make sure anything noted here is concise and user-facing." Every line
    /// Setup can show, tooltips included: short, a whole sentence, and in the
    /// operator's words rather than the maintainer's.
    func testEveryLineIsShortAndInTheOperatorsWords() {
        let caveats = PartyCatalog.loadBundled().map { ($0.id, $0.blockingCaveats) }
            + ContestCatalog.standalone().map { ($0.id, $0.caveats.filter(\.kind.badges)) }
        for (id, lines) in caveats {
            XCTAssertLessThanOrEqual(lines.count, 5, id)
            for line in lines.map(\.summary) {
                XCTAssertLessThanOrEqual(line.count, 110, "\(id): \(line)")
                XCTAssertTrue(line.hasSuffix("."), "\(id): \(line)")
                for word in ["model", "entrant", "credited", "schema", "field", "\u{2014}", " - "] {
                    XCTAssertFalse(line.localizedCaseInsensitiveContains(word) && !line.contains("Field Day"),
                                   "\(id): '\(word)' in: \(line)")
                }
            }
        }
    }

    private static func contest(caveats: [PartyDefinition.Caveat]) -> ContestDefinition {
        ContestDefinition(
            id: "t-notice", name: "Test Contest", family: .dx, caveats: caveats,
            bands: [.m20], modeClasses: [.cw],
            sides: [Side(id: "all", label: "Everyone", predicate: .always, workedPredicate: .always)],
            exchange: [ExchangeElement(id: "rst", kind: .rst, sentBy: ["all": .init()])],
            multipliers: [], points: [PointRule(points: 1)], dupe: DupeRule(scope: .band),
            cabrillo: CabrilloSpec(contest: "TEST", location: .section))
    }
}
