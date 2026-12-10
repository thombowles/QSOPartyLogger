import XCTest
@testable import QSOPartyLogger

final class BaudotTests: XCTestCase {

    private func decode(_ codes: [UInt8], unshiftOnSpace: Bool = true) -> String {
        var d = Baudot.Decoder()
        d.unshiftOnSpace = unshiftOnSpace
        return String(codes.compactMap { d.decode($0) })
    }

    func testShiftCodes() {
        XCTAssertEqual(Baudot.letters, 0x1F)
        XCTAssertEqual(Baudot.figures, 0x1B)
    }

    func testFiguresShiftBeforeEachFiveWhenUnshiftingOnSpace() {
        let codes = Baudot.encode("K5 5")
        XCTAssertEqual(codes.filter { $0 == Baudot.figures }.count, 2)
        XCTAssertEqual(codes, [0x0F, 0x1B, 0x10, 0x04, 0x1B, 0x10])
    }

    func testOneFiguresShiftWithoutUnshiftOnSpace() {
        let codes = Baudot.encode("K5 5", unshiftOnSpace: false)
        XCTAssertEqual(codes.filter { $0 == Baudot.figures }.count, 1)
        XCTAssertEqual(codes, [0x0F, 0x1B, 0x10, 0x04, 0x10])
    }

    func testLettersShiftReturnsFromFigures() {
        XCTAssertEqual(Baudot.encode("5K"), [0x1B, 0x10, 0x1F, 0x0F])
    }

    func testRoundTrips() {
        for text in ["CQ RU K5ZD K5ZD CQ", "599 CA"] {
            XCTAssertEqual(decode(Baudot.encode(text)), text)
            XCTAssertEqual(decode(Baudot.encode(text, unshiftOnSpace: false), unshiftOnSpace: false), text)
        }
    }

    /// Only a space unshifts the decoder. The sender re-sends FIGS after a
    /// line break all the same (a receiver that does unshift there reads
    /// it right); the decoder stays in figures across one, so figures sent
    /// by a station that does not re-send FIGS still read as figures.
    func testOnlyASpaceUnshiftsTheDecoderAndTheSenderReSendsFiguresAfterALineBreak() {
        XCTAssertEqual(Baudot.encode("5\r\n5"), [0x1B, 0x10, 0x08, 0x02, 0x1B, 0x10])
        XCTAssertEqual(decode(Baudot.encode("05\r\n12 34")), "05\r\n12 34")
        // FIGS 5 CR LF and the same code again, with no FIGS: still a 5.
        XCTAssertEqual(decode([0x1B, 0x10, 0x08, 0x02, 0x10]), "5\r\n5")
        // The same after a space is the letter.
        XCTAssertEqual(decode([0x1B, 0x10, 0x04, 0x10]), "5 T")
    }

    func testDecoderWithoutUnshiftStaysInFigures() {
        // FIGS 5 SP 5: still figures after the space.
        XCTAssertEqual(decode([0x1B, 0x10, 0x04, 0x10], unshiftOnSpace: false), "5 5")
        // With unshift on space the second 5 is the letter T.
        XCTAssertEqual(decode([0x1B, 0x10, 0x04, 0x10], unshiftOnSpace: true), "5 T")
    }

    func testTwins() {
        XCTAssertEqual(Baudot.figuresTwin(of: "TOO"), "599")
        XCTAssertEqual(Baudot.figuresTwin(of: "WPIR"), "2084")
        XCTAssertEqual(Baudot.lettersTwin(of: "599"), "TOO")
        XCTAssertEqual(Baudot.lettersTwin(of: "2084"), "WPIR")
        XCTAssertNil(Baudot.figuresTwin(of: "K5"))
        XCTAssertNil(Baudot.figuresTwin(of: "S"))       // S is the bell in figures
        XCTAssertNil(Baudot.figuresTwin(of: ""))
        XCTAssertNil(Baudot.lettersTwin(of: "5A"))
    }

    func testCaseIsFolded() {
        XCTAssertEqual(Baudot.encode("k5zd"), Baudot.encode("K5ZD"))
    }

    func testUnsendableAreReportedAndDropped() {
        XCTAssertEqual(Baudot.unsendable(in: "A@é\t"), ["@", "é", "\t"])
        XCTAssertEqual(Baudot.encode("A@é\t"), Baudot.encode("A"))
        XCTAssertEqual(Baudot.unsendable(in: "CQ K5 \r\n"), [])
    }

    func testEmpty() {
        XCTAssertEqual(Baudot.encode(""), [])
    }

    func testEveryCodeInBothShiftsDecodesWithoutTrapping() {
        var d = Baudot.Decoder()
        for shift in [Baudot.letters, Baudot.figures] {
            _ = d.decode(shift)
            for code in UInt8(0)...31 { _ = d.decode(code) }
        }
        _ = d.decode(0xFF)    // stray high bits are masked, not a trap
        d.reset()
        XCTAssertEqual(d.decode(0x03), "A")
    }

    /// The code table is checked against the banked file, row by row.
    func testTableMatchesBankedResearch() throws {
        let url = URL(fileURLWithPath: #filePath)
            .deletingLastPathComponent().deletingLastPathComponent()
            .deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/research/rtty_ustty_table.md")
        // A missing banked source is a failure, never a skip: the table is
        // only as good as the file it is checked against (Article 1).
        let text = try XCTUnwrap(try? String(contentsOf: url, encoding: .utf8),
                                 "docs/research/rtty_ustty_table.md not readable")
        func character(_ cell: String) -> Character? {
            switch cell {
            case "SP": return " "
            case "CR": return "\r"
            case "LF": return "\n"
            case "NUL", "BEL", "FIGS", "LTRS": return nil
            default:
                XCTAssertEqual(cell.count, 1, "cell \(cell)")
                return cell.first
            }
        }
        var rows = 0
        for line in text.split(separator: "\n") where line.hasPrefix("| 0x") {
            let cells = line.split(separator: "|", omittingEmptySubsequences: false)
                .map { $0.trimmingCharacters(in: .whitespaces) }
            guard cells.count == 6 else { continue }   // the differences table has fewer columns
            let code = try XCTUnwrap(UInt8(cells[1].dropFirst(2), radix: 16))
            XCTAssertEqual(UInt8(cells[2], radix: 2), code)
            var letters = Baudot.Decoder()
            XCTAssertEqual(letters.decode(code), character(cells[3]), "letters 0x\(cells[1])")
            var figures = Baudot.Decoder()
            _ = figures.decode(Baudot.figures)
            XCTAssertEqual(figures.decode(code), character(cells[4]), "figures 0x\(cells[1])")
            rows += 1
        }
        XCTAssertEqual(rows, 32)
    }
}
