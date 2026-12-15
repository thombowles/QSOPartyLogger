import XCTest
@testable import QSOPartyLogger

/// Which callsigns a burst of decoded RTTY holds: shaped like a call with a
/// prefix the country file knows, and sent in context — twice, next to a
/// CQ word, or before an exchange — or known to a list.
final class RTTYCallFinderTests: XCTestCase {

    let at = Date(timeIntervalSince1970: 1_800_000_000)

    /// The country file's answer, as the app will give it.
    static let entity: @Sendable (String) -> Bool = { CTYTable.shared?.match(callsign: $0) != nil }

    func finder(listed: Set<String> = [], myCall: String = "KE5CW") -> RTTYCallFinder {
        RTTYCallFinder(myCall: myCall, entity: Self.entity,
                       isListed: { listed.contains($0) },
                       listedCalls: { text in listed.filter { $0.count >= 4 && text.contains($0) }.sorted() })
    }

    func burst(_ text: String, alternates: [String] = []) -> RTTYBurst {
        RTTYBurst(id: UUID(), startedAt: 0,
                  characters: text.map { RTTYCharacter(character: $0, confidence: 1, time: 0) },
                  isComplete: true, alternates: alternates)
    }

    func calls(_ text: String, listed: Set<String> = [], alternates: [String] = []) -> [String] {
        finder(listed: listed).calls(in: burst(text, alternates: alternates), at: at).map(\.call)
    }

    func testTheCountryFileIsThere() {
        XCTAssertNotNil(CTYTable.shared)
    }

    func testACallNextToCQIsFound() {
        XCTAssertEqual(calls("CQ RU K5ZD K5ZD CQ"), ["K5ZD"])
    }

    func testACallSentTwiceIsFound() {
        XCTAssertEqual(calls("W1AW W1AW"), ["W1AW"])
    }

    func testACallSentTwiceAfterGarbageIsFound() {
        XCTAssertEqual(calls("QZ V N6RO N6RO"), ["N6RO"])
    }

    func testASingleUnlistedCallWithNoContextIsNotFound() {
        XCTAssertEqual(calls("N6RO"), [])
        XCTAssertEqual(calls("QZ N6RO V"), [])
    }

    func testASingleListedCallIsFound() {
        XCTAssertEqual(calls("N6RO", listed: ["N6RO"]), ["N6RO"])
        XCTAssertEqual(calls("QZ N6RO V", listed: ["N6RO"]), ["N6RO"])
    }

    func testTwoDifferingCopiesSettleOnTheListedOne() {
        XCTAssertEqual(calls("K5ZO K5ZD", listed: ["K5ZD"]), ["K5ZD"])
    }

    func testAListedCallIsFoundInsideGarbage() {
        XCTAssertEqual(calls("XQK5ZDPL", listed: ["K5ZD"]), ["K5ZD"])
    }

    /// A call heard once is not garbage: a listed call inside it is another
    /// station, not the one sent.
    func testAListedCallIsNotFoundInsideAWellFormedCall() {
        XCTAssertEqual(calls("KK5ZD", listed: ["K5ZD"]), [])
        XCTAssertEqual(calls("AK5ZD", listed: ["K5ZD"]), [])
    }

    func testOwnCallIsNeverReturned() {
        XCTAssertEqual(calls("CQ KE5CW KE5CW", listed: ["KE5CW"]), [])
        XCTAssertEqual(calls("W1AW 599 CT KE5CW KE5CW"), ["W1AW"])
    }

    func testExchangeAndProsignsAreNotCalls() {
        for text in ["TU 599 CA CA", "5NN 5NN", "TX TX", "K K"] {
            XCTAssertEqual(calls(text), [], text)
        }
    }

    /// A finder whose entity check is the given closure, nothing listed.
    func calls(_ text: String, entity: @escaping @Sendable (String) -> Bool) -> [String] {
        RTTYCallFinder(myCall: "KE5CW", entity: entity, isListed: { _ in false }, listedCalls: { _ in [] })
            .calls(in: burst(text), at: at).map(\.call)
    }

