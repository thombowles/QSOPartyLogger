import XCTest
@testable import QSOPartyLogger

/// ARRL November Sweepstakes, Phone — the bundled `arrlssssb.json`, for the
/// 2027 running. The sponsor writes one rules text for both weekends
/// ("ARRL November Sweepstakes Rules", Version 2.2, read verbatim
/// 2026-12-07; docs/research/arrlss_rules.md), and docs/research/gen_arrlss.py
/// writes both files from one template. So this file asserts the rules on the
/// phone file itself, and then that the two files differ in nothing but the
/// mode, the dates and the Cabrillo names.
///
/// `SweepstakesFixture` (rows, logs, the sponsor's template) lives in
/// ARRLSweepstakesCWTests.swift.
final class ARRLSweepstakesSSBTests: XCTestCase {

    private var fixture: SweepstakesFixture {
        get throws {
            SweepstakesFixture(contest: try SweepstakesFixture.bundled("arrlssssb"), modeClass: .phone, rawMode: "SSB")
        }
    }

    // MARK: The file

    func testBundledAndValid() throws {
        let c = try fixture.contest
        XCTAssertNoThrow(try c.validate())
        XCTAssertEqual(c.schemaVersion, 2)
        XCTAssertEqual(c.name, "ARRL November Sweepstakes, Phone")
        XCTAssertEqual(c.family, .domestic)
        XCTAssertEqual(c.sponsor, "ARRL")
        XCTAssertEqual(c.modeClasses, [.phone], "'Use only … Phone during the Phone weekend'")
        XCTAssertEqual(c.bands, [.m160, .m80, .m40, .m20, .m15, .m10],
                       "'Use only the 1.8, 3.5, 7, 14, 21, and 28 MHz bands'")
        XCTAssertEqual(c.sides.map(\.id), ["wve"])
        XCTAssertTrue(c.bonuses.isEmpty, "no bonus points")
        XCTAssertNil(c.scoreFactors, "no final-score multiplier")
        let notes = try XCTUnwrap(c.notes)
        for needle in ["Version 2.2", "fetched 2026-12-07", "verified: partial", "OPEN QUESTION 1:", "KNOWN LIMITATION 6:"] {
            XCTAssertTrue(notes.contains(needle), needle)
        }
        XCTAssertEqual(c.caveats.count, 6)
        for caveat in c.caveats {
            XCTAssertTrue(notes.contains(try XCTUnwrap(caveat.detail)), caveat.summary)
        }
    }

    func testTheTwinsDifferOnlyInModeDatesAndCabrilloNames() throws {
        let ssb = try fixture.contest
        let cw = try SweepstakesFixture.bundled("arrlsscw")
        XCTAssertNotEqual(cw.id, ssb.id)
        XCTAssertNotEqual(cw.name, ssb.name)
        XCTAssertNotEqual(cw.modeClasses, ssb.modeClasses)
        XCTAssertNotEqual(cw.schedule, ssb.schedule)
        XCTAssertNotEqual(cw.cabrillo.contest, ssb.cabrillo.contest)
        XCTAssertNotEqual(cw.cabrillo.categoryMode, ssb.cabrillo.categoryMode)
        // Everything else is one rules text, and must be one value.
        XCTAssertEqual(cw.family, ssb.family)
        XCTAssertEqual(cw.sponsor, ssb.sponsor)
        XCTAssertEqual(cw.bands, ssb.bands)
        XCTAssertEqual(cw.sides, ssb.sides)
        XCTAssertEqual(cw.exchange, ssb.exchange)
        // Each weekend reads its own call history file, through the same columns.
        XCTAssertEqual(cw.sources.callHistory?.fields, ssb.sources.callHistory?.fields)
        XCTAssertNotEqual(cw.sources.callHistory?.filePrefix, ssb.sources.callHistory?.filePrefix)
        XCTAssertEqual(cw.multipliers, ssb.multipliers)
        XCTAssertEqual(cw.points, ssb.points)
        XCTAssertEqual(cw.dupe, ssb.dupe)
        XCTAssertEqual(cw.pairing, ssb.pairing)
        XCTAssertEqual(cw.sideRules, ssb.sideRules)
        XCTAssertEqual(cw.operatingTime, ssb.operatingTime)
        XCTAssertEqual(cw.categories, ssb.categories)
        XCTAssertEqual(cw.tokenSets, ssb.tokenSets)
        XCTAssertEqual(cw.cqLabel, ssb.cqLabel)
        XCTAssertEqual(cw.notes, ssb.notes)
        XCTAssertEqual(cw.caveats, ssb.caveats)
        XCTAssertEqual(cw.cabrillo.location, ssb.cabrillo.location)
        XCTAssertEqual(cw.cabrillo.serialSequence, ssb.cabrillo.serialSequence)
        XCTAssertEqual(cw.cabrillo.transmitterColumn, ssb.cabrillo.transmitterColumn)
        XCTAssertEqual(cw.cabrillo.reportColumn, ssb.cabrillo.reportColumn)
        XCTAssertEqual(cw.cabrillo.submittable, ssb.cabrillo.submittable)
        XCTAssertEqual(cw.cabrillo.callEchoColumn, ssb.cabrillo.callEchoColumn)
    }

