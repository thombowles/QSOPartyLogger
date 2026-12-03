import XCTest
@testable import QSOPartyLogger

/// What a contact logged in one open log becomes in another — the spec's
/// own example throughout: 19 September 2026, the Texas QSO Party in-state
/// with Washington's Salmon Run out-of-state
/// (docs/superpowers/specs/2026-12-02-linked-contest-copies-design.md).
final class ContactCopyTests: XCTestCase {

    private var tqp: PartyDefinition!
    private var warun: PartyDefinition!

    override func setUpWithError() throws {
        tqp = try XCTUnwrap(PartyCatalog.party(id: "tqp"))
        warun = try XCTUnwrap(PartyCatalog.party(id: "warun"))
    }

    private func utc(_ iso: String) -> Date { ISO8601DateFormatter().date(from: iso)! }
    /// Both parties on the air.
    private var bothOn: Date { utc("2026-09-19T18:00:00Z") }

    private func station(_ call: String = "KE5CW") -> StationProfile {
        var s = StationProfile()
        s.callsign = call
        return s
    }

    private func texasLog(counties: [String] = ["ANDE"], call: String = "KE5CW", qsos: [QSO] = []) -> ContestLog {
        ContestLog(partyID: "tqp", station: station(call), myLocation: .inState(counties: counties), qsos: qsos)
    }

    private func salmonLog(qsos: [QSO] = []) -> ContestLog {
        ContestLog(partyID: "warun", station: station(), myLocation: .outOfState(location: "TX"), qsos: qsos)
    }

    private func waRow(
        call: String = "K7ABC", county: String = "KING", band: Band = .m20,
        modeClass: ModeClass = .cw, rawMode: String = "CW",
        at date: Date? = nil, groupID: UUID = UUID()
    ) -> QSO {
        QSO(groupID: groupID, timestampUTC: date ?? bothOn, call: call, band: band, modeClass: modeClass,
            rawMode: rawMode, freqKHz: 14_035, rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: county)
    }

    /// The common question: this Salmon Run contact, into this Texas log.
    private func decide(
        _ rows: [QSO], into target: ContestLog? = nil, checkingDupes: Bool = true
    ) -> ContactCopy.Decision {
        ContactCopy.decide(
            contact: rows, source: salmonLog(qsos: rows), sourceParty: warun,
            target: target ?? texasLog(), targetParty: tqp, checkingDupes: checkingDupes
        )
    }

    private func copiedRows(_ decision: ContactCopy.Decision, file: StaticString = #filePath, line: UInt = #line) -> [QSO] {
        guard case .copy(let rows, _) = decision else {
            XCTFail("expected a copy, got \(decision)", file: file, line: line)
            return []
        }
        return rows
    }

    // MARK: The copy

    func testAWashingtonCountyBecomesWAInTheTexasLog() throws {
        let original = waRow()
        let decision = decide([original])
        guard case .copy(let rows, let state) = decision else { return XCTFail("expected a copy, got \(decision)") }
        XCTAssertEqual(state, "WA")
        let row = try XCTUnwrap(rows.first)
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(row.theirLoc, "WA")
        XCTAssertEqual(row.myLoc, "ANDE")
        XCTAssertEqual(row.call, "K7ABC")
        XCTAssertEqual(row.groupID, original.groupID)
        XCTAssertNotEqual(row.id, original.id)
        XCTAssertEqual(row.timestampUTC, bothOn)
        XCTAssertEqual(row.freqKHz, 14_035)
        XCTAssertEqual(row.rstSent, "599")
        XCTAssertEqual(row.rstRcvd, "599")
        XCTAssertNil(row.serialSent)
    }

    func testACountyLineTexanGetsOneRowPerSentCounty() {
        let original = waRow()
        let rows = copiedRows(decide([original], into: texasLog(counties: ["ANDE", "ANDR"])))
        XCTAssertEqual(rows.map(\.myLoc), ["ANDE", "ANDR"])
        XCTAssertEqual(Set(rows.map(\.groupID)), [original.groupID])
        XCTAssertEqual(Set(rows.map(\.id)).count, 2)
    }