    /// 3DA0 (Eswatini) and its kin: a figure and two letters before the
    /// call's own figure.
    func testADigitAndTwoLettersIsAPrefix() {
        XCTAssertEqual(calls("CQ RU 3DA0RU 3DA0RU CQ", entity: { $0.hasPrefix("3DA") }), ["3DA0RU"])
    }

    /// The wider shape is not a pass: the country file still decides.
    func testAThreeCharacterPrefixStillNeedsAnEntity() {
        XCTAssertEqual(calls("CQ RU 3DA0RU 3DA0RU CQ", entity: { _ in false }), [])
    }

    /// A report run into a state, a cut-figure serial, a report and a
    /// serial: none is shaped like a call, whatever the country file says.
    func testAReportAndStateAreNotACall() {
        for text in ["599TX", "5NN001", "599 0123"] {
            XCTAssertEqual(calls(text, entity: { _ in true }), [], text)
        }
    }

    /// A report with cut figures run into a serial or a state is not a call
    /// through the figure-and-two-letters prefix, though 5N is Nigeria and
    /// the country file would accept it.
    func testARunTogetherCutReportIsNotACall() {
        let first = calls("TU 5NN5NN 001", entity: { _ in true })
        XCTAssertFalse(first.contains("5NN5NN"), "\(first)")
        let second = calls("K5ZD 5NN1TX 5NN1TX", entity: { _ in true })
        XCTAssertFalse(second.contains("5NN1TX"), "\(second)")
        // A call sent once beside a run-together report is in no context
        // the finder knows (`5NN1TX` is not shaped like the exchange), so
        // the call beside it is pinned sent twice: the report sent twice
        // does not take its place.
        XCTAssertEqual(calls("K5ZD K5ZD 5NN1TX 5NN1TX", entity: { _ in true }), ["K5ZD"])
    }

    /// A real Nigerian call is still heard, through the two-character prefix.
    func testANigerianCallIsStillHeard() {
        XCTAssertEqual(calls("CQ RU 5N9XYZ 5N9XYZ CQ", entity: { $0.hasPrefix("5N") }), ["5N9XYZ"])
    }

    func testACallFollowedByTheExchangeIsFound() {
        XCTAssertEqual(calls("W1AW 599 CT"), ["W1AW"])
    }

    func testACallOnlyInAnAlternateIsReturned() {
        XCTAssertEqual(calls("CQ RU K5ZQ E K5Z", alternates: ["CQ RU K5ZD K5ZD"]), ["K5ZD"])
    }

    func testHeardCallCarriesListingAndTime() {
        let heard = finder(listed: ["K5ZD"]).calls(in: burst("CQ K5ZD W1AW W1AW"), at: at)
        XCTAssertEqual(heard, [RTTYHeardCall(call: "K5ZD", isListed: true, heardAt: at),
                               RTTYHeardCall(call: "W1AW", isListed: false, heardAt: at)])
    }

    /// The same burst asked again — as it grows, or after the merge swaps
    /// its text — gives an answer from that burst alone.
    func testTheAnswerIsAFunctionOfTheBurstAlone() {
        let f = finder()
        XCTAssertEqual(f.calls(in: burst("W1AW W1AW"), at: at).map(\.call), ["W1AW"])
        XCTAssertEqual(f.calls(in: burst("K1AW"), at: at).map(\.call), [])
        XCTAssertEqual(f.calls(in: burst("W1AW W1AW"), at: at).map(\.call), ["W1AW"])
    }

    /// Noise prints random characters. Ten thousand random strings of the
    /// code's letters, figures and spaces: nothing traps, and with nothing
    /// listed fewer than 1 % of them yield a call.
    func testRandomTextRarelyYieldsACall() {
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789-?:$!&#'()\"/.,;     ")
        var state: UInt64 = 0x5EED
        func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
        let f = finder()
        var hits = 0
        for _ in 0..<10_000 {
            let length = 1 + Int(next() % 60)
            let text = String((0..<length).map { _ in alphabet[Int(next() % UInt64(alphabet.count))] })
            if !f.calls(in: burst(text), at: at).isEmpty { hits += 1 }
        }
        print("RTTY call finder: \(hits) of 10 000 random strings yielded a call")
        XCTAssertLessThan(hits, 100, "\(hits) of 10 000 random strings yielded a call")
    }
}