    // MARK: Sections

    func testEightyFiveSectionsAndTheIrregularOnes() throws {
        let c = try fixture.contest
        let sections = try XCTUnwrap(c.tokenSet(id: "sections"))
        XCTAssertEqual(sections.tokens.count, 85, "'These are the names of the 85 W/VE sections'")
        XCTAssertEqual(Set(sections.tokens.map(\.abbr)).count, 85)
        let irregular = ["TER": "Territories", "GH": "Ontario Golden Horseshoe", "PAC": "Pacific", "MDC": "Maryland-DC",
                         "NLI": "New York City-Long Island", "EB": "East Bay", "ONN": "Ontario North", "VI": "US Virgin Islands"]
        for (abbr, name) in irregular {
            XCTAssertEqual(sections.token(for: abbr)?.name, name, abbr)
        }
        for bad in ["TX", "NY", "YT", "NT", "NU", "MAR", "GTA", "DX"] {
            XCTAssertFalse(sections.accepts(bad), bad)
        }
        XCTAssertEqual(c.multipliers.map(\.id), ["section"])
        XCTAssertEqual(c.multipliers[0].roster, "sections")
        XCTAssertEqual(c.multipliers[0].counting, ["wve": .once])
    }

    // MARK: Exchange

    func testExchangeAndReceivedElementValidation() throws {
        let c = try fixture.contest
        XCTAssertEqual(c.receivedElements(for: "wve").map(\.id), ["serial", "precedence", "check", "section"])
        // Five pieces are sent, "your call sign" third; the call column the
        // Cabrillo line already has stands for it.
        XCTAssertEqual(c.sentElements(for: "wve").map(\.id), ["serial", "precedence", "call", "check", "section"])
        XCTAssertEqual(c.sentElements(for: "wve").map(\.kind), [.serial, .precedence, .callEcho, .check, .token])
        XCTAssertFalse(c.cabrillo.callEchoColumn)
        XCTAssertFalse(c.exchange.contains { $0.kind == .rst }, "no signal report in a Sweepstakes exchange")
        XCTAssertEqual(c.exchange.filter { $0.kind != .callEcho }.map(\.fixed), [false, true, true, true])

        func value(_ raw: String, _ id: String) -> [String]? {
            guard let element = c.exchange.first(where: { $0.id == id }) else { return nil }
            return try? ExchangeValidator.validate(raw, element: element, contest: c, side: "wve").get()
        }
        // The rules' own contact: "W1AW 123 A W9JJ 79 CT" / "43 M W1AW 31 CT".
        XCTAssertEqual(value("123", "serial"), ["123"])
        XCTAssertEqual(value("043", "serial"), ["43"])
        for bad in ["0", "", "4E", "123456"] { XCTAssertNil(value(bad, "serial"), bad) }

        for letter in ["Q", "A", "B", "U", "M", "S"] { XCTAssertEqual(value(letter, "precedence"), [letter]) }
        for bad in ["C", "D", "MS", "", "5"] { XCTAssertNil(value(bad, "precedence"), bad) }

        // The package: "(e.g., ‘02’ for 2002)" — exactly two digits, as sent.
        XCTAssertEqual(value("02", "check"), ["02"])
        XCTAssertEqual(value("05", "check"), ["05"])
        XCTAssertEqual(value("79", "check"), ["79"])
        for bad in ["2", "002", "2002", "O2", ""] { XCTAssertNil(value(bad, "check"), bad) }

        for good in ["CT", "STX", "TER", "GH", "PAC", "nli"] { XCTAssertEqual(value(good, "section"), [good.uppercased()]) }
        for bad in ["TX", "MAR", "GTA", "NT", "DX", "G", ""] { XCTAssertNil(value(bad, "section"), bad) }
    }

