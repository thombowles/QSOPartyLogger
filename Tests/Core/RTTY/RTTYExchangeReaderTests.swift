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

    /// A report, a state, or a number — the Roundup's shape before the worked
    /// side is known: W/VE send a state, DX a number.
    func rstStateOrSerial() throws -> ContestEntryForm {
        try form([
            ExchangeElement(id: "rst", kind: .rst, sentBy: ["all": .init()]),
            ExchangeElement(id: "qth", kind: .token, label: "State/Prov",
                            sentBy: ["all": .init(sets: ["usStates", "provinces"])], fixed: true),
            ExchangeElement(id: "serial", kind: .serial, sentBy: ["all": .init()]),
        ])
    }

    /// RTTY sends figures, never CW's cut numbers: words like AN, ANN or AA
    /// are not a report, and nothing is offered for them.
    func testCutNumbersAreNotReadAsAReport() throws {
        for word in ["AN", "ANN", "AA", "5NN", "TNN"] {
            XCTAssertEqual(RTTYExchangeReader.read(words: [word], form: try rstAndSerial()), [:], word)
            XCTAssertEqual(RTTYExchangeReader.read(words: [word], form: try rstAndState()), [:], word)
        }
    }

    /// The figure-shift repair is a different thing and stays: TOO is 599.
    func testTheFigureShiftTwinStillReads() throws {
        XCTAssertEqual(RTTYExchangeReader.read(words: ["TOO"], form: try rstAndSerial()), ["rst": "599"])
    }

    /// A DX station's number 73, sent after the report, is its number — a
    /// 73 is a sign-off only once the exchange has been read.
    func testADXSerialOf73IsOffered() throws {
        XCTAssertEqual(RTTYExchangeReader.read(words: ["599", "73", "73"], form: try rstAndSerial()),
                       ["rst": "599", "serial": "73"])
        XCTAssertEqual(RTTYExchangeReader.read(words: ["599", "73", "73"], form: try rstStateOrSerial()),
                       ["rst": "599", "serial": "73"])
    }

    func testA73AfterTheExchangeIsStillASignOff() throws {
        XCTAssertEqual(RTTYExchangeReader.read(words: ["599", "TX", "TX", "73"], form: try rstStateOrSerial()),
                       ["rst": "599", "qth": "TX"])
        XCTAssertEqual(RTTYExchangeReader.read(words: ["TU", "73"], form: try rstStateOrSerial()), [:],
                       "before any report, a sign-off")
    }

    /// The report sent twice fills the report once, not the number too; the
    /// pleasantries around an exchange fill nothing.
    func testARepeatedReportAndPleasantriesFillNothingElse() throws {
        XCTAssertEqual(RTTYExchangeReader.read(words: ["TU", "599", "599", "0042", "0042", "73", "GL"], form: try rstAndSerial()),
                       ["rst": "599", "serial": "42"])
    }
}
