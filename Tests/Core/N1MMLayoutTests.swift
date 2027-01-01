import XCTest
@testable import QSOPartyLogger

/// Each contest's exchange, against the contacts an N1MM Logger+ station sent
/// while its own operator logged them (`Tests/Fixtures/N1MM/contacts.txt`).
final class N1MMLayoutTests: XCTestCase {

    private static let recorded = messages("QSO", skipping: 1)
    /// As corrected, one a contest at most.
    private static let corrected = messages("REEDITQSO", skipping: 2)

    private static func messages(_ command: String, skipping: Int) -> [String: [N1MMContact]] {
        let file = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../Fixtures/N1MM/contacts.txt").standardizedFileURL
        var out: [String: [N1MMContact]] = [:], contest = ""
        for line in (try? String(contentsOf: file, encoding: .utf8))?.split(separator: "\n") ?? [] {
            if line.hasPrefix("= ") { contest = String(line.split(separator: " ")[1]) }
            let part = line.split(separator: "%", omittingEmptySubsequences: false).map(String.init)
            if part[0] == command, let contact = N1MMContact(fields: Array(part.dropFirst(1 + skipping).prefix(43))) {
                out[contest, default: []].append(contact)
            }
        }
        return out
    }

    private func context(_ id: String) throws -> N1MMTranslation.Context {
        var log = ContestLog(partyID: id)
        log.station.callsign = "KE5CW"
        return .init(layout: try XCTUnwrap(N1MMLayout.known[id], id), log: log, stationName: "MAC")
    }

    private func rows(_ id: String) throws -> [QSO] {
        try XCTUnwrap(Self.recorded[id], id).map { try N1MMTranslation.row($0, previous: nil, in: context(id)) }
    }

    func testEveryContestThatComesWithTheAppHasOne() {
        let missing = ContestCatalog.loadBundled().map(\.id).filter { N1MMLayout.known[$0] == nil }
        XCTAssertEqual(missing, [])
    }

    /// A contact logged on the Mac is what N1MM would have made of it.
    func testEveryRecordedContactGoesBackAsItCame() throws {
        for id in Self.recorded.keys.sorted() {
            let context = try context(id), contest = try XCTUnwrap(ContestCatalog.contest(id: id), id)
            for (was, row) in zip(try XCTUnwrap(Self.recorded[id]), try rows(id)) {
                let isNew = was[.isMultiplier1] == "1" || was[.isMultiplier2] == "1"
                let now = N1MMTranslation.contact(row, held: nil, scoring: .init(points: 1, isNewMultiplier: isNew), in: context)
                for field in Self.exchange {
                    // CWT keeps NF and LB if they are typed, and offers NL.
                    let isNewfoundland = id == "cwt" && ["NF", "LB"].contains(was[field])
                    XCTAssertEqual(now[field], isNewfoundland ? "NL" : was[field], "\(id) \(was[.call]) \(field)")
                }
                // Where it is what was typed, that need not be what was logged.
                let misc = was[.miscText].trimmingCharacters(in: .whitespaces)
                XCTAssertEqual(now[.miscText], context.layout.places?.isTypedKept == true ? row.theirLoc : misc, "\(id) \(was[.call])")
                if N1MMTranslation.line(of: was) == nil { XCTAssertEqual(now[.comment], was[.comment], "\(id) \(was[.call]) comment") }
                guard !contest.multipliers.isEmpty else { continue }
                XCTAssertEqual(now[.isMultiplier1], was[.isMultiplier1], "\(id) \(was[.call]) first multiplier")
                // In some parties N1MM also counts a county's own state.
                if context.layout.secondMultiplier != nil {
                    XCTAssertEqual(now[.isMultiplier2], was[.isMultiplier2], "\(id) \(was[.call]) second multiplier")
                }
            }
        }
    }

    private static let exchange: [N1MMContact.Field] = [
        .contest, .exchange1, .section, .number, .name, .precedence, .check, .power, .sent, .received,
    ]

