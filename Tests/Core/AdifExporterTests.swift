import XCTest
@testable import QSOPartyLogger

final class AdifExporterTests: XCTestCase {

    var ksqp: PartyDefinition!

    override func setUpWithError() throws {
        ksqp = try XCTUnwrap(PartyCatalog.party(id: "ksqp"))
    }

    let t = Date(timeIntervalSince1970: 1_788_013_920)  // 2026-08-29 14:32:00Z

    func makeLog() -> ContestLog {
        var log = ContestLog(partyID: "ksqp")
        log.station.callsign = "KE5CW"
        log.myLocation = .outOfState(location: "TX")
        log.qsos = [
            QSO(
                timestampUTC: t, call: "W0BH", band: .m20, modeClass: .cw, rawMode: "CW",
                freqKHz: 14042, rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: "MRN"
            )
        ]
        return log
    }

    func testHeader() {
        let text = AdifExporter.export(log: makeLog(), party: ksqp)
        XCTAssertTrue(text.contains("<adif_ver:5>3.1.4"))
        XCTAssertTrue(text.contains("<programid:14>QSOPartyLogger"))
        XCTAssertTrue(text.contains("<eoh>"))
    }

    func testRecordFields() {
        let text = AdifExporter.export(log: makeLog(), party: ksqp)
        XCTAssertTrue(text.contains("<qso_date:8>20260829"))
        XCTAssertTrue(text.contains("<time_on:6>143200"))
        XCTAssertTrue(text.contains("<call:4>W0BH"))
        XCTAssertTrue(text.contains("<band:3>20m"))
        XCTAssertTrue(text.contains("<freq:9>14.042000"))
        XCTAssertTrue(text.contains("<mode:2>CW"))
        XCTAssertTrue(text.contains("<rst_sent:3>599"))
        XCTAssertTrue(text.contains("<stx_string:2>TX"))
        XCTAssertTrue(text.contains("<srx_string:3>MRN"))
        XCTAssertTrue(text.contains("<contest_id:12>KS-QSO-PARTY"))
        XCTAssertTrue(text.contains("<cnty:9>KS,Marion"))
        XCTAssertTrue(text.contains("<state:2>KS"))
        XCTAssertTrue(text.contains("<my_state:2>TX"))
        XCTAssertTrue(text.contains("<station_callsign:5>KE5CW"))
        XCTAssertTrue(text.contains("<eor>"))
    }

    func testOutOfStateTheirLocEmitsStateNoCounty() {
        var log = makeLog()
        log.myLocation = .inState(counties: ["MRN"])
        log.qsos = [
            QSO(
                timestampUTC: t, call: "K5XYZ", band: .m20, modeClass: .cw, rawMode: "CW",
                freqKHz: nil, rstSent: "599", rstRcvd: "599", myLoc: "MRN", theirLoc: "TX"
            )
        ]
        let text = AdifExporter.export(log: log, party: ksqp)
        XCTAssertTrue(text.contains("<state:2>TX"))
        XCTAssertFalse(text.contains("<cnty:"))
        XCTAssertTrue(text.contains("<my_cnty:9>KS,Marion"))
        XCTAssertTrue(text.contains("<my_state:2>KS"))
        XCTAssertFalse(text.contains("<freq:"), "no freq field when unknown")
    }

    func testRecordCountMatchesRows() {
        var log = makeLog()
        log.qsos = CountyLineExpander.expand(
            entry: .init(
                call: "W0BH", rstSent: "599", rstRcvd: "599", band: .m20,
                modeClass: .cw, rawMode: "CW", freqKHz: 14042, timestampUTC: t
            ),
            myLocs: ["TX"], theirLocs: ["LIN", "AND"]
        )
        let text = AdifExporter.export(log: log, party: ksqp)
        XCTAssertEqual(text.components(separatedBy: "<eor>").count - 1, 2)
        XCTAssertEqual(
            text.components(separatedBy: "app_qsopartylogger_groupid").count - 1, 2,
            "group id present on both rows"
        )
    }

    func testFieldLengthUsesUTF8Bytes() {
        XCTAssertEqual(AdifExporter.field("name", "café"), "<name:5>café ")
        XCTAssertEqual(AdifExporter.field("x", ""), "")
    }

