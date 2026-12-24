import XCTest
@testable import QSOPartyLogger

/// Editing a logged row of a contest that is its own exchange spec: one field
/// per received element, checked as the entry row checks it, and a save that
/// writes only the keys the sheet has a field for. Then the bulk editor,
/// which must leave every exchange key it does not know exactly as it was.
final class ContestRowEditTests: XCTestCase {
    typealias C = OwnExchangeContests

    private func edit(_ contest: ContestDefinition, side: String) throws -> ContestRowEdit {
        ContestRowEdit(form: try XCTUnwrap(ContestEntryForm.ownExchange(contest: contest, sideID: side)))
    }

    private func sweepstakesRow() -> QSO {
        var row = C.row("W1AW", sent: ["serial": "14", "prec": "A", "check": "71", "section": "NTX"],
                        rcvd: ["serial": "12", "prec": "B", "check": "38", "section": "CT"])
        // Carried by the row, declared by no element of this contest.
        row.rcvd[ExchangeElementID.grid] = "FN31"
        row.notes = "loud"
        return row
    }

    // MARK: Fields

    func testTheSheetOffersTheReportAndTheNumberThisSideSends() throws {
        XCTAssertEqual(try edit(C.sweepstakes(), side: "all").sentFields.map(\.id), ["serial"])
        XCTAssertEqual(try edit(C.dx(), side: "na").sentFields.map(\.id), ["rst"])
        XCTAssertEqual(try edit(C.tenMeter(), side: "dx").sentFields.map(\.id), ["rst", "serial"])
        XCTAssertEqual(try edit(C.fieldDay(), side: "all").sentFields, [])
    }

    func testFieldsSeedFromTheRow() throws {
        let edit = try edit(C.sweepstakes(), side: "all")
        let row = sweepstakesRow()
        XCTAssertEqual(edit.form.all.map(\.id), ["serial", "prec", "check", "section"])
        XCTAssertEqual(edit.receivedValues(of: row), ["serial": "12", "prec": "B", "check": "38", "section": "CT"])
        XCTAssertEqual(edit.sentValues(of: row), ["serial": "14"])
        let bare = C.row("W1AW", sent: [:], rcvd: [:])
        XCTAssertEqual(edit.receivedValues(of: bare), ["serial": "", "prec": "", "check": "", "section": ""])
    }

    // MARK: Saving

    func testSaveWritesTheNormalisedExchangeAndKeepsEveryKeyItHasNoFieldFor() throws {
        let edit = try edit(C.sweepstakes(), side: "all")
        let row = sweepstakesRow()
        let saved = try edit.apply(
            to: row, call: " k5zd ", band: .m40, rawMode: "CW",
            received: ["serial": "007", "prec": "u", "check": "82", "section": "wma"],
            sent: ["serial": "15"]
        ).get()
        XCTAssertEqual(saved.call, "K5ZD")
        XCTAssertEqual(saved.band, .m40)
        XCTAssertEqual(saved.rcvd, ["serial": "7", "prec": "U", "check": "82", "section": "WMA", "grid": "FN31"])
        XCTAssertEqual(saved.sent, ["serial": "15", "prec": "A", "check": "71", "section": "NTX"],
                       "the Setup elements are stamped per row and are not this sheet's to change")
        XCTAssertEqual(saved.id, row.id)
        XCTAssertEqual(saved.groupID, row.groupID)
        XCTAssertEqual(saved.timestampUTC, row.timestampUTC)
        XCTAssertEqual(saved.notes, "loud")
    }

    func testAnUntouchedSaveChangesNothing() throws {
        let edit = try edit(C.sweepstakes(), side: "all")
        let row = sweepstakesRow()
        let saved = try edit.apply(to: row, call: row.call, band: row.band, rawMode: row.rawMode,
                                   received: edit.receivedValues(of: row), sent: edit.sentValues(of: row)).get()
        XCTAssertEqual(saved, row)
    }