    /// A correction made on the Mac changes what N1MM changes, and leaves
    /// what it leaves: *Sect* in a QSO party, *Exchange1* in Sweepstakes.
    func testEveryRecordedCorrectionGoesBackAsItCame() throws {
        XCTAssertGreaterThanOrEqual(Self.corrected.count, 9)
        for id in Self.corrected.keys.sorted() {
            let context = try context(id), now = try XCTUnwrap(Self.corrected[id]?.first)
            let was = try XCTUnwrap(Self.recorded[id]?.first { $0.id == now.id }, id)
            let before = try N1MMTranslation.row(was, previous: nil, in: context)
            let after = try N1MMTranslation.row(now, previous: before, held: was, in: context)
            XCTAssertNotEqual(before.rcvd, after.rcvd, id)
            let told = N1MMTranslation.contact(after, held: was, scoring: .init(points: 1, isNewMultiplier: false), in: context)
            for field in Self.exchange + [.miscText] { XCTAssertEqual(told[field], now[field], "\(id) \(field)") }
        }
    }

    /// And one logged on N1MM is one this log accepts.
    func testEveryRecordedPlaceIsOneTheContestTakes() throws {
        for id in Self.recorded.keys.sorted() {
            let contest = try XCTUnwrap(ContestCatalog.contest(id: id), id)
            for row in try rows(id) {
                for (element, value) in row.rcvd where contest.exchange.contains(where: { $0.id == element }) && element != ExchangeElementID.rst && !value.isEmpty {
                    // Its stations send a county, so MD is refused here and taken there.
                    if id == "mdc", value == "MD" { continue }
                    // N1MM takes Nunavut there, and the sponsor's list has none.
                    if id == "ndqp", value == "NU" { continue }
                    let spec = try XCTUnwrap(contest.exchange.first { $0.id == element })
                    let sides = contest.sides.map(\.id)
                    XCTAssertTrue(sides.contains { side in
                        if case .success = ExchangeValidator.validate(value, element: spec, contest: contest, side: side, bundle: .main) { true } else { false }
                    }, "\(id) \(row.call) \(element) \(value)")
                }
            }
        }
    }

    func testPlacesAsThisLogHasThem() throws {
        func places(_ id: String) throws -> [String] { try rows(id).map { [$0.rcvd["serial"], $0.rcvd["name"], $0.theirLoc].compactMap { $0 }.joined(separator: " ") } }
        XCTAssertEqual(try places("alqp"), ["AUTA", "WINS", "TX", "ON", "NL", "G", "MD", "DL", "NL", "NL", "ON", "NT", "PE", "YT"])
        XCTAssertEqual(try places("cqp").prefix(5), ["101 ALAM", "102 YUBA", "103 ALPI", "103 AMAD", "104 TX"])
        XCTAssertEqual(try places("mnqp").prefix(2), ["BOB AIT", "BOB YEL"])
        XCTAssertEqual(try places("oqp"), ["ALG", "YRK", "TX", "DC", "BC", "NL", "DL", "G", "NL", "NL", "NT", "PE", "YT"], "N1MM says NF, LB and NWT")
        XCTAssertEqual(try places("vaqp").last, "112 YT")
        XCTAssertEqual(try rows("arrl160").filter { $0.call.hasSuffix("/MM") }.map { $0.rcvd["region"] }, ["2"])
        XCTAssertEqual(try places("naqpcw").suffix(3), ["AL 4U1", "AL HK0", "AL HI"], "N1MM says 4U1U and HK0/A")
        XCTAssertEqual(try rows("hqp").filter { $0.call == "KH6AZH" }.map(\.theirLoc), ["LNI", "LNI"], "N1MM says LAN")
        XCTAssertEqual(try rows("ohqp").filter { $0.call == "VE8XYZ" }.map(\.theirLoc), ["NT"], "N1MM says NWT")
        XCTAssertEqual(try places("arrl10m"), ["MA", "ON", "JAL", "123", "2", "NT", "PE", "YT"], "a ship's region is R2 to N1MM")
    }