    func testACountyLineOriginalInOneStateIsOneCopy() {
        let group = UUID()
        let decision = decide([waRow(county: "KING", groupID: group), waRow(county: "PIE", groupID: group)])
        guard case .copy(let rows, let state) = decision else { return XCTFail("expected a copy, got \(decision)") }
        XCTAssertEqual(rows.count, 1)
        XCTAssertEqual(state, "WA")
    }

    // MARK: Not a pair at all — silent

    func testAnInStateSourceIsNotApplicable() {
        let rows = [waRow()]
        let source = ContestLog(partyID: "warun", station: station(), myLocation: .inState(counties: ["KING"]), qsos: rows)
        XCTAssertEqual(
            ContactCopy.decide(contact: rows, source: source, sourceParty: warun, target: texasLog(), targetParty: tqp),
            .notApplicable
        )
    }

    func testAnOutOfStateTargetIsNotApplicable() {
        let target = ContestLog(partyID: "tqp", station: station(), myLocation: .outOfState(location: "OK"))
        XCTAssertEqual(decide([waRow()], into: target), .notApplicable)
    }

    func testADifferentStationIsNotApplicable() {
        XCTAssertEqual(decide([waRow()], into: texasLog(call: "W5XYZ")), .notApplicable)
    }

    func testANonCountyRowIsNotApplicable() {
        XCTAssertEqual(decide([waRow(county: "TX")]), .notApplicable)
    }

    // MARK: A pair, but this contact cannot go

    func testATargetThatNeedsASerialIsSkipped() throws {
        let cqp = try XCTUnwrap(PartyCatalog.party(id: "cqp"))
        XCTAssertTrue(cqp.exchangeIncludesSerial)
        let rows = [waRow()]
        let target = ContestLog(partyID: "cqp", station: station(), myLocation: .inState(counties: ["ALAM"]))
        XCTAssertEqual(
            ContactCopy.decide(contact: rows, source: salmonLog(qsos: rows), sourceParty: warun,
                               target: target, targetParty: cqp),
            .skip(.needsExchange(ExchangeElementID.serial))
        )
    }

    func testATargetThatNeedsANameIsSkipped() throws {
        let mnqp = try XCTUnwrap(PartyCatalog.party(id: "mnqp"))
        XCTAssertTrue(mnqp.exchangeIncludesName)
        let rows = [waRow()]
        let target = ContestLog(partyID: "mnqp", station: station(), myLocation: .inState(counties: ["AIT"]))
        XCTAssertEqual(
            ContactCopy.decide(contact: rows, source: salmonLog(qsos: rows), sourceParty: warun,
                               target: target, targetParty: mnqp),
            .skip(.needsExchange(ExchangeElementID.name))
        )
    }

    func testABandTheTargetDoesNotRunIsSkipped() {
        XCTAssertFalse(tqp.validBands.contains(.m60))
        XCTAssertEqual(decide([waRow(band: .m60)]), .skip(.bandNotRun(.m60)))
    }

    func testAnExcludedRawModeIsSkipped() throws {
        let okqp = try XCTUnwrap(PartyCatalog.party(id: "okqp"))
        XCTAssertTrue(okqp.excludedRawModes.contains("FT8"))
        let rows = [waRow(modeClass: .digital, rawMode: "FT8")]
        let target = ContestLog(partyID: "okqp", station: station(), myLocation: .inState(counties: ["ADA"]))
        XCTAssertEqual(
            ContactCopy.decide(contact: rows, source: salmonLog(qsos: rows), sourceParty: warun,
                               target: target, targetParty: okqp),
            .skip(.modeNotRun("FT8"))
        )
    }

    // MARK: The clock