    func testSentPrecedenceIsDerivedForEveryCategoryRowInTheRules() throws {
        let f = try fixture
        let rows: [(StationProfile.CategoryOperator, StationProfile.CategoryAssisted, StationProfile.CategoryPower,
                    StationProfile.CategoryStation, String?, String)] = [
            (.singleOp, .nonAssisted, .qrp, .fixed, "Q", "Single Operator, QRP"),
            (.singleOp, .nonAssisted, .low, .fixed, "A", "Single Operator, Low Power"),
            (.singleOp, .nonAssisted, .high, .fixed, "B", "Single Operator, High Power"),
            (.singleOp, .assisted, .qrp, .fixed, "U", "Single Operator Unlimited, QRP"),
            (.singleOp, .assisted, .low, .fixed, "U", "Single Operator Unlimited, Low Power"),
            (.singleOp, .assisted, .high, .fixed, "U", "Single Operator Unlimited, High Power"),
            (.multiOp, .assisted, .low, .fixed, "M", "Multioperator, Low Power"),
            (.multiOp, .assisted, .high, .fixed, "M", "Multioperator, High Power"),
            (.multiOp, .assisted, .high, .school, "S", "School Club"),
            (.multiOp, .assisted, .qrp, .fixed, nil, "not a category: Multioperator QRP"),
            (.checklog, .nonAssisted, .low, .fixed, nil, "a checklog sends nothing"),
        ]
        for (op, assisted, power, station, expected, name) in rows {
            XCTAssertEqual(f.derivedPrecedence(op, assisted, power, station: station), expected, name)
        }
        XCTAssertEqual(f.contest.exchange[1].derived?.table.count, 9)
        XCTAssertEqual(f.contest.categories.allowedStations, ["FIXED", "SCHOOL"])
        XCTAssertEqual(f.contest.categories.allowedTransmitters, ["ONE"])
        XCTAssertEqual(f.contest.categories.allowedOverlays, [])
    }

    // MARK: Messages

    func testTheExchangeMessageCarriesTheCallBetweenPrecedenceAndCheck() throws {
        let f = try fixture
        // The phone weekend sends the same five pieces: the default message
        // keys the number and then {EXCH}, which is the precedence the
        // category derives, the station's own call, the check and the section.
        XCTAssertEqual(MessageSets.defaults(for: f.contest, sideID: "wve").searchPounce[1], "{SERIAL} {EXCH}")
        let form = ContestEntryForm(contest: f.contest, sideID: "wve")
        XCTAssertEqual(form.exchangeMacro(log: f.entrant(.singleOp, .nonAssisted, .low, callsign: "KE5CW")), "A KE5CW 71 NTX")
        XCTAssertEqual(form.exchangeMacro(log: f.entrant(.multiOp, .assisted, .high, callsign: "W1AW", check: "38", section: "CT")),
                       "M W1AW 38 CT", "the sponsor's template station: 'W1AW 1 M 38 CT'")
    }

