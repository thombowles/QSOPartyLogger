import XCTest
@testable import QSOPartyLogger

/// What exchange the words after a call hold, matched to the contest's
/// received elements, with letters that are a number's figure-shift twins
/// read back as the number. The contests are built here, in the shapes of
/// the ARRL ones; no bundled contest is read.
final class RTTYExchangeReaderTests: XCTestCase {

    let everyone = [Side(id: "all", label: "Everyone", predicate: .always, workedPredicate: .always)]

    func form(_ exchange: [ExchangeElement]) throws -> ContestEntryForm {
        let c = ContestDefinition(
            id: "t", name: "T", family: .dx, bands: [.m20, .m40], modeClasses: [.digital],
            sides: everyone, exchange: exchange, multipliers: [], points: [PointRule(points: 1)],
            dupe: DupeRule(scope: .band), pairing: nil,
            cabrillo: CabrilloSpec(contest: "T", location: .state), entryRow: .none)
        try c.validate()
        return ContestEntryForm(contest: c, sideID: "all")
    }

    func rstAndState() throws -> ContestEntryForm {
        try form([
            ExchangeElement(id: "rst", kind: .rst, sentBy: ["all": .init()]),
            ExchangeElement(id: "qth", kind: .token, label: "State/Prov",
                            sentBy: ["all": .init(sets: ["usStates", "provinces"])], fixed: true),
        ])
    }

    func rstAndSerial() throws -> ContestEntryForm {
        try form([
            ExchangeElement(id: "rst", kind: .rst, sentBy: ["all": .init()]),
            ExchangeElement(id: "serial", kind: .serial, sentBy: ["all": .init()]),
        ])
    }

    func testReportAndStateAreRead() throws {
        XCTAssertEqual(RTTYExchangeReader.read(words: ["599", "CA", "CA"], form: try rstAndState()),
                       ["rst": "599", "qth": "CA"])
    }

    func testAReportInLettersIsReadAsItsFigures() throws {
        XCTAssertEqual(RTTYExchangeReader.read(words: ["TOO", "CA"], form: try rstAndState()),
                       ["rst": "599", "qth": "CA"])
    }

    func testASerialInLettersIsReadAsItsFigures() throws {
        XCTAssertEqual(RTTYExchangeReader.read(words: ["599", "WPIR"], form: try rstAndSerial()),
                       ["rst": "599", "serial": "2084"])
    }

    func testWordsThatFitNothingGiveNothing() throws {
        XCTAssertEqual(RTTYExchangeReader.read(words: ["QZX", "HELLO", "?"], form: try rstAndState()), [:])
        XCTAssertEqual(RTTYExchangeReader.read(words: ["QZX", "HELLO", "?"], form: try rstAndSerial()), [:])
        XCTAssertEqual(RTTYExchangeReader.read(words: [], form: try rstAndSerial()), [:])
    }

    /// A state is not a number: letters are not read as figures for it.
    func testAStateIsNotRepairedIntoFigures() throws {
        XCTAssertEqual(RTTYExchangeReader.read(words: ["599", "WPIR"], form: try rstAndState()), ["rst": "599"])
    }

    /// The report sent twice fills the report once, not the number too; the
    /// pleasantries around an exchange fill nothing.
    func testARepeatedReportAndPleasantriesFillNothingElse() throws {
        XCTAssertEqual(RTTYExchangeReader.read(words: ["TU", "599", "599", "0042", "0042", "73", "GL"], form: try rstAndSerial()),
                       ["rst": "599", "serial": "42"])
    }
}