    func testAValueTheEntryRowWouldRefuseIsNamedAtItsFieldAndWritesNothing() throws {
        let edit = try edit(C.sweepstakes(), side: "all")
        let typed = ["serial": "12", "prec": "X", "check": "7", "section": "CT"]
        let check = edit.check(call: "W1AW", received: typed, sent: ["serial": "14"])
        XCTAssertFalse(check.canSave)
        XCTAssertEqual(check.failures["check"], "A check is two digits.")
        XCTAssertEqual(check.failures["prec"], "Precedence is one of Q A B U M S.")
        XCTAssertNil(check.failures["section"])
        XCTAssertEqual(check.message(for: "check")?.blocks, true)
        XCTAssertNil(check.message(for: "serial"))

        guard case .failure(let refused) = edit.apply(to: sweepstakesRow(), call: "W1AW", band: .m20, rawMode: "CW",
                                                      received: typed, sent: ["serial": "14"]) else {
            return XCTFail("a refused value must not save")
        }
        XCTAssertEqual(refused, check)
    }

    func testAnEmptyRequiredElementIsACautionNotARefusal() throws {
        let edit = try edit(C.sweepstakes(), side: "all")
        let typed = ["serial": "12", "prec": "B", "check": "38", "section": ""]
        let check = edit.check(call: "W1AW", received: typed, sent: ["serial": "14"])
        XCTAssertTrue(check.canSave, "the contact happened; it is kept and scores nothing")
        XCTAssertEqual(check.cautions["section"], ContestRowEdit.missingCaution)
        XCTAssertEqual(check.message(for: "section")?.blocks, false)
        let saved = try edit.apply(to: sweepstakesRow(), call: "W1AW", band: .m20, rawMode: "CW",
                                   received: typed, sent: ["serial": "14"]).get()
        XCTAssertNil(saved.rcvd["section"], "an emptied field is absent, never an empty string")
        XCTAssertEqual(saved.rcvd["check"], "38")
    }

    func testAnEmptyCallIsRefusedAtTheCallField() throws {
        let edit = try edit(C.sweepstakes(), side: "all")
        let check = edit.check(call: "  ", received: [:], sent: [:])
        XCTAssertEqual(check.failures[ContestRowEdit.callFieldID], "Enter a callsign.")
        XCTAssertFalse(check.canSave)
    }

    func testAStationThatEarnsNoCreditIsSaidUnderTheCallAndStillSaves() throws {
        let edit = try edit(C.dx(), side: "na")
        let check = edit.check(call: "K1ABC", received: ["rst": "599"], sent: ["rst": "599"])
        XCTAssertTrue(check.canSave)
        XCTAssertEqual(check.callCaution, "W/VE stations earn a W/VE entry no credit — the contact is kept and scores nothing.")
        XCTAssertEqual(check.message(for: ContestRowEdit.callFieldID)?.blocks, false)
        XCTAssertNil(edit.check(call: "DL1AA", received: ["rst": "599", "power": "100"], sent: ["rst": "599"]).callCaution)
    }

    func testTheSentReportAndNumberAreCheckedAndAnEmptyReportTakesTheModesDefault() throws {
        let ten = try edit(C.tenMeter(), side: "dx")
        let row = C.row("K1ABC", band: .m10, mode: "SSB", kHz: 28400, sent: ["rst": "59", "serial": "7"], rcvd: ["rst": "59", "qth": "CT"])
        let bad = ten.check(call: "K1ABC", received: ["rst": "59", "qth": "CT"], sent: ["rst": "5", "serial": "0"])
        XCTAssertEqual(bad.failures["rst"], "A signal report is 2 or 3 digits.")
        XCTAssertEqual(bad.failures["serial"], "A QSO number is 1–5 digits.")

        let saved = try ten.apply(to: row, call: "K1ABC", band: .m10, rawMode: "SSB",
                                  received: ["rst": "", "qth": "ct"], sent: ["rst": "", "serial": "08"]).get()
        XCTAssertEqual(saved.sent, ["rst": "59", "serial": "8"])
        XCTAssertEqual(saved.rcvd, ["rst": "59", "qth": "CT"], "the phone default, as logging the row would have stored")

        let cleared = try ten.apply(to: row, call: "K1ABC", band: .m10, rawMode: "CW",
                                    received: ["rst": "5nn", "qth": "CT"], sent: ["rst": "599", "serial": ""]).get()
        XCTAssertNil(cleared.sent["serial"])
        XCTAssertEqual(cleared.rcvd["rst"], "599", "cut numbers fold back")
        XCTAssertEqual(cleared.modeClass, .cw)
    }