    // MARK: Points, multipliers, dupes

    func testTwoPointsPerContactAndSectionsOncePerContest() throws {
        let f = try fixture
        XCTAssertEqual(f.contest.points.map(\.points), [2], "'Each contact counts for two (2) points'")
        let s = f.score([
            f.qso("W9JJ", section: "IL", minutes: 0, band: .m15),
            // Illinois again, from another station, on another band: points, no multiplier.
            f.qso("K9ZZZ", section: "IL", minutes: 1, band: .m10),
            f.qso("VE3XYZ", section: "GH", minutes: 2, band: .m10),
        ])
        XCTAssertEqual(s.validQSOs, 3)
        XCTAssertEqual(s.qsoPoints, 6)
        XCTAssertEqual(s.multiplierCount, 2, "a per-band count would say 3")
        XCTAssertEqual(s.multiplierKeys, [.init(classID: "section", value: "IL", scope: ""),
                                          .init(classID: "section", value: "GH", scope: "")])
        XCTAssertEqual(s.total, 12)
    }

    func testEachStationOnceRegardlessOfBand() throws {
        let f = try fixture
        XCTAssertEqual(f.contest.dupe, DupeRule(scope: .contest, locationSensitive: false))
        let first = f.qso("W9JJ", section: "IL", minutes: 0, band: .m20)
        let secondBand = f.qso("W9JJ", section: "IL", minutes: 30, band: .m80, serial: "200")
        let s = f.score([first, secondBand])
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertEqual(s.dupeRowIDs, [secondBand.id], "'Each station may be contacted only once, regardless of band'")
        XCTAssertEqual(s.qsoPoints, 2)
        XCTAssertEqual(s.multiplierCount, 1)
    }

    // MARK: Scope and mode

    func testADXStationIsOutOfScope() throws {
        let f = try fixture
        let dx = f.qso("G4ABC", section: "CT", minutes: 0)
        let sable = f.qso("CY0S", section: "NS", minutes: 1)
        let pr = f.qso("KP4AA", section: "PR", minutes: 2)
        let s = f.score([dx, sable, pr])
        XCTAssertEqual(s.outOfScopeRowIDs, [dx.id, sable.id],
                       "'W/VE stations may only contact other W/VE stations for contest credit'")
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertEqual(s.qsoPoints, 2)
        XCTAssertEqual(s.workedValues(classID: "section"), ["PR"])
        XCTAssertEqual(s.invalidModeCount, 0)
    }

    func testCWIsInvalidInThePhoneWeekendRatherThanZeroPoint() throws {
        let f = try fixture
        let cw = f.qso("W9JJ", section: "IL", minutes: 0, modeClass: .cw, rawMode: "CW")
        let digital = f.qso("K1ABC", section: "EMA", minutes: 1, modeClass: .digital, rawMode: "FT8")
        let phone = f.qso("W9JJ", section: "IL", minutes: 2)
        let s = f.score([cw, digital, phone])
        XCTAssertEqual(s.invalidModeCount, 2, "'Use only … Phone during the Phone weekend'")
        XCTAssertEqual(s.invalidRowIDs, [cw.id, digital.id])
        XCTAssertNil(s.pointsByRowID[cw.id])
        XCTAssertEqual(s.validQSOs, 1)
        XCTAssertEqual(s.dupeCount, 0)
        XCTAssertEqual(s.qsoPoints, 2)
        XCTAssertEqual(s.workedValues(classID: "section"), ["IL"], "an invalid row's section is no multiplier")
    }

    // MARK: 24 of 30 hours

