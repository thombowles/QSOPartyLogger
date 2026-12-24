import XCTest
@testable import QSOPartyLogger

/// The window's side of the marked multipliers: what a click, the menu and
/// ⌘G tune to, and when the board is redrawn.
@MainActor
final class SpottedMultModelTests: XCTestCase {

    private final class Bench {
        var spots: [Spot] = []
        var log = ContestLog(partyID: "alqp")
        var generation = 0
        var position = SpottedMultModel.Position(band: .m40, mode: .cw, kHz: 7000)
        var tuned: [String] = []
    }

    private func bench() throws -> (SpottedMultModel, Bench) {
        let party = try XCTUnwrap(PartyCatalog.party(id: "alqp"))
        let bench = Bench()
        bench.log.myLocation = .outOfState(location: "TX")
        let model = SpottedMultModel()
        model.inputs = {
            .init(spots: bench.spots, options: .init(), log: bench.log, generation: bench.generation,
                  party: party, contest: nil,
                  multiplierKeys: ScoreEngine.score(log: bench.log, party: party).multiplierKeys)
        }
        model.position = { bench.position }
        model.onTune = { spot in
            bench.tuned.append(spot.call)
            bench.position = .init(band: spot.band ?? .m40, mode: .cw, kHz: spot.freqKHz)
        }
        return (model, bench)
    }

    private func spot(_ call: String, _ kHz: Double, _ county: String, age: TimeInterval = 0) -> Spot {
        Spot(call: call, freqKHz: kHz, spotter: "N4EMP", comment: "",
             receivedAt: Date(timeIntervalSince1970: 1_800_000_000 - age), county: county, source: .hub)
    }

    func testAClickTunesAndASecondGoesToTheNextStation() throws {
        let (model, bench) = try bench()
        bench.spots = [spot("K4A", 14030, "BALD"), spot("K4B", 7030, "BALD")]
        let bald = SpottedMultBoard.Mult(classID: "county", value: "BALD")
        model.tune(to: bald)
        model.tune(to: bald)
        XCTAssertEqual(bench.tuned, ["K4B", "K4A"], "this band first")
    }

    func testTheMenuTunesToTheStationPicked() throws {
        let (model, bench) = try bench()
        bench.spots = [spot("K4A", 14030, "BALD"), spot("K4B", 7030, "BALD")]
        model.refresh()
        let station = try XCTUnwrap(model.board.open("county", "BALD", held: []).last)
        model.tune(to: station)
        XCTAssertEqual(bench.tuned, ["K4A"])
    }

    func testSteppingWalksNeededMultipliersAcrossBandsAndWraps() throws {
        let (model, bench) = try bench()
        bench.spots = [spot("K4C", 14030, "MDSN"), spot("K4B", 7030, "BALD"), spot("K4A", 3540, "MOBI")]
        for _ in 0..<3 { model.step(.up) }
        model.step(.down)
        XCTAssertEqual(bench.tuned, ["K4B", "K4C", "K4A", "K4C"])
    }

    func testWithNothingSpottedNothingTunes() throws {
        let (model, bench) = try bench()
        model.step(.up)
        model.tune(to: .init(classID: "county", value: "BALD"))
        XCTAssertEqual(bench.tuned, [])
    }

    func testTheBoardFollowsTheSpotsAndTheLog() throws {
        let (model, bench) = try bench()
        bench.spots = [spot("K4B", 7030, "BALD")]
        model.refresh()
        XCTAssertEqual(model.board.stations.count, 1)
        bench.log.qsos = [QSO(call: "K4X", band: .m40, modeClass: .cw, rawMode: "CW", rstSent: "599",
                              rstRcvd: "599", myLoc: "TX", theirLoc: "BALD")]
        bench.generation += 1
        model.refresh()
        XCTAssertEqual(model.board, .empty)
        bench.spots.append(spot("K4C", 7040, "MDSN"))
        model.refresh()
        XCTAssertEqual(model.board.stations.keys.map(\.value), ["MDSN"])
    }

    func testStoppingLetsGoOfTheWindow() throws {
        let (model, bench) = try bench()
        bench.spots = [spot("K4B", 7030, "BALD")]
        model.stop()
        model.step(.up)
        XCTAssertEqual(bench.tuned, [])
    }

    func testTheTooltipListsTheStationsAndSaysWhatAClickDoes() {
        func station(_ n: Int, _ basis: SpottedMult.Basis) -> SpottedMultBoard.Station {
            .init(id: "\(n)", call: "K\(n)A", freqKHz: 7030 + Double(n), band: .m40, mode: .cw, basis: basis, scope: "")
        }
        XCTAssertEqual(SpottedMultChip<Never>.helpText("Baldwin", stations: [station(1, .archive)]),
                       "Baldwin\nK1A  7031.0 CW — from an earlier log\nClick to tune")
        let many = SpottedMultChip<Never>.helpText("", stations: (1...8).map { station($0, .spot) })
        XCTAssertTrue(many.contains("and 2 more"))
        XCTAssertTrue(many.hasSuffix("click again for the next one"))
    }
}