    /// 0300Z on the 20th: Texas closed at 0200Z, the Salmon Run runs to 0700Z.
    func testAContactInTheOvernightBreakIsNotCopied() {
        XCTAssertEqual(decide([waRow(at: utc("2026-09-20T03:00:00Z"))]), .skip(.notRunning))
    }

    /// The pair the other way round: a Washington operator's Texas contact at
    /// 1430Z, an hour and a half before the Salmon Run opens.
    func testAContactBeforeTheTargetOpensIsNotCopied() {
        let row = QSO(timestampUTC: utc("2026-09-19T14:30:00Z"), call: "K5ABC", band: .m20, modeClass: .cw,
                      rawMode: "CW", rstSent: "599", rstRcvd: "599", myLoc: "WA", theirLoc: "ANDE")
        let source = ContestLog(partyID: "tqp", station: station(), myLocation: .outOfState(location: "WA"), qsos: [row])
        let target = ContestLog(partyID: "warun", station: station(), myLocation: .inState(counties: ["KING"]))
        XCTAssertEqual(
            ContactCopy.decide(contact: [row], source: source, sourceParty: tqp, target: target, targetParty: warun),
            .skip(.notRunning)
        )
    }

    /// A bundled schedule dated for another year cannot switch copying off.
    func testAScheduleForAnotherDateDoesNotBlock() {
        XCTAssertEqual(copiedRows(decide([waRow(at: utc("2027-09-18T18:00:00Z"))])).count, 1)
    }

    func testOffPeriodEdges() {
        let schedule = tqp.schedule
        XCTAssertFalse(ContactCopy.inOffPeriod(utc("2026-09-19T14:00:00Z"), schedule: schedule), "the opening second")
        XCTAssertTrue(ContactCopy.inOffPeriod(utc("2026-09-20T02:00:00Z"), schedule: schedule), "a window's end is exclusive")
        XCTAssertTrue(ContactCopy.inOffPeriod(utc("2026-09-21T19:59:00Z"), schedule: schedule), "inside the margin after the last window")
        XCTAssertFalse(ContactCopy.inOffPeriod(utc("2026-09-21T20:01:00Z"), schedule: schedule), "past the margin")
        XCTAssertFalse(ContactCopy.inOffPeriod(bothOn, schedule: nil))
        XCTAssertFalse(ContactCopy.inOffPeriod(bothOn, schedule: []))
    }

    // MARK: A log from another date

    /// Last weekend's Texas log, still open as a tab, is not this weekend's:
    /// its rows are days from the contact, so nothing is written into it.
    func testALogFromAnotherDateIsNotATarget() {
        let old = QSO(timestampUTC: utc("2026-09-12T18:00:00Z"), call: "W5OLD", band: .m40, modeClass: .cw,
                      rawMode: "CW", rstSent: "599", rstRcvd: "599", myLoc: "ANDE", theirLoc: "OK")
        XCTAssertEqual(decide([waRow()], into: texasLog(qsos: [old])), .skip(.otherEvent))
        XCTAssertEqual(decide([waRow()], into: texasLog(qsos: [old]), checkingDupes: false), .skip(.otherEvent))
    }

    /// The same weekend's log is, however long the gap since its last row:
    /// Saturday's first contact and Sunday afternoon's are 29 hours apart.
    func testALogFromTheSameWeekendIsATarget() {
        let saturday = QSO(timestampUTC: utc("2026-09-19T14:05:00Z"), call: "W5SAT", band: .m40, modeClass: .cw,
                           rawMode: "CW", rstSent: "599", rstRcvd: "599", myLoc: "ANDE", theirLoc: "OK")
        let sunday = waRow(at: utc("2026-09-20T19:00:00Z"))
        XCTAssertEqual(copiedRows(decide([sunday], into: texasLog(qsos: [saturday]))).count, 1)
    }

    func testTheSpanOfOneEventIsThreeDays() {
        XCTAssertEqual(ContactCopy.sameEventSpan, 72 * 3600)
    }