    func testSSBNormalization() {
        XCTAssertEqual(AdifExporter.adifMode("USB"), "SSB")
        XCTAssertEqual(AdifExporter.adifMode("LSB"), "SSB")
        XCTAssertEqual(AdifExporter.adifMode("RTTY"), "RTTY")
    }

    /// ADIF 3.1.4: FT4 is a Submode of MFSK and PSK31 a Submode of PSK
    /// (`docs/research/adif_314_modes.md`). `MODE FT4` is not valid ADIF.
    func testFT4AndPSK31AreSubmodes() {
        XCTAssertEqual(AdifExporter.adifModeFields("FT4").mode, "MFSK")
        XCTAssertEqual(AdifExporter.adifModeFields("FT4").submode, "FT4")
        XCTAssertEqual(AdifExporter.adifModeFields("psk31").mode, "PSK")
        XCTAssertEqual(AdifExporter.adifModeFields("psk31").submode, "PSK31")
    }

    func testModesInTheirOwnRightCarryNoSubmode() {
        for raw in ["CW", "FM", "AM", "RTTY", "FT8"] {
            XCTAssertEqual(AdifExporter.adifModeFields(raw).mode, raw)
            XCTAssertNil(AdifExporter.adifModeFields(raw).submode, raw)
        }
        XCTAssertEqual(AdifExporter.adifModeFields("USB").mode, "SSB")
        XCTAssertNil(AdifExporter.adifModeFields("USB").submode, "the sideband has never been written; fixtures depend on it")
        XCTAssertEqual(AdifExporter.adifModeFields("OLIVIA").mode, "OLIVIA", "an unknown word goes out as it is, as before")
    }

    func testTheSpotFormsModeWordIsUnchanged() {
        XCTAssertEqual(AdifExporter.adifMode("FT4"), "FT4", "pota.app's spot form takes FT4 as a mode word")
    }

    // MARK: POTA

    /// The whole existing suite is the byte-identity guarantee for non-POTA
    /// logs; this pins the absence of the six new fields. "<sig" would also
    /// match nothing else: "station_callsign" contains "sig" but not "<sig".
    func testNoParksEmitsNoPotaFieldsAndOneRecord() {
        let text = AdifExporter.export(log: makeLog(), party: ksqp)
        XCTAssertFalse(text.contains("<my_sig"))
        XCTAssertFalse(text.contains("<sig"))
        XCTAssertFalse(text.contains("pota_ref"))
        XCTAssertEqual(text.components(separatedBy: "<eor>").count - 1, 1)
    }

    func testActivationStampsTheMySigTripletOnTheRecord() {
        var log = makeLog()
        log.qsos[0].myPotaRefs = ["US-3315"]
        let text = AdifExporter.export(log: log, party: ksqp)
        XCTAssertTrue(text.contains("<my_sig:4>POTA"))
        XCTAssertTrue(text.contains("<my_sig_info:7>US-3315"))
        XCTAssertTrue(text.contains("<my_pota_ref:7>US-3315"))
        XCTAssertFalse(text.contains("<sig:"), "no P2P side on this row")
        XCTAssertEqual(text.components(separatedBy: "<eor>").count - 1, 1)
    }

    /// POTA's park-to-park reference: "list the same QSO three times in the
    /// ADIF log file, each with one of the three park references in
    /// SIG_INFO, with the rest unchanged."
    func testWorkingAThreeFerDuplicatesTheRecordPerPark() {
        var log = makeLog()
        log.qsos[0].myPotaRefs = ["US-3315"]
        log.qsos[0].theirPotaRefs = ["US-0088", "US-0119", "US-0705"]
        let text = AdifExporter.export(log: log, party: ksqp)
        XCTAssertEqual(text.components(separatedBy: "<eor>").count - 1, 3)
        XCTAssertEqual(text.components(separatedBy: "<sig:4>POTA").count - 1, 3)
        for park in ["US-0088", "US-0119", "US-0705"] {
            XCTAssertTrue(text.contains("<sig_info:7>\(park)"))
            XCTAssertTrue(text.contains("<pota_ref:7>\(park)"))
        }
        // "with the rest unchanged" — every copy repeats the QSO's facts.
        XCTAssertEqual(text.components(separatedBy: "<call:4>W0BH").count - 1, 3)
        XCTAssertEqual(text.components(separatedBy: "<time_on:6>143200").count - 1, 3)
        XCTAssertEqual(text.components(separatedBy: "<my_sig_info:7>US-3315").count - 1, 3)
    }