    func testTheSponsorsOffTimeExample() throws {
        let f = try fixture
        XCTAssertEqual(f.contest.operatingTime, OperatingTimeRule(maxMinutes: 1440, minOffMinutes: 30))
        let day = SweepstakesFixture.utc("2027-11-21T00:00:00Z")
        func rows(_ hhmm: [Int]) -> [QSO] {
            hhmm.enumerated().map { i, t in
                f.qso(SweepstakesFixture.call(i), section: "CT", minutes: (t / 100) * 60 + t % 100, from: day)
            }
        }
        // "If your last QSO before the break is at 0114, then the next QSO should not resume until 0145 or later."
        let thirty = rows([100, 114, 145])
        var s = f.score(thirty)
        XCTAssertEqual(s.offMinutes, 30)
        XCTAssertEqual(s.operatedMinutes, 14)
        let text = CabrilloExporter.export(log: f.log(thirty), contest: f.contest, score: s)
        XCTAssertTrue(text.components(separatedBy: "\n").contains("OFFTIME: 2027-11-21 0115 2027-11-21 0144"), text)
        // "The period of 0115 to 0143 is 29 empty minutes and will not count as off time at all".
        s = f.score(rows([100, 114, 144]))
        XCTAssertEqual(s.offMinutes, 0)
        XCTAssertEqual(s.operatedMinutes, 44)
        // Two breaks, each credited: 0100, 0114 | 0145, 0200 | 0300.
        s = f.score(rows([100, 114, 145, 200, 300]))
        XCTAssertEqual(s.offMinutes, 30 + 59)
        XCTAssertEqual(s.operatedMinutes, 14 + 15)
    }

    func testContactsAfterTwentyFourHoursAreUnscoredAndStillExported() throws {
        let f = try fixture
        // Twelve hours on, a 90-minute break, twelve hours on, then two more.
        var rows = (0...36).map { f.qso(SweepstakesFixture.call($0), section: "CT", minutes: $0 * 20) }           // 0 … 720
        rows += (0...36).map { f.qso(SweepstakesFixture.call(37 + $0), section: "CT", minutes: 811 + $0 * 20) }   // 811 … 1531
        let late = [f.qso("VE3XYZ", section: "GH", minutes: 1532), f.qso("KL7AA", section: "AK", minutes: 1540)]
        rows += late
        let s = f.score(rows)
        XCTAssertEqual(s.offMinutes, 90, "minutes 721 through 810")
        XCTAssertEqual(s.operatedMinutes, 1440)
        XCTAssertEqual(s.outOfTimeRowIDs, Set(late.map(\.id)),
                       "'Contacts logged after 24 hours of operation will not be counted toward the final score'")
        XCTAssertEqual(s.validQSOs, 74)
        XCTAssertEqual(s.qsoPoints, 148)
        XCTAssertEqual(s.workedValues(classID: "section"), ["CT"])
        XCTAssertEqual(s.total, 148)

        // "there is no penalty for including those contacts in a submitted log"
        let lines = CabrilloExporter.export(log: f.log(rows), contest: f.contest, score: s).components(separatedBy: "\n")
        XCTAssertEqual(lines.filter { $0.hasPrefix("QSO: ") }.count, 76)
        XCTAssertTrue(lines.contains { $0.hasPrefix("QSO: ") && $0.contains(" VE3XYZ ") })
        XCTAssertTrue(lines.contains { $0.hasPrefix("QSO: ") && $0.contains(" KL7AA ") })
        XCTAssertEqual(lines.filter { $0.hasPrefix("OFFTIME: ") }.count, 1)
        XCTAssertTrue(lines.contains("CLAIMED-SCORE: 148"))
    }

    // MARK: Schedule

