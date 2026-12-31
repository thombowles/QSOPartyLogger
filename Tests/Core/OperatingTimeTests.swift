import XCTest
@testable import QSOPartyLogger

final class OperatingTimeTests: XCTestCase {
    private func row(_ hhmm: String, day: Int = 1) -> QSO {
        let f = DateFormatter(); f.dateFormat = "yyyy-MM-dd HHmm"; f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_US_POSIX")
        return QSO(timestampUTC: f.date(from: "2026-11-0\(day) \(hhmm)")!, call: "W1AW", band: .m20, modeClass: .cw,
                   rawMode: "CW", rstSent: "599", rstRcvd: "599", myLoc: "NTX", theirLoc: "CT")
    }

    func testSweepstakesPackageExample() {
        let ss = OperatingTimeRule(maxMinutes: 24 * 60, minOffMinutes: 30)
        let counted = OperatingTime.compute(rows: [row("0100"), row("0114"), row("0145")], rule: ss)
        XCTAssertEqual(counted.offMinutes, 30)          // 0115 … 0144
        XCTAssertEqual(counted.operatedMinutes, 14)
        XCTAssertTrue(counted.outOfTimeRowIDs.isEmpty)
        let notOff = OperatingTime.compute(rows: [row("0100"), row("0114"), row("0144")], rule: ss)
        XCTAssertEqual(notOff.offMinutes, 0)            // 29 empty minutes count as operating
        XCTAssertEqual(notOff.operatedMinutes, 44)
    }

    func testWPXFAQExample() {
        let wpx = OperatingTimeRule(maxMinutes: 36 * 60, minOffMinutes: 60)
        XCTAssertEqual(OperatingTime.compute(rows: [row("0900"), row("1001")], rule: wpx).offMinutes, 60)
        XCTAssertEqual(OperatingTime.compute(rows: [row("0900"), row("1001")], rule: wpx).operatedMinutes, 0)
        XCTAssertEqual(OperatingTime.compute(rows: [row("0900"), row("1000")], rule: wpx).operatedMinutes, 60)
    }

    func testRowsPastTheLimitAreOutOfTime() {
        let rule = OperatingTimeRule(maxMinutes: 60, minOffMinutes: 30)
        let rows = [row("0000"), row("0030"), row("0100"), row("0101"), row("0300"), row("0301")]
        let r = OperatingTime.compute(rows: rows, rule: rule)
        XCTAssertEqual(r.outOfTimeRowIDs, Set([rows[3].id, rows[4].id, rows[5].id]))
        XCTAssertEqual(r.operatedMinutes, 60)           // the meter stops at the limit
        XCTAssertEqual(r.cutoff, rows[2].timestampUTC)  // the last row that still counted
    }

    func testEmptyAndSingleRow() {
        let rule = OperatingTimeRule(maxMinutes: 60, minOffMinutes: 30)
        XCTAssertEqual(OperatingTime.compute(rows: [], rule: rule), .zero)
        let one = OperatingTime.compute(rows: [row("0000")], rule: rule)
        XCTAssertEqual(one.operatedMinutes, 0)
        XCTAssertNil(one.cutoff)
    }

    func testCrossesMidnight() {
        let rule = OperatingTimeRule(maxMinutes: 24 * 60, minOffMinutes: 30)
        let r = OperatingTime.compute(rows: [row("2350"), row("0010", day: 2)], rule: rule)
        XCTAssertEqual(r.operatedMinutes, 20)
    }