    func testAFieldDayRowEditsItsClassAndSection() throws {
        let edit = try edit(C.fieldDay(), side: "all")
        let row = C.row("W1AW", sent: ["class": "3A", "section": "NTX"], rcvd: ["class": "1H", "section": "EMA"])
        let saved = try edit.apply(to: row, call: "W1AW", band: .m20, rawMode: "CW",
                                   received: ["class": "12a", "section": "wma"], sent: [:]).get()
        XCTAssertEqual(saved.rcvd, ["class": "12A", "section": "WMA"])
        XCTAssertEqual(saved.sent, row.sent)
        XCTAssertNotNil(edit.check(call: "W1AW", received: ["class": "A", "section": "WMA"], sent: [:]).failures["class"])
    }

    // MARK: Pickers

    func testThePickersOfferTheContestsBandsAndModesAndKeepTheRowsOwn() throws {
        let edit = try edit(C.dx(), side: "na")
        XCTAssertEqual(edit.bandOptions(current: .m20), [.m40, .m20, .m15])
        XCTAssertEqual(edit.bandOptions(current: .m10), [.m10, .m40, .m20, .m15], "a row on a band the contest lacks still shows it")
        XCTAssertEqual(edit.modeOptions(current: "CW"), ["CW"])
        XCTAssertEqual(edit.modeOptions(current: "USB"), ["USB", "CW"])
    }

    // MARK: Bulk edit

    func testBulkEditOffersNoLocationFieldForAContestThatDeclaresNone() throws {
        let form = try XCTUnwrap(ContestEntryForm.ownExchange(contest: try C.sweepstakes(), sideID: "all"))
        XCTAssertEqual(BulkEdit.fields(for: nil, contestForm: form), [.band, .mode, .myPotaRefs, .operatorCall])
        XCTAssertEqual(BulkEdit.fields(for: nil, contestForm: nil), BulkEdit.fields(for: nil), "POTA, a special event: as before")
        let ksqp = try XCTUnwrap(PartyCatalog.party(id: "ksqp"))
        XCTAssertEqual(BulkEdit.fields(for: ksqp, contestForm: nil), BulkEdit.fields(for: ksqp))
        XCTAssertEqual(BulkEdit.bandOptions(party: nil, contestForm: form), [.m80, .m40, .m20])
        XCTAssertEqual(BulkEdit.modeOptions(party: nil, contestForm: form), ["CW"])
        XCTAssertEqual(BulkEdit.bandOptions(party: ksqp, contestForm: nil), ksqp.validBands)
        XCTAssertEqual(BulkEdit.modeOptions(party: nil, contestForm: nil), ModeCatalog.offered(for: nil))
    }

    func testBulkEditLeavesEveryExchangeKeyAsItWas() throws {
        let rows = [sweepstakesRow(),
                    C.row("K5ZD", minute: 1, sent: ["serial": "15", "prec": "A", "check": "71", "section": "NTX"],
                          rcvd: ["serial": "40", "prec": "U", "check": "82", "section": "WMA"])]
        let rebanded = try BulkEdit.apply(.band(.m40), field: .band, to: rows, party: nil, isInState: false).get()
        XCTAssertEqual(rebanded.map(\.band), [.m40, .m40])
        XCTAssertEqual(rebanded.map(\.sent), rows.map(\.sent))
        XCTAssertEqual(rebanded.map(\.rcvd), rows.map(\.rcvd))

        let remoded = try BulkEdit.apply(.mode("SSB"), field: .mode, to: rows, party: nil, isInState: false).get()
        XCTAssertEqual(remoded.map(\.modeClass), [.phone, .phone])
        XCTAssertEqual(remoded.map(\.sent), rows.map(\.sent))
        XCTAssertEqual(remoded.map(\.rcvd), rows.map(\.rcvd))

        let parked = try BulkEdit.apply(.text("US-1234"), field: .myPotaRefs, to: rows, party: nil, isInState: false).get()
        XCTAssertEqual(parked.map(\.myPotaRefs), [["US-1234"], ["US-1234"]])
        XCTAssertEqual(parked.map(\.sent), rows.map(\.sent))
        XCTAssertEqual(parked.map(\.rcvd), rows.map(\.rcvd))
        XCTAssertEqual(parked[0].rcvd[ExchangeElementID.grid], "FN31")
    }
}