    /// My two-fer working their two-fer: the cross product, each record
    /// naming exactly one (mine, theirs) pair — no record contradicts
    /// itself. `field()` writes a trailing space, so adjacency is testable.
    func testTwoFerWorkingATwoFerEmitsTheCrossProduct() {
        var log = makeLog()
        log.qsos[0].myPotaRefs = ["US-3315", "US-4571"]
        log.qsos[0].theirPotaRefs = ["US-0088", "US-0119"]
        let text = AdifExporter.export(log: log, party: ksqp)
        XCTAssertEqual(text.components(separatedBy: "<eor>").count - 1, 4)
        for (mine, theirs) in [("US-3315", "US-0088"), ("US-3315", "US-0119"),
                               ("US-4571", "US-0088"), ("US-4571", "US-0119")] {
            XCTAssertTrue(text.contains(
                "<my_sig:4>POTA <my_sig_info:7>\(mine) <my_pota_ref:7>\(mine) "
                + "<sig:4>POTA <sig_info:7>\(theirs) <pota_ref:7>\(theirs) "),
                "missing pair \(mine) × \(theirs)")
        }
    }

    /// County-line rows each carry the parks (the expander stamps every row
    /// of the contact), and each emits its own park-stamped record.
    func testCountyLineRowsEachCarryThePark() {
        var log = makeLog()
        let counties = ksqp.counties.prefix(2).map(\.abbr)
        log.myLocation = .inState(counties: Array(counties))
        log.qsos = CountyLineExpander.expand(
            entry: .init(call: "W0BH", rstSent: "599", rstRcvd: "599",
                         myPotaRefs: ["US-3315"],
                         band: .m20, modeClass: .cw, rawMode: "CW",
                         freqKHz: nil, timestampUTC: t),
            myLocs: Array(counties), theirLocs: ["TX"])
        let text = AdifExporter.export(log: log, party: ksqp)
        XCTAssertEqual(text.components(separatedBy: "<eor>").count - 1, 2)
        XCTAssertEqual(text.components(separatedBy: "<my_sig_info:7>US-3315").count - 1, 2)
    }

    // MARK: Export for POTA — one file per own park (spec 2026-08-25 dec. 11)

    /// A POTA log: a P2P contact at the first park, then a two-fer contact.
    private func potaLog() -> ContestLog {
        var log = ContestLog(partyID: "pota")
        log.station.callsign = "KE5CW"
        let day = Date(timeIntervalSince1970: 1_787_000_000)  // 2026-08-17Z
        log.qsos = [
            QSO(timestampUTC: day, call: "W1AW", band: .m20, modeClass: .cw,
                rawMode: "CW",
                sent: [ExchangeElementID.rst: "599"],
                rcvd: [ExchangeElementID.rst: "599"],
                myPotaRefs: ["US-1111"], theirPotaRefs: ["US-9999"]),
            QSO(timestampUTC: day.addingTimeInterval(600), call: "K5X",
                band: .m40, modeClass: .phone, rawMode: "USB",
                sent: [ExchangeElementID.rst: "59"],
                rcvd: [ExchangeElementID.rst: "59"],
                myPotaRefs: ["US-1111", "US-2222"]),
        ]
        return log
    }

    private var potaContest: ContestDefinition {
        get throws { try XCTUnwrap(ContestCatalog.contest(id: "pota")) }
    }