    func testOffPeriodsAreTheEmptyMinutesBetweenTwoRows() {
        // SS package: rows at 0114 and 0145 → 0115–0144 is 30 empty minutes and counts as off time.
        let day = Date(timeIntervalSince1970: 1_793_491_200)   // 2026-11-01 00:00:00Z
        func at(_ hhmm: Int) -> Date { day.addingTimeInterval(TimeInterval((hhmm / 100) * 3600 + (hhmm % 100) * 60)) }
        let rows = [QSO(timestampUTC: at(0114), call: "A", band: .m20, modeClass: .cw, rawMode: "CW", rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: "KS"),
                    QSO(timestampUTC: at(0145), call: "B", band: .m20, modeClass: .cw, rawMode: "CW", rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: "KS"),
                    QSO(timestampUTC: at(0200), call: "C", band: .m20, modeClass: .cw, rawMode: "CW", rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: "KS")]
        let r = OperatingTime.compute(rows: rows, rule: OperatingTimeRule(maxMinutes: 1440, minOffMinutes: 30))
        XCTAssertEqual(r.offMinutes, 30)
        XCTAssertEqual(r.offPeriods, [OperatingTime.OffPeriod(start: at(0115), end: at(0144))])
        let short = OperatingTime.compute(rows: rows, rule: OperatingTimeRule(maxMinutes: 1440, minOffMinutes: 31))
        XCTAssertEqual(short.offPeriods, [], "0115–0144 is 30 minutes; a 31-minute rule does not count it")
    }

    /// `maxOffPeriods`: a sponsor that credits only so many breaks. The ARRL
    /// RTTY Roundup's page: "The log checking software will count the 2
    /// longest breaks in your log and use those as the 2 off-times.
    /// Additional breaks, and breaks shorter than 30 minutes are ignored." An
    /// ignored break is time on the air, like a gap under the minimum.
    func testOnlyTheLongestBreaksAreOffTimeWhereTheRuleCountsSome() {
        // Gaps of 39, 59 and 45 empty minutes, every one long enough to be off.
        // 0001-0039, 0101-0159 and 0201-0245; 19 and 13 empty minutes are no break at all.
        let rows = [row("0000"), row("0040"), row("0100"), row("0200"), row("0246"), row("0300")]
        let every = OperatingTime.compute(rows: rows, rule: OperatingTimeRule(maxMinutes: 1440, minOffMinutes: 30))
        XCTAssertEqual(every.offMinutes, 39 + 59 + 45)
        XCTAssertEqual(every.offPeriods.count, 3, "with no limit every break is off time")
        let two = OperatingTimeRule(maxMinutes: 1440, minOffMinutes: 30, maxOffPeriods: 2)
        let r = OperatingTime.compute(rows: rows, rule: two)
        XCTAssertEqual(r.offMinutes, 59 + 45, "the two longest; the 39-minute break is ignored")
        XCTAssertEqual(r.operatedMinutes, 40 + 20 + 14, "0000-0040 is on the air now, beside the short gaps")
        XCTAssertEqual(r.offPeriods.map(\.start), [rows[2].timestampUTC.addingTimeInterval(60),
                                                   rows[3].timestampUTC.addingTimeInterval(60)])
        XCTAssertEqual(r.operatedMinutes + r.offMinutes, 180 - 2, "first row to last, less one boundary minute per break")
    }

    /// "If you take several 30-minute off-times, even if they total 6 hours or
    /// more, only the first two will be counted toward the 6 hours of required
    /// off-time." Breaks of one length are taken in clock order.
    func testEqualBreaksAreCreditedInClockOrder() {
        let rows = [row("0000"), row("0031"), row("0102"), row("0133")]
        let r = OperatingTime.compute(rows: rows, rule: OperatingTimeRule(maxMinutes: 1440, minOffMinutes: 30, maxOffPeriods: 2))
        XCTAssertEqual(r.offMinutes, 60)
        XCTAssertEqual(r.offPeriods.count, 2)
        XCTAssertEqual(r.offPeriods.last?.end, rows[2].timestampUTC.addingTimeInterval(-60), "the third break is ignored")
        XCTAssertEqual(r.operatedMinutes, 31)
    }