    /// Some parties log `DX` here and the country's prefix there, or the
    /// reverse. A prefix can be a state's abbreviation: PA is the Netherlands'.
    func testAStationAbroad() throws {
        XCTAssertEqual(try rows("nmqp").filter { $0.call == "DL1XYZ" }.map(\.theirLoc), ["DX"], "N1MM has DL")
        func sent(_ id: String, _ call: String, _ place: String) throws -> [String] {
            var row = try XCTUnwrap(rows(id).last)
            (row.call, row.rcvd[ExchangeElementID.location]) = (call, place)
            let now = N1MMTranslation.contact(row, held: nil, scoring: .init(points: 1, isNewMultiplier: false), in: try context(id))
            return [now[.exchange1], now[.section]]
        }
        XCTAssertEqual(try sent("nmqp", "PA1XYZ", "DX"), ["PA", ""])
        XCTAssertEqual(try sent("ndqp", "PA1XYZ", "PA"), ["DX", "DX"])
        XCTAssertEqual(try sent("alqp", "PA1XYZ", "PA"), ["PA", ""])
        XCTAssertEqual(try sent("alqp", "K3XYZ", "PA"), ["PA", "PA"])
        XCTAssertEqual(try sent("oqp", "PA1XYZ", "DX"), ["PA", ""])
    }

    /// A bee number and a power share one field here and have two there, one
    /// of them *Comment*: which is then no place for a note.
    func testAMemberNumberOrAPower() throws {
        XCTAssertEqual(try rows("fobb").map { $0.rcvd["member"] }, ["12", "5W", "5W"])
        XCTAssertEqual(try rows("skeeter").map { $0.rcvd["member"] }, ["12", "5W", "5W"])
        XCTAssertEqual(try (rows("fobb") + rows("skeeter")).compactMap(\.notes), [])
        var row = try XCTUnwrap(rows("skeeter").first)
        row.notes = "QSB"
        let now = N1MMTranslation.contact(row, held: nil, scoring: .init(points: 3, isNewMultiplier: false), in: try context("skeeter"))
        XCTAssertEqual([now[.miscText], now[.comment]], ["12", ""])
    }

    func testAPark() throws {
        let rows = try rows("tspota")
        XCTAssertEqual(rows.map(\.theirPotaRefs), [nil, ["US-3051"], nil])
        XCTAssertEqual(rows.map { $0.rcvd[ExchangeElementID.state] }, ["TX", nil, "MA"])
        // The rest of what is known here survives a correction to the report.
        let was = try XCTUnwrap(Self.recorded["tspota"]?[1])
        var mine = rows[1]
        mine.theirPotaRefs = ["US-3051", "US-2983"]
        XCTAssertEqual(try N1MMTranslation.row(was, previous: mine, in: context("tspota")).theirPotaRefs, ["US-3051", "US-2983"])
        var moved = was
        moved[.exchange1] = "US2983"
        XCTAssertEqual(try N1MMTranslation.row(moved, previous: mine, in: context("tspota")).theirPotaRefs, ["US-2983"])
    }

    /// Without it a contact N1MM made from the park with a station at none earned
    /// nothing here, and went to the sponsor with no `MY_SIG_INFO`.
    func testAContactMadeInN1MMIsFromThisLogsPark() throws {
        let base = try context("tspota"), was = try XCTUnwrap(Self.recorded["tspota"]?.first)
        var log = base.log
        log.myPotaRefs = ["US-3051"]
        let here = N1MMTranslation.Context(layout: base.layout, log: log, stationName: base.stationName)
        var row = try N1MMTranslation.row(was, previous: nil, in: here)
        XCTAssertEqual(row.myPotaRefs, ["US-3051"])
        let tspota = try XCTUnwrap(ContestCatalog.contest(id: "tspota"))
        let parks = try XCTUnwrap(ScoreEngine.listedParks(tspota))
        XCTAssertTrue(ScoreEngine.touches(row, parks: parks))
        XCTAssertFalse(ScoreEngine.touches(try N1MMTranslation.row(was, previous: nil, in: base), parks: parks))
        row.myPotaRefs = nil
        XCTAssertNil(try N1MMTranslation.row(was, previous: row, in: here).myPotaRefs, "taken off here, and it stays off")
    }

