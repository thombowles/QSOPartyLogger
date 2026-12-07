import XCTest
@testable import QSOPartyLogger

/// The log table's Sent and Rcvd columns for a contest that is its own
/// exchange spec: the row's exchange per the contest's elements — what the
/// log's side sends, what the sides it may work send — in send order, the
/// echoed call left out. Every contest is built in the test
/// (`OwnExchangeContests`).
final class ContestExchangeSummaryTests: XCTestCase {
    typealias C = OwnExchangeContests

    func testATwoSidedContestShowsEachSidesOwnElements() throws {
        let c = try C.dx()
        let worked = C.row("DL1AA", sent: ["rst": "599", "qth": "TX"], rcvd: ["rst": "599", "power": "100"])
        XCTAssertEqual(ExchangeSummary.sent(worked, contest: c, sideID: "na"), "599 TX")
        XCTAssertEqual(ExchangeSummary.received(worked, contest: c, sideID: "na"), "599 100")

        let back = C.row("K1ABC", sent: ["rst": "599", "power": "KW"], rcvd: ["rst": "579", "qth": "CT"])
        XCTAssertEqual(ExchangeSummary.sent(back, contest: c, sideID: "dx"), "599 KW")
        XCTAssertEqual(ExchangeSummary.received(back, contest: c, sideID: "dx"), "579 CT")

        let columns = ExchangeSummary.Columns(contest: c, sideID: "na")
        XCTAssertEqual(columns.sent, ["rst", "qth"])
        XCTAssertEqual(columns.received, ["rst", "power"], "only what the side it may work sends")
    }

    func testSidesThatSendDifferentThingsEachShowWhatTheySent() throws {
        let c = try C.tenMeter()
        let domestic = C.row("K1ABC", band: .m10, sent: ["rst": "599", "qth": "TX"], rcvd: ["rst": "599", "qth": "CT"])
        let foreign = C.row("DL1AA", band: .m10, sent: ["rst": "599", "qth": "TX"], rcvd: ["rst": "579", "serial": "12"])
        XCTAssertEqual(ExchangeSummary.received(domestic, contest: c, sideID: "na"), "599 CT")
        XCTAssertEqual(ExchangeSummary.received(foreign, contest: c, sideID: "na"), "579 12")
        XCTAssertEqual(ExchangeSummary.sent(domestic, contest: c, sideID: "na"), "599 TX")

        let mine = C.row("K1ABC", band: .m10, sent: ["rst": "59", "serial": "7"], rcvd: ["rst": "59", "qth": "CT"])
        XCTAssertEqual(ExchangeSummary.sent(mine, contest: c, sideID: "dx"), "59 7", "a DX entrant sends a number, no state")
        XCTAssertEqual(ExchangeSummary.Columns(contest: c, sideID: "na").received, ["rst", "serial", "qth"], "spec order")
    }

    func testASideThatSendsOnlyAReportShowsOnlyAReport() throws {
        let c = try C.oneSixty()
        let dx = C.row("DL1AA", band: .m160, sent: ["rst": "599", "sect": "NTX"], rcvd: ["rst": "599"])
        let domestic = C.row("K1ABC", band: .m160, sent: ["rst": "599", "sect": "NTX"], rcvd: ["rst": "599", "sect": "EMA"])
        XCTAssertEqual(ExchangeSummary.received(dx, contest: c, sideID: "na"), "599")
        XCTAssertEqual(ExchangeSummary.received(domestic, contest: c, sideID: "na"), "599 EMA")
        XCTAssertEqual(ExchangeSummary.sent(domestic, contest: c, sideID: "na"), "599 NTX")
    }

    func testASweepstakesExchangeReadsInSendOrderWithoutTheEchoedCall() throws {
        let c = try C.sweepstakes()
        let row = C.row("W1AW", sent: ["serial": "14", "prec": "A", "check": "71", "section": "NTX"],
                        rcvd: ["serial": "12", "prec": "B", "check": "38", "section": "CT"])
        XCTAssertEqual(ExchangeSummary.sent(row, contest: c, sideID: "all"), "14 A 71 NTX")
        XCTAssertEqual(ExchangeSummary.received(row, contest: c, sideID: "all"), "12 B 38 CT")
        let columns = ExchangeSummary.Columns(contest: c, sideID: "all")
        XCTAssertEqual(columns.sent, ["serial", "prec", "check", "section"], "no report, no call echo")
        XCTAssertEqual(columns.received, columns.sent)
        XCTAssertFalse(columns.sent(row).contains("W1AW"))
        XCTAssertFalse(columns.sent(row).contains("KE5CW"))
    }

    func testAFieldDayExchangeIsClassThenSection() throws {
        let c = try C.fieldDay()
        let row = C.row("W1AW", sent: ["class": "3A", "section": "NTX"], rcvd: ["class": "1H", "section": "EMA"])
        XCTAssertEqual(ExchangeSummary.sent(row, contest: c, sideID: "all"), "3A NTX")
        XCTAssertEqual(ExchangeSummary.received(row, contest: c, sideID: "all"), "1H EMA")
    }

    func testAnElementTheRowLacksDropsOutAndAnUndeclaredKeyIsNotShown() throws {
        let c = try C.sweepstakes()
        // As-received over FT8: nothing but a grid the contest does not declare.
        let bare = C.row("W1AW", sent: ["serial": "3", "prec": "A", "check": "71", "section": "NTX"],
                         rcvd: ["grid": "FN31", "section": "CT"])
        XCTAssertEqual(ExchangeSummary.received(bare, contest: c, sideID: "all"), "CT")
        let empty = C.row("W1AW", sent: [:], rcvd: [:])
        XCTAssertEqual(ExchangeSummary.sent(empty, contest: c, sideID: "all"), "")
    }

    func testAnUnknownSideReadsAsTheContestsLastSide() throws {
        let c = try C.dx()
        XCTAssertEqual(ExchangeSummary.Columns(contest: c, sideID: "outside"), ExchangeSummary.Columns(contest: c, sideID: "dx"))
    }

    // MARK: Who gets these columns

    func testOnlyAContestWithAnExchangeBeyondAReportIsItsOwnSpec() throws {
        XCTAssertNotNil(ContestEntryForm.ownExchange(contest: try C.sweepstakes(), sideID: "all"))
        XCTAssertNotNil(ContestEntryForm.ownExchange(contest: try C.dx(), sideID: "na"))
        XCTAssertNil(ContestEntryForm.ownExchange(contest: try C.reportOnly(), sideID: "all"))
        XCTAssertNil(ContestEntryForm.ownExchange(contest: nil, sideID: "all"), "a party: no standalone contest")
    }

    /// POTA and a special event keep the table they had: the bundled files
    /// are report-only, so nothing contest-shaped is built for them.
    func testTheBundledProgramLogsAreNotTheirOwnExchangeSpec() throws {
        for id in ["pota", "specialevent"] {
            let contest = try XCTUnwrap(ContestCatalog.contest(id: id), id)
            XCTAssertNil(ContestEntryForm.ownExchange(contest: contest, sideID: "all"), id)
        }
    }
}