    /// An ignored break counts toward the limit, so it moves the cutoff.
    func testAnIgnoredBreakCountsTowardTheLimit() {
        let rows = [row("0000"), row("0040"), row("0050"), row("0200"), row("0300"), row("0301")]
        // Breaks: 39 (0001-0039), 69 (0051-0159), 59 (0201-0259). One credited: the 69.
        let r = OperatingTime.compute(rows: rows, rule: OperatingTimeRule(maxMinutes: 110, minOffMinutes: 30, maxOffPeriods: 1))
        XCTAssertEqual(r.offMinutes, 69)
        XCTAssertEqual(r.outOfTimeRowIDs, [rows[5].id], "40 + 10 + 60 = 110 at 0300; 0301 is past it")
        XCTAssertEqual(r.cutoff, rows[4].timestampUTC)
    }

    func testMaxOffPeriodsDecodesAndDefaultsToEveryBreak() throws {
        let decoded = try JSONDecoder().decode(OperatingTimeRule.self, from: Data(
            #"{"maxMinutes":1440,"minOffMinutes":30,"maxOffPeriods":2}"#.utf8))
        XCTAssertEqual(decoded, OperatingTimeRule(maxMinutes: 1440, minOffMinutes: 30, maxOffPeriods: 2))
        let absent = try JSONDecoder().decode(OperatingTimeRule.self, from: Data(#"{"maxMinutes":1440,"minOffMinutes":30}"#.utf8))
        XCTAssertNil(absent.maxOffPeriods)
        XCTAssertEqual(absent, OperatingTimeRule(maxMinutes: 1440, minOffMinutes: 30))
        let encoded = String(decoding: try JSONEncoder().encode(absent), as: UTF8.self)
        XCTAssertFalse(encoded.contains("maxOffPeriods"), "an absent key stays absent")
    }

    /// Additive (Article 4): the RTTY Roundup is the one bundled contest that
    /// sets the key; every other one credits every break exactly as before.
    func testOnlyTheRTTYRoundupLimitsItsBreaks() {
        let limited = ContestCatalog.loadBundled(bundle: .main).filter { $0.operatingTime?.maxOffPeriods != nil }.map(\.id)
        XCTAssertEqual(limited, ["arrlrtty"])
    }

    /// Additive (Article 4): a v1 party may carry a limit, it reaches the model
    /// unchanged, and the three NAQPs are the bundled parties with a limit.
    func testAPartysLimitIsLoweredAndOnlyTheNAQPsHaveOne() throws {
        let url = try XCTUnwrap(Bundle.main.url(forResource: "wrt", withExtension: "json", subdirectory: "Parties"))
        var json = try XCTUnwrap(try JSONSerialization.jsonObject(with: Data(contentsOf: url)) as? [String: Any])
        json["operatingTime"] = ["maxMinutes": 600, "minOffMinutes": 30, "appliesTo": ["operator": "SINGLE-OP"]] as [String: Any]
        let limited = try PartyCatalog.decode(try JSONSerialization.data(withJSONObject: json))
        XCTAssertEqual(try PartyLowering.lower(limited).operatingTime,
                       OperatingTimeRule(maxMinutes: 600, minOffMinutes: 30, appliesTo: ["operator": "SINGLE-OP"]))
        XCTAssertEqual(Set(PartyCatalog.loadBundled().filter { $0.operatingTime != nil }.map(\.id)), ["naqpcw", "naqprtty", "naqpssb"])
        for party in PartyCatalog.loadBundled() { XCTAssertEqual(try PartyLowering.lower(party).operatingTime, party.operatingTime, party.id) }
    }

    /// `ContestDefinition.validate` refuses a rule with `minOffMinutes` below
    /// 1, but a rule built in code can still say 0: two rows a minute apart
    /// have no empty minute between them, and that must not become an
    /// inverted off period (start after end) — nor any off period at all.
    func testZeroEmptyMinutesNeverMakeAnOffPeriod() {
        let r = OperatingTime.compute(rows: [row("0100"), row("0101"), row("0102")], rule: OperatingTimeRule(maxMinutes: 60, minOffMinutes: 0))
        XCTAssertEqual(r.offPeriods, [])
        XCTAssertEqual(r.offMinutes, 0)
    }
}