    /// N1MM's park box takes no hyphen or comma.
    func testSeveralParks() throws {
        let rows = try rows("pota")
        XCTAssertEqual(rows.suffix(2).map(\.theirPotaRefs), [["US-1234"], ["CA-0001", "CA-0002"]])
        XCTAssertEqual(rows.prefix(2).map { $0.rcvd[ExchangeElementID.state] }, ["MA", "NF"])
        var contact = try XCTUnwrap(Self.recorded["pota"]?.last)
        for (box, parks) in [("9A0012", ["9A-0012"]), ("US12345US0001", ["US-12345", "US-0001"]), ("", nil)] {
            contact[.miscText] = box
            XCTAssertEqual(try N1MMTranslation.row(contact, previous: nil, in: context("pota")).theirPotaRefs, parks, box)
        }
        var row = try XCTUnwrap(rows.last)
        row.theirPotaRefs = ["US-3315@US-TX", "CA-0001"]
        let told = N1MMTranslation.contact(row, held: nil, scoring: .init(points: 0, isNewMultiplier: false), in: try context("pota"))
        XCTAssertEqual(told[.miscText], "US3315CA0001")
    }

    func testASweepstakesExchange() throws {
        let row = try XCTUnwrap(rows("arrlsscw").last)
        XCTAssertEqual(["serial", "precedence", "check", "section"].map { row.rcvd[$0] }, ["102", "M", "05", "ONS"])
        var contact = try XCTUnwrap(Self.recorded["arrlsscw"]?.first)
        contact[.check] = "0"
        XCTAssertEqual(try N1MMTranslation.row(contact, previous: nil, in: context("arrlsscw")).rcvd["check"], "00", "licensed in 2000")
    }

    /// N1MM's general log has a name, which here comes from the callbook.
    func testASpecialEventsNameAndNote() throws {
        let row = try XCTUnwrap(rows("specialevent").first { $0.call == "K1AAM" })
        XCTAssertEqual([row.callbook?.name, row.callbook?.source, row.notes], ["BOB", "N1MM", "HELLO"])
    }

    /// Where N1MM spells a place its own way, both ways.
    func testPlacesSpeltDifferently() {
        let taken: Set = ["NL", "MD", "DC"]
        let alabama = N1MMLayout.Places(spelling: ["DC": "MD"])
        XCTAssertEqual(alabama.theirs("DC", call: "K3DCX"), "MD")
        XCTAssertEqual(alabama.ours("MD", call: "K3DCX", accepted: taken), "MD")
        let ontario = N1MMLayout.Places(newfoundland: ["NF", "LB"])
        XCTAssertEqual(ontario.theirs("NL", call: "VO1XYZ"), "NF")
        XCTAssertEqual(ontario.theirs("NL", call: "VO2ABC"), "LB")
        XCTAssertEqual(ontario.ours("LB", call: "VO2ABC", accepted: taken), "NL")
        XCTAssertEqual(alabama.ours("NL", call: "VO2ABC", accepted: ["NF", "LB"]), "LB")
        XCTAssertEqual(alabama.ours("NL", call: "VO1ABC", accepted: ["NF", "LB"]), "NF")
        let renamed = N1MMLayout.Places(spelling: ["LNI": "LAN"])
        XCTAssertEqual(renamed.ours("LAN", call: "KH6AZH", accepted: ["LNI", "OAH"]), "LNI")
    }

    /// An edit N1MM makes to something else leaves what was typed here.
    func testAPlaceIsKeptAsItWasTypedHere() throws {
        let context = try context("alqp"), was = try XCTUnwrap(Self.recorded["alqp"]?.first { $0[.call] == "K3DCX" })
        var mine = try N1MMTranslation.row(was, previous: nil, in: context)
        mine.rcvd[ExchangeElementID.location] = "DC"
        XCTAssertEqual(try N1MMTranslation.row(was, previous: mine, in: context).theirLoc, "DC")
        var moved = was
        moved[.exchange1] = "VA"
        XCTAssertEqual(try N1MMTranslation.row(moved, previous: mine, in: context).theirLoc, "VA")
    }
}
