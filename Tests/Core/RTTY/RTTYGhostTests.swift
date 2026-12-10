import XCTest
@testable import QSOPartyLogger

/// The ghost call drawn from the calls heard (design 2026-12-09, "Ghost
/// call"; rulings R2, R19), the words an offered exchange reads, and the
/// Align target — pure, on an injected clock.
final class RTTYGhostTests: XCTestCase {

    private let t0 = Date(timeIntervalSince1970: 1_800_000_000)

    /// Newest first, as `RTTYStore.heard` holds them.
    private func heard(_ calls: [(String, TimeInterval)]) -> [RTTYHeardCall] {
        calls.map { RTTYHeardCall(call: $0.0, isListed: true, heardAt: t0.addingTimeInterval($0.1)) }
    }

    private func verdicts(_ table: [String: SpotStatus]) -> (String) -> SpotStatus {
        { table[$0] ?? .unworked }
    }

    private func best(_ calls: [RTTYHeardCall], _ table: [String: SpotStatus] = [:], running: Bool = false,
                      endedAt: Date? = nil, transmitting: Bool = false) -> String? {
        RTTYGhost.best(in: calls, status: verdicts(table), myCall: "KE5CW", running: running,
                       transmissionEndedAt: endedAt, isTransmitting: transmitting)?.call
    }

    // MARK: Which call heard

    func testANewMultiplierOutranksANewerNewStation() {
        let calls = heard([("N6RO", 20), ("K5ZD", 10), ("W1AW", 5)])
        XCTAssertEqual(best(calls, ["K5ZD": .neededMultiplier]), "K5ZD")
    }

    func testAmongEqualsTheNewestWins() {
        let calls = heard([("N6RO", 20), ("K5ZD", 10)])
        XCTAssertEqual(best(calls), "N6RO")
        XCTAssertEqual(best(calls, ["N6RO": .neededMultiplier, "K5ZD": .neededMultiplier]), "N6RO")
    }

    func testADupeIsNeverTheGhost() {
        XCTAssertEqual(best(heard([("N6RO", 20), ("K5ZD", 10)]), ["N6RO": .worked]), "K5ZD")
        XCTAssertNil(best(heard([("N6RO", 20)]), ["N6RO": .worked]))
    }

    func testOwnCallIsNeverTheGhost() {
        XCTAssertNil(best(heard([("KE5CW", 20)]), ["KE5CW": .neededMultiplier]))
        XCTAssertEqual(best(heard([("KE5CW", 20), ("K5ZD", 10)])), "K5ZD")
    }

    // MARK: Running (ruling R19)

    func testRunningWithNoTransmissionYetHasNoGhost() {
        XCTAssertNil(best(heard([("K5ZD", 10)]), running: true, endedAt: nil))
    }

    func testRunningOnlyACallHeardSinceTheLastTransmissionEnded() {
        let calls = heard([("N6RO", 30), ("K5ZD", 10)])
        let ended = t0.addingTimeInterval(20)
        XCTAssertEqual(best(calls, ["K5ZD": .neededMultiplier], running: true, endedAt: ended), "N6RO",
                       "K5ZD was heard before the transmission ended, multiplier or not")
        XCTAssertNil(best(heard([("K5ZD", 10)]), running: true, endedAt: ended))
    }

    func testRunningNothingWhileTransmitting() {
        XCTAssertNil(best(heard([("N6RO", 30)]), running: true, endedAt: t0, transmitting: true))
    }

    func testSearchingTheTransmitterDoesNotMatter() {
        XCTAssertEqual(best(heard([("K5ZD", 10)]), running: false, endedAt: t0.addingTimeInterval(20)), "K5ZD")
    }

    // MARK: Heard call or spot under the VFO

    private func spot(_ call: String, source: SpotSource = .cluster) -> Spot {
        Spot(call: call, freqKHz: 14_085.2, spotter: "", comment: "", receivedAt: t0, source: source)
    }

    func testSearchingAHeardCallThirtySecondsOldOutranksTheSpot() {
        let heardSpot = spot("K5ZD", source: .heard)
        let at30 = RTTYGhost.frame(spot: spot("W1AW"), heard: heardSpot, heardAt: t0, running: false,
                                   now: t0.addingTimeInterval(30))
        XCTAssertEqual(at30?.call, "K5ZD")
        let at31 = RTTYGhost.frame(spot: spot("W1AW"), heard: heardSpot, heardAt: t0, running: false,
                                   now: t0.addingTimeInterval(31))
        XCTAssertEqual(at31?.call, "W1AW", "an older heard call does not outrank the spot")
    }

    func testSearchingAnOldHeardCallIsTheGhostWhereNoSpotIs() {
        let frame = RTTYGhost.frame(spot: nil, heard: spot("K5ZD", source: .heard), heardAt: t0, running: false,
                                    now: t0.addingTimeInterval(600))
        XCTAssertEqual(frame?.call, "K5ZD")
    }

    func testNoHeardCallLeavesTheSpot() {
        XCTAssertEqual(RTTYGhost.frame(spot: spot("W1AW"), heard: nil, heardAt: nil, running: false, now: t0)?.call,
                       "W1AW")
        XCTAssertNil(RTTYGhost.frame(spot: nil, heard: nil, heardAt: nil, running: true, now: t0))
    }

    func testRunningTheHeardCallIsTheGhost() {
        let frame = RTTYGhost.frame(spot: nil, heard: spot("K5ZD", source: .heard), heardAt: t0, running: true,
                                    now: t0.addingTimeInterval(600))
        XCTAssertEqual(frame?.source, .heard)
    }

    // MARK: The words an offer reads

    func testTheWordsAfterTheCallAreRead() {
        XCTAssertEqual(RTTYOfferWords.words(in: "KE5CW K5ZD 599 MA MA K5ZD", call: "K5ZD", otherCalls: ["K5ZD"]),
                       ["599", "MA", "MA"])
    }

    func testATransmissionWithAnotherCallHeardIsAnotherStations() {
        XCTAssertNil(RTTYOfferWords.words(in: "N6RO 599 CA CA", call: "K5ZD", otherCalls: ["K5ZD", "N6RO"]))
    }

    func testATransmissionWithNoCallIsReadWhole() {
        XCTAssertEqual(RTTYOfferWords.words(in: "TU 599 MA MA", call: "K5ZD", otherCalls: ["N6RO"]),
                       ["TU", "599", "MA", "MA"])
    }

    func testAnEmptyCallFieldReadsNothing() {
        XCTAssertNil(RTTYOfferWords.words(in: "599 MA MA", call: "", otherCalls: []))
    }
}