    func testScheduleIsTheThirdFullWeekendOfNovember2027() throws {
        let c = try fixture.contest
        let windows = try XCTUnwrap(c.schedule)
        XCTAssertEqual(windows.count, 1)
        // Calendar: "SS Phone … Nov 20-22" (2027). "Begins 2100 UTC Saturday
        // and runs through 0259 UTC Monday" — the end is the first instant after.
        XCTAssertEqual(windows[0].start, SweepstakesFixture.utc("2027-11-20T21:00:00Z"))
        XCTAssertEqual(windows[0].end, SweepstakesFixture.utc("2027-11-22T03:00:00Z"))
        XCTAssertEqual(windows[0].end.timeIntervalSince(windows[0].start), 30 * 3600, "'the 30-hour period'")
        var utc = Calendar(identifier: .gregorian)
        utc.timeZone = TimeZone(identifier: "UTC")!
        XCTAssertEqual(utc.component(.weekday, from: windows[0].start), 7, "Saturday")
        XCTAssertEqual(utc.component(.weekday, from: windows[0].end), 2, "Monday")
        // Two weeks to the minute after the CW weekend: first and third full weekends.
        let cw = try XCTUnwrap(SweepstakesFixture.bundled("arrlsscw").schedule)
        XCTAssertEqual(windows[0].start.timeIntervalSince(cw[0].start), 14 * 86400)
        XCTAssertEqual(windows[0].end.timeIntervalSince(cw[0].end), 14 * 86400)
    }

    // MARK: Cabrillo

    func testCabrilloHeaderAndTheSponsorsTemplateLines() throws {
        let f = try fixture
        XCTAssertEqual(f.contest.cabrillo.contest, "ARRL-SS-SSB")
        XCTAssertEqual(f.contest.cabrillo.location, .section)
        XCTAssertEqual(f.contest.cabrillo.categoryMode, "SSB")

        let log = f.templateLog()
        let score = ScoreEngine.score(log: log, contest: f.contest)
        XCTAssertEqual(score.validQSOs, 5)
        let lines = CabrilloExporter.export(log: log, contest: f.contest, score: score).components(separatedBy: "\n")
        // The sponsor's Multioperator Phone template header.
        for header in ["CONTEST: ARRL-SS-SSB", "CALLSIGN: W1AW", "LOCATION: CT", "CATEGORY-OPERATOR: MULTI-OP",
                       "CATEGORY-TRANSMITTER: ONE", "CATEGORY-ASSISTED: ASSISTED", "CATEGORY-BAND: ALL",
                       "CATEGORY-POWER: HIGH", "CATEGORY-MODE: SSB", "CATEGORY-STATION: FIXED", "CLAIMED-SCORE: 50"] {
            XCTAssertTrue(lines.contains(header), header)
        }
        // "B= Mode. In the CW Sweepstakes, use CW; in the Phone Sweepstakes, use PH."
        XCTAssertEqual(lines.filter { $0.hasPrefix("QSO: ") }.map(SweepstakesFixture.collapsed),
                       SweepstakesFixture.templateLines(mode: "PH"))
        XCTAssertEqual(SweepstakesFixture.templateLines(mode: "PH")[4],
                       "QSO: 14000 PH 2009-11-07 2106 W1AW 5 M 38 CT K5AF 10 A 60 STX")
        // Fourteen fields after "QSO:", with the call echo declared: the element writes no column of its own.
        XCTAssertTrue(f.contest.exchange.contains { $0.id == "call" && $0.kind == .callEcho })
        for line in lines where line.hasPrefix("QSO: ") {
            XCTAssertEqual(SweepstakesFixture.collapsed(line).split(separator: " ").count - 1, 14, line)
        }
        let pad = { (n: Int) in String(repeating: " ", count: n) }
        XCTAssertEqual(CabrilloExporter.qsoLine(log.qsos[4], myCall: "W1AW", contest: f.contest, side: "wve"),
                       "QSO: 14000 PH 2009-11-07 2106 W1AW" + pad(10) + "5" + pad(4) + "M 38 CT" + pad(2)
                           + "K5AF" + pad(10) + "10" + pad(3) + "A 60 STX")
        // A lower-sideband contact is the same PH.
        let lsb = f.qso("K8MM", section: "MI", from: SweepstakesFixture.templateDay, band: .m80, freqKHz: 3850, rawMode: "LSB")
        XCTAssertTrue(CabrilloExporter.qsoLine(lsb, myCall: "W1AW", contest: f.contest, side: "wve").hasPrefix("QSO:  3850 PH "))
        // KNOWN LIMITATION 6: an FM row is written FM, where the sponsor's key says PH.
        let fm = f.qso("K8MM", section: "MI", from: SweepstakesFixture.templateDay, band: .m10, freqKHz: 29600, rawMode: "FM")
        XCTAssertTrue(CabrilloExporter.qsoLine(fm, myCall: "W1AW", contest: f.contest, side: "wve").hasPrefix("QSO: 29600 FM "))
    }