    // MARK: Dupes

    private func texasWARow(call: String = "K7ABC", groupID: UUID = UUID()) -> QSO {
        QSO(groupID: groupID, timestampUTC: bothOn, call: call, band: .m20, modeClass: .cw, rawMode: "CW",
            rstSent: "599", rstRcvd: "599", myLoc: "ANDE", theirLoc: "WA")
    }

    /// A Washington rover's second county is the same station to Texas.
    func testASecondCountyOnTheSameBandAndModeIsADupe() {
        XCTAssertEqual(
            decide([waRow(county: "PIE")], into: texasLog(qsos: [texasWARow()])),
            .skip(.dupe(band: .m20, modeClass: .cw))
        )
    }

    func testTheCopyItselfIsNotItsOwnDupe() {
        let original = waRow()
        let target = texasLog(qsos: [texasWARow(groupID: original.groupID)])
        XCTAssertEqual(copiedRows(decide([original], into: target)).count, 1)
    }

    func testTheEditRecheckIgnoresDupes() {
        let target = texasLog(qsos: [texasWARow()])
        XCTAssertEqual(copiedRows(decide([waRow(county: "PIE")], into: target, checkingDupes: false)).count, 1)
    }

    // MARK: Shared facts

    func testApplyingSharedFactsChangesOnlyThoseFields() {
        let row = texasWARow()
        var facts = ContactCopy.sharedFacts(of: row)
        facts.call = "K7ABD"
        facts.band = .m40
        facts.rstRcvd = "579"
        let changed = ContactCopy.applying(facts, to: row)
        XCTAssertEqual(changed.call, "K7ABD")
        XCTAssertEqual(changed.band, .m40)
        XCTAssertEqual(changed.rstRcvd, "579")
        XCTAssertEqual(changed.id, row.id)
        XCTAssertEqual(changed.groupID, row.groupID)
        XCTAssertEqual(changed.myLoc, "ANDE")
        XCTAssertEqual(changed.theirLoc, "WA")
        XCTAssertEqual(ContactCopy.sharedFacts(of: changed), facts)
    }

    // MARK: The notice

    func testNoticeText() {
        func text(_ decision: ContactCopy.Decision, removed: Bool = false) -> String? {
            ContactCopy.noticeText(decision, targetLabel: "TQP", removed: removed)
        }
        XCTAssertEqual(text(.copy(rows: [], state: "WA")), "Also logged in TQP as WA")
        XCTAssertEqual(text(.skip(.dupe(band: .m20, modeClass: .cw))), "Not copied to TQP — already worked there on 20m CW")
        XCTAssertEqual(text(.skip(.notRunning)), "Not copied to TQP — not on the air right now")
        XCTAssertEqual(text(.skip(.needsExchange(ExchangeElementID.serial))), "Not copied to TQP — it needs a serial number")
        XCTAssertEqual(text(.skip(.needsExchange(ExchangeElementID.name))), "Not copied to TQP — it needs a name")
        XCTAssertEqual(text(.skip(.needsExchange(ExchangeElementID.member))), "Not copied to TQP — it needs a member number")
        XCTAssertEqual(text(.skip(.bandNotRun(.m60))), "Not copied to TQP — it does not run 60m")
        XCTAssertEqual(text(.skip(.modeNotRun("FT8"))), "Not copied to TQP — it does not accept FT8")
        XCTAssertEqual(text(.skip(.stateNotAccepted("WA"))), "Not copied to TQP — it does not take WA")
        XCTAssertEqual(text(.skip(.stateNotAccepted(""))), "Not copied to TQP — the counties are in two states")
        XCTAssertEqual(text(.skip(.notRunning), removed: true), "Removed from TQP — not on the air right now")
        XCTAssertEqual(text(.skip(.otherEvent)), "Not copied to TQP — that log is from another date")
        XCTAssertNil(text(.notApplicable))
    }
}
