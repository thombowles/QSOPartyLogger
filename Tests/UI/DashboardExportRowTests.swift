import XCTest
@testable import QSOPartyLogger

/// A dashboard row can export ADIF only when both halves are present: the
/// saved .qplog on disk to read, and the party's installed rules to render
/// county names and the contest id.
final class DashboardExportRowTests: XCTestCase {

    /// A special event row: listed with its contacts, no score in any cell,
    /// ADIF for the event's coordinator and no Cabrillo — it enters nothing.
    func testAnEventRowHasNoScoreAndNoCabrillo() {
        var event = row(fileAvailable: true, partyInstalled: true, scored: true)
        event.isEvent = true
        XCTAssertTrue(event.exportable, "ADIF is the file the coordinator needs")
        XCTAssertFalse(event.cabrilloExportable)
        XCTAssertFalse(event.scored, "zero points is not a score of zero")
        XCTAssertEqual(event.unscoredText, "—")
        XCTAssertTrue(event.unscoredHelp.contains("no score"))
        XCTAssertTrue(DashboardContestsSection.ContestRow.noCabrilloForEvents.contains("⌘E"),
                      "the refusal names the export that does apply, and its key")

        let party = row(fileAvailable: true, partyInstalled: true, scored: true)
        XCTAssertTrue(party.cabrilloExportable)
        XCTAssertTrue(party.scored, "the same figures on a party row are a score")
        XCTAssertEqual(party.unscoredText, "rules not installed")
    }

    private func row(
        fileAvailable: Bool, partyInstalled: Bool, scored: Bool = false
    ) -> DashboardContestsSection.ContestRow {
        let record = ContestRecord(
            partyID: "ksqp",
            year: 2026,
            callsign: "KE5CW",
            station: StationProfile(),
            myLocation: .inState(counties: ["SED"]),
            qsos: [],
            snapshot: scored
                ? ScoreSnapshot.best(for: ContestLog(partyID: "ksqp"))
                : ScoreSnapshot.countsOnly(log: ContestLog(partyID: "ksqp")),
            scoreOrigin: .computedNow,
            updatedAt: Date(timeIntervalSince1970: 1_788_013_920),
            sourceFileName: fileAvailable ? "2026-08-29 KSQP KE5CW.qplog" : nil
        )
        return DashboardContestsSection.ContestRow(
            record: record,
            partyName: "Kansas QSO Party",
            fileAvailable: fileAvailable,
            partyInstalled: partyInstalled
        )
    }

    func testExportableRequiresFileAndInstalledParty() {
        XCTAssertTrue(row(fileAvailable: true, partyInstalled: true).exportable)
        XCTAssertFalse(row(fileAvailable: false, partyInstalled: true).exportable)
        XCTAssertFalse(row(fileAvailable: true, partyInstalled: false).exportable)
        XCTAssertFalse(row(fileAvailable: false, partyInstalled: false).exportable)
    }
}
