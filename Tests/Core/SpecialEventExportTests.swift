import XCTest
@testable import QSOPartyLogger

/// What a Special Event Station log writes to ADIF. The definitions are
/// ADIF 3.1.4's, read verbatim (docs/research/specialevent/SOURCES.md):
/// `STATION_CALLSIGN` is "the logging station's callsign (the callsign used
/// over the air)" — the event's — and `OPERATOR` is "the logging operator's
/// callsign" — the person. The station facts on every record are what the
/// example event asks of its loggers: "ALL station data in every QSO line
/// (such as county, grid square, CQ/ITU zones, etc.)".
final class SpecialEventExportTests: XCTestCase {

    private var contest: ContestDefinition {
        get throws { try XCTUnwrap(ContestCatalog.contest(id: "specialevent")) }
    }

    /// W1AW/5 operated by KE5CW from Potter County TX, DM95, CQ 4, ITU 7.
    private func log(_ configure: (inout StationProfile) -> Void = { _ in }) -> ContestLog {
        let station = ExportFixtures.station {
            $0.callsign = "W1AW/5"
            $0.operators = "KE5CW"
            $0.county = "POTTER"
            $0.gridLocator = "DM95"
            $0.cqZone = "4"
            $0.ituZone = "7"
            configure(&$0)
        }
        var log = ContestLog(partyID: "specialevent", station: station,
                             myLocation: .outOfState(location: ""))
        log.eventName = "WAS-250"
        var first = ExportFixtures.row(1, call: "K1ABC", my: "", their: "")
        first.theirState = "ME"
        first.notes = "first one"
        let second = ExportFixtures.row(2, call: "VE3XYZ", band: .m40, mode: .phone,
                                        freq: 7_180, my: "", their: "")
        log.qsos = [first, second]
        return log
    }

    private func records(_ text: String) -> [String] {
        text.components(separatedBy: "<eoh>\n\n").last!
            .components(separatedBy: "<eor>\n").filter { !$0.isEmpty }
    }

    private func count(_ needle: String, in haystack: String) -> Int {
        haystack.components(separatedBy: needle).count - 1
    }

    func testEveryRecordNamesBothCallsAndTheStation() throws {
        let text = AdifExporter.export(log: log(), contest: try contest)
        let records = records(text)
        XCTAssertEqual(records.count, 2)
        for record in records {
            for field in ["<station_callsign:6>W1AW/5 ", "<operator:5>KE5CW ",
                          "<my_state:2>TX ", "<my_cnty:9>TX,POTTER ",
                          "<my_gridsquare:4>DM95 ", "<my_cq_zone:1>4 ", "<my_itu_zone:1>7 "] {
                XCTAssertEqual(count(field, in: record), 1, "\(field) in \(record)")
            }
        }
    }

    /// The contact's own data still rides: the state copied on the air and
    /// the note.
    func testTheContactsStateAndNoteAreWritten() throws {
        let records = records(AdifExporter.export(log: log(), contest: try contest))
        XCTAssertTrue(records[0].contains("<state:2>ME "))
        XCTAssertTrue(records[0].contains("<comment:9>first one "))
        XCTAssertFalse(records[1].contains("<state:"))
        XCTAssertFalse(records[1].contains("<comment:"))
    }

    /// ADIF: `CONTEST_ID` is a "QSO Contest Identifier". A special event is
    /// not a contest, and the file goes to the event's coordinator and on to
    /// LoTW — a made-up identifier has no business there.
    func testNoContestID() throws {
        XCTAssertFalse(AdifExporter.export(log: log(), contest: try contest).contains("<contest_id"))
    }

    func testOperatorIsNeverTheEventCall() throws {
        XCTAssertFalse(AdifExporter.export(log: log(), contest: try contest).contains("<operator:6>W1AW/5"))
    }

    func testEmptyStationFactsAreOmitted() throws {
        let text = AdifExporter.export(log: log {
            $0.county = ""; $0.gridLocator = ""; $0.cqZone = ""; $0.ituZone = ""
        }, contest: try contest)
        for name in ["<my_cnty", "<my_gridsquare", "<my_cq_zone", "<my_itu_zone"] {
            XCTAssertFalse(text.contains(name), name)
        }
        XCTAssertEqual(count("<my_state:2>TX ", in: text), 2)
    }

    /// A county means nothing without its state — `MY_CNTY` is `ST,County`.
    func testACountyWithoutAStateIsNotWritten() throws {
        let text = AdifExporter.export(log: log { $0.stateProvince = "" }, contest: try contest)
        XCTAssertFalse(text.contains("<my_cnty"))
        XCTAssertFalse(text.contains("<my_state"))
    }

    /// `MY_STATE` is a primary administrative subdivision — "e.g. US State,
    /// JA Island, VE Province" — so a Canadian event station's province is
    /// written. `MY_CNTY`'s banked format is the U.S. Counties row's
    /// ("<Two-letter state abbr.> COMMA <county name>"), so a county typed
    /// under a province is not; and free text that is neither is trusted
    /// for nothing.
    func testAProvinceIsMyStateAndCarriesNoCounty() throws {
        let province = AdifExporter.export(log: log { $0.stateProvince = "on" }, contest: try contest)
        XCTAssertEqual(count("<my_state:2>ON ", in: province), 2)
        XCTAssertFalse(province.contains("<my_cnty"))
        let prose = AdifExporter.export(log: log { $0.stateProvince = "Bavaria" }, contest: try contest)
        XCTAssertFalse(prose.contains("<my_state"))
        XCTAssertFalse(prose.contains("<my_cnty"))
        XCTAssertEqual(count("<my_gridsquare:4>DM95 ", in: prose), 2)
    }