    /// A grid received over the air (WSJT-X's DX grid) is on-air data: it is
    /// written as GRIDSQUARE, once, and the callbook stamp's grid gives way.
    func testReceivedGridIsWrittenAsGridsquareAndOutranksTheCallbook() throws {
        var log = potaLog()
        log.qsos = [
            QSO(timestampUTC: Date(timeIntervalSince1970: 1_787_000_000), call: "K1ABC", band: .m20,
                modeClass: .digital, rawMode: "FT8",
                sent: [ExchangeElementID.rst: "-07"],
                rcvd: [ExchangeElementID.rst: "-12", ExchangeElementID.grid: "FN42"],
                callbook: QSO.CallbookStamp(grid: "EM10")),
        ]
        let text = AdifExporter.export(log: log, contest: try potaContest)
        XCTAssertTrue(text.contains("<gridsquare:4>FN42"))
        XCTAssertEqual(text.components(separatedBy: "<gridsquare:").count - 1, 1)
        XCTAssertFalse(text.contains("EM10"))
        // With no received grid the callbook's still fills the field, as before.
        log.qsos[0].rcvd[ExchangeElementID.grid] = nil
        XCTAssertTrue(AdifExporter.export(log: log, contest: try potaContest).contains("<gridsquare:4>EM10"))
    }

    func testOwnParksInFirstAppearanceOrder() {
        XCTAssertEqual(AdifExporter.ownParks(log: potaLog()), ["US-1111", "US-2222"])
        var hunter = potaLog()
        for i in hunter.qsos.indices { hunter.qsos[i].myPotaRefs = nil }
        XCTAssertTrue(AdifExporter.ownParks(log: hunter).isEmpty)
    }

    func testPerParkFileCarriesOnlyThatParksRowsAndStampsIt() throws {
        let first = AdifExporter.exportForPota(log: potaLog(), contest: try potaContest,
                                               park: "US-1111")
        // Both rows visited US-1111; each record names it alone.
        XCTAssertEqual(first.components(separatedBy: "<eor>").count - 1, 2)
        XCTAssertEqual(first.components(separatedBy: "<my_sig_info:7>US-1111").count - 1, 2)
        XCTAssertFalse(first.contains("US-2222"))
        XCTAssertTrue(first.contains("<sig_info:7>US-9999"), "P2P survives the split")

        let second = AdifExporter.exportForPota(log: potaLog(), contest: try potaContest,
                                                park: "US-2222")
        XCTAssertEqual(second.components(separatedBy: "<eor>").count - 1, 1)
        XCTAssertTrue(second.contains("<my_sig_info:7>US-2222"))
        XCTAssertTrue(second.contains("<call:3>K5X"))
        XCTAssertFalse(second.contains("W1AW"))
        XCTAssertFalse(second.contains("US-1111"),
                       "the two-fer's other park belongs to the other file")
    }

    func testExportForUnvisitedParkIsHeaderOnly() throws {
        let text = AdifExporter.exportForPota(log: potaLog(), contest: try potaContest,
                                              park: "US-7777")
        XCTAssertEqual(text.components(separatedBy: "<eor>").count - 1, 0)
    }

    /// The filename POTA's submission page recommends —
    /// `KA8H@US-1515-20201127.adi`, multi-state parks appending the state
    /// after the date (`W8MSC@US-4239-20181231-US-MI.adi`). Banked verbatim
    /// in docs/research/pota/SOURCES.md, fetched 2026-08-25.
    func testPotaFileName() {
        let date = Date(timeIntervalSince1970: 1_787_000_000)  // 20260817 UTC
        XCTAssertEqual(
            AdifExporter.potaFileName(callsign: "KE5CW", park: "US-1111", date: date),
            "KE5CW@US-1111-20260817.adi")
        XCTAssertEqual(
            AdifExporter.potaFileName(callsign: "ke5cw", park: "US-0001@US-ME", date: date),
            "KE5CW@US-0001-20260817-US-ME.adi")
        // A portable call's `/` cannot be in a file name: it follows the
        // saved log name's rule.
        XCTAssertEqual(
            AdifExporter.potaFileName(callsign: "KE5CW/P", park: "US-1111", date: date),
            "KE5CW-P@US-1111-20260817.adi")
    }

    func testFirstQSODatePerPark() {
        let log = potaLog()
        XCTAssertEqual(AdifExporter.firstQSODate(log: log, park: "US-1111"),
                       Date(timeIntervalSince1970: 1_787_000_000))
        XCTAssertEqual(AdifExporter.firstQSODate(log: log, park: "US-2222"),
                       Date(timeIntervalSince1970: 1_787_000_600))
        XCTAssertNil(AdifExporter.firstQSODate(log: log, park: "US-7777"))
    }
}