    func testCategoryModeIsPinnedEvenForAnEmptyLog() throws {
        let f = try fixture
        let text = CabrilloExporter.export(log: f.log([]), contest: f.contest, score: .init())
        XCTAssertTrue(text.components(separatedBy: "\n").contains("CATEGORY-MODE: SSB"), text)
    }

    // MARK: What a station sends, offered

    func testTheCallHistoryFileIsTheCommunitysSSSSBFile() throws {
        let source = try XCTUnwrap(try fixture.contest.sources.callHistory)
        XCTAssertEqual(source.filePrefix, "SSSSB")
        XCTAssertEqual(source.token, "SSSSB")
        XCTAssertEqual(source.kind, .n1mm)
        XCTAssertEqual(source.fields, ["section": ["Sect"], "check": ["CK"]])
        XCTAssertTrue(source.claims(fileNamed: "SSSSB_002.txt"))
        XCTAssertFalse(source.claims(fileNamed: "SSCW.txt"), "the CW weekend has its own file")
    }

    /// Rows in the shape of `SSSSB_002.txt` (listed 2026-11-19;
    /// `docs/research/n1mm_contest_callhistory_verify.json`): checks
    /// zero-padded, the precedence column empty.
    func testCheckAndSectionAreOfferedAndTheNumberAndPrecedenceNeverAre() throws {
        let contest = try fixture.contest
        let form = ContestEntryForm(contest: contest, sideID: "wve")
        let file = CallHistoryFile.parse("""
        !!Order!!,Call,Sect,State,CK,Exch1,
        # SSSSB
        K5NA,STX,TX,72,
        W1AW,CT,CT,03,
        VE3EJ,ONE,ON,85,
        """)
        XCTAssertTrue(try XCTUnwrap(contest.sources.callHistory).isDeclared(inCommentTokens: file.tokens))
        func offers(_ call: String, index: StationMemory.Index = .empty) -> [String: ContestPrefill.Offer] {
            ContestPrefill.offers(call: call, form: form, log: [], index: index, callHistory: file)
        }
        XCTAssertEqual(offers("K5NA"), [
            "check": .init(value: "72", source: .callHistory),
            "section": .init(value: "STX", source: .callHistory),
        ])
        XCTAssertEqual(offers("W1AW"), [
            "check": .init(value: "03", source: .callHistory),
            "section": .init(value: "CT", source: .callHistory),
        ])
        XCTAssertEqual(offers("VE3EJ")["section"], .init(value: "ONE", source: .callHistory))

        // The CW weekend two weeks earlier: its section carries over, its
        // check does not — the Phone file supplies that.
        let cwWeekend = StationMemory.Index(byCall: ["K5NA": [StationMemory.ArchiveEntry(
            call: "K5NA", theirLoc: "", partyID: "arrlsscw", year: 2027,
            timestampUTC: Date(timeIntervalSince1970: 1_825_000_000), isCountyOfItsParty: false,
            rcvd: ["serial": "40", "precedence": "A", "check": "61", "section": "NTX"])]])
        XCTAssertEqual(offers("K5NA", index: cwWeekend), [
            "check": .init(value: "72", source: .callHistory),
            "section": .init(value: "NTX", source: .archive(partyID: "arrlsscw", year: 2027)),
        ])
        XCTAssertNil(offers("K5NA", index: cwWeekend)["precedence"])
        XCTAssertNil(offers("K5NA", index: cwWeekend)["serial"])
    }
}