    /// ADIF: `MY_CQ_ZONE` is a PositiveInteger "in the range 1 to 40
    /// (inclusive)", `MY_ITU_ZONE` "1 to 90 (inclusive)". The Setup fields
    /// are free text, so the export writes a zone only when it is one — as
    /// the number, not as typed — and leaves anything else out rather than
    /// hand the coordinator a file an importer rejects.
    func testZonesAreWrittenOnlyWhenTheyAreZones() throws {
        let padded = AdifExporter.export(log: log { $0.cqZone = "04"; $0.ituZone = " 7 " }, contest: try contest)
        XCTAssertEqual(count("<my_cq_zone:1>4 ", in: padded), 2)
        XCTAssertEqual(count("<my_itu_zone:1>7 ", in: padded), 2)
        let edges = AdifExporter.export(log: log { $0.cqZone = "40"; $0.ituZone = "90" }, contest: try contest)
        XCTAssertEqual(count("<my_cq_zone:2>40 ", in: edges), 2)
        XCTAssertEqual(count("<my_itu_zone:2>90 ", in: edges), 2)
        for (cq, itu) in [("41", "91"), ("0", "0"), ("FOUR", "ZONE 7"), ("-4", "7.5")] {
            let text = AdifExporter.export(log: log { $0.cqZone = cq; $0.ituZone = itu }, contest: try contest)
            XCTAssertFalse(text.contains("<my_cq_zone"), cq)
            XCTAssertFalse(text.contains("<my_itu_zone"), itu)
        }
    }

    /// The export leaves out what it cannot write truthfully — and Contest
    /// Setup must say so by the field, from the same check, or the first
    /// person to notice a missing zone is the event's coordinator.
    func testSetupIsToldWhatTheExportWillLeaveOut() throws {
        func leftOut(_ configure: (inout StationProfile) -> Void) -> [String] {
            AdifExporter.EventFields.leftOut(self.log(configure).station)
        }
        XCTAssertEqual(leftOut { _ in }, [], "the fixture station exports whole")
        XCTAssertEqual(leftOut { $0.cqZone = "04"; $0.ituZone = " 7 " }, [], "a zone that normalises is fine")
        XCTAssertEqual(leftOut { $0.county = ""; $0.cqZone = ""; $0.ituZone = ""; $0.stateProvince = "" }, [],
                       "blank is the operator's choice, not a mistake")

        XCTAssertEqual(leftOut { $0.cqZone = "44" },
                       ["CQ zone “44” is not a number from 1 to 40 — the ADIF will leave it out."])
        XCTAssertEqual(leftOut { $0.ituZone = "ZONE 7" },
                       ["ITU zone “ZONE 7” is not a number from 1 to 90 — the ADIF will leave it out."])
        XCTAssertEqual(leftOut { $0.stateProvince = "Texas" },
                       ["State “TEXAS” is not a US state or Canadian province abbreviation — "
                        + "the ADIF will leave out the state and the county."])
        XCTAssertEqual(leftOut { $0.stateProvince = "Texas"; $0.county = "" },
                       ["State “TEXAS” is not a US state or Canadian province abbreviation — "
                        + "the ADIF will leave out the state."])
        XCTAssertEqual(leftOut { $0.stateProvince = "ON"; $0.county = "YORK" },
                       ["The county is written only under a US state — the ADIF will leave it out."])
        XCTAssertEqual(leftOut { $0.stateProvince = "" },
                       ["The county is written only under a US state — the ADIF will leave it out."])

        // And each sentence is true of the file.
        let text = AdifExporter.export(
            log: log { $0.stateProvince = "Texas"; $0.cqZone = "44" }, contest: try contest)
        XCTAssertFalse(text.contains("<my_state"))
        XCTAssertFalse(text.contains("<my_cnty"))
        XCTAssertFalse(text.contains("<my_cq_zone"))
        XCTAssertTrue(text.contains("<my_itu_zone:1>7 "))
    }

    /// A log with no operator named — nothing typed there — is never worse
    /// than every other log: the callsign stands for both.
    func testWithoutAnOperatorTheCallsignStands() throws {
        let text = AdifExporter.export(log: log { $0.operators = "" }, contest: try contest)
        XCTAssertEqual(count("<operator:6>W1AW/5 ", in: text), 2)
        XCTAssertEqual(count("<station_callsign:6>W1AW/5 ", in: text), 2)
    }

    /// The station's facts are an event log's. A party log with the same
    /// profile writes exactly what it wrote before: no county from the
    /// profile, no zones, and the operator is the station callsign.
    func testAPartyLogIgnoresTheStationFactsAndTheOperatorField() throws {
        let party = try ExportFixtures.party("ksqp")
        let station = ExportFixtures.station {
            $0.operators = "KE5CW N5XYZ"; $0.county = "POTTER"
            $0.gridLocator = "DM95"; $0.cqZone = "4"; $0.ituZone = "7"
        }
        var with = ContestLog(partyID: party.id, station: station, myLocation: .outOfState(location: "TX"))
        with.qsos = [ExportFixtures.row(1, call: "W0BH", my: "TX", their: party.counties[5].abbr)]
        var without = with
        without.station = ExportFixtures.station()
        XCTAssertEqual(AdifExporter.export(log: with, party: party),
                       AdifExporter.export(log: without, party: party))
    }

    func testByteIdenticalToTheFixture() throws {
        let actual = AdifExporter.export(log: log(), contest: try contest)
        let url = try XCTUnwrap(
            Bundle(for: Self.self).url(forResource: "specialevent-w1aw5", withExtension: "adi"),
            "missing fixture specialevent-w1aw5.adi")
        let expected = try String(contentsOf: url, encoding: .utf8)
        XCTAssertEqual(actual, expected)
        XCTAssertTrue(actual.utf8.elementsEqual(expected.utf8), "bytes differ")
    }
}
