import XCTest
@testable import QSOPartyLogger

final class DecodeListTests: XCTestCase {
    private func ms(_ h: UInt32, _ m: UInt32, _ s: UInt32) -> UInt32 { ((h * 60 + m) * 60 + s) * 1000 }

    private func decode(_ message: String, at time: UInt32) -> WSJTXDecode {
        WSJTXDecode(id: "WSJT-X", isNew: true, timeMs: time, snr: -7, deltaTime: 0.1,
                    deltaFrequency: 1500, mode: "~", message: message,
                    lowConfidence: false, offAir: false)
    }

    func testCallerGrammar() {
        let cases: [(String, String, String?)] = [
            ("CQ K1ABC FN42", "K1ABC", "FN42"),
            ("CQ DX K1ABC FN42", "K1ABC", "FN42"),
            ("CQ POTA W9XYZ EN52", "W9XYZ", "EN52"),
            ("CQ 290 K1ABC FN42", "K1ABC", "FN42"),
            ("CQ K1ABC/P", "K1ABC/P", nil),
            ("CQ K1ABC", "K1ABC", nil),
            ("QRZ K1ABC FN42", "K1ABC", "FN42"),
            ("CQ K1ABC RR73", "K1ABC", nil),
            ("CQ <PJ4/K1ABC>", "PJ4/K1ABC", nil),
            ("  CQ K1ABC FN42  ", "K1ABC", "FN42"),
            ("cq k1abc fn42", "K1ABC", "FN42"),
            ("CQ\tK1ABC \u{00A0}FN42", "K1ABC", "FN42"),
        ]
        for (message, call, grid) in cases {
            let got = DecodeList.caller(in: message)
            XCTAssertEqual(got?.call, call, message)
            XCTAssertEqual(got?.grid, grid, message)
        }
        for message in ["K1ABC W9XYZ -07", "W9XYZ K1ABC RR73", "CQ", "CQ DX",
                        "TNX BOB 73 GL", "", "   ", "CQ ÄÖÜ ÉÈ", "CQ 🙂1A",
                        "CQ " + String(repeating: "A1", count: 5000)] {
            XCTAssertNil(DecodeList.caller(in: message), message)
        }
    }

    func testOnlyCallersAreListed() {
        var list = DecodeList()
        list.add(decode("K1ABC W9XYZ -07", at: ms(18, 52, 0)), status: .unworked)
        list.add(decode("CQ K1ABC FN42", at: ms(18, 52, 0)), status: .unworked)
        XCTAssertEqual(list.entries.map(\.call), ["K1ABC"])
        XCTAssertEqual(list.entries.first?.grid, "FN42")
    }

    func testNewestPeriodFirst() {
        var list = DecodeList()
        list.add(decode("CQ A1AAA", at: ms(18, 52, 0)), status: .unworked)
        list.add(decode("CQ B1BBB", at: ms(18, 52, 0)), status: .unworked)
        list.add(decode("CQ C1CCC", at: ms(18, 52, 15)), status: .unworked)
        XCTAssertEqual(list.entries.map(\.call), ["C1CCC", "A1AAA", "B1BBB"])
        // A late decode of the earlier period lands with its period, after its arrivals.
        list.add(decode("CQ D1DDD", at: ms(18, 52, 0)), status: .unworked)
        XCTAssertEqual(list.entries.map(\.call), ["C1CCC", "A1AAA", "B1BBB", "D1DDD"])
        list.add(decode("CQ E1EEE", at: ms(18, 51, 45)), status: .unworked)
        XCTAssertEqual(list.entries.last?.call, "E1EEE")
    }

    func testDayRolloverPutsTheNewPeriodOnTop() {
        var list = DecodeList()
        list.add(decode("CQ A1AAA", at: ms(23, 59, 30)), status: .unworked)
        list.add(decode("CQ B1BBB", at: ms(23, 59, 45)), status: .unworked)
        list.add(decode("CQ C1CCC", at: ms(0, 0, 0)), status: .unworked)
        XCTAssertEqual(list.entries.map(\.call), ["C1CCC", "B1BBB", "A1AAA"])
        list.add(decode("CQ D1DDD", at: ms(0, 0, 15)), status: .unworked)
        XCTAssertEqual(list.entries.first?.call, "D1DDD")
        list.add(decode("CQ E1EEE", at: ms(23, 59, 45)), status: .unworked)
        XCTAssertEqual(list.entries.map(\.call), ["D1DDD", "C1CCC", "B1BBB", "E1EEE", "A1AAA"])
    }

    func testSameCallIsReplacedNotRepeated() {
        var list = DecodeList()
        list.add(decode("CQ K1ABC FN42", at: ms(18, 52, 0)), status: .unworked)
        list.add(decode("CQ W9XYZ EN52", at: ms(18, 52, 0)), status: .unworked)
        list.add(decode("CQ k1abc FN43", at: ms(18, 52, 15)), status: .worked)
        XCTAssertEqual(list.entries.map(\.call), ["K1ABC", "W9XYZ"])
        XCTAssertEqual(list.entries.first?.grid, "FN43")
        XCTAssertEqual(list.entries.first?.status, .worked)
    }

    func testListIsCappedAtSixty() {
        var list = DecodeList()
        for i in 0..<70 {
            list.add(decode("CQ K\(i)AB", at: ms(10, 0, 0) + UInt32(i) * 15_000), status: .unworked)
        }
        XCTAssertEqual(list.entries.count, 60)
        XCTAssertEqual(list.entries.first?.call, "K69AB")
        XCTAssertEqual(list.entries.last?.call, "K10AB")
    }

    func testSelectionSurvivesNewDecodes() {
        var list = DecodeList()
        list.add(decode("CQ A1AAA", at: ms(18, 52, 0)), status: .unworked)
        list.add(decode("CQ B1BBB", at: ms(18, 52, 15)), status: .unworked)
        list.moveSelection(by: 1)
        list.moveSelection(by: 1)
        let id = list.selected?.id
        XCTAssertEqual(list.selected?.call, "A1AAA")
        list.add(decode("CQ C1CCC", at: ms(18, 52, 30)), status: .unworked)
        XCTAssertEqual(list.selectedID, id)
        XCTAssertEqual(list.selected?.call, "A1AAA")
    }

    func testSelectionOfADroppedEntryMovesToNothing() {
        var list = DecodeList()
        list.add(decode("CQ A1AAA", at: ms(10, 0, 0)), status: .unworked)
        list.moveSelection(by: 1)
        XCTAssertNotNil(list.selected)
        for i in 1...60 {
            list.add(decode("CQ K\(i)AB", at: ms(10, 0, 0) + UInt32(i) * 15_000), status: .unworked)
        }
        XCTAssertNil(list.selectedID)
        XCTAssertNil(list.selected)
    }

    func testMoveSelectionClamps() {
        var list = DecodeList()
        for i in 0..<3 {
            list.add(decode("CQ K\(i)AB", at: ms(10, 0, 0) + UInt32(i) * 15_000), status: .unworked)
        }
        list.moveSelection(by: 1)
        list.moveSelection(by: 100)
        XCTAssertEqual(list.selected?.call, "K0AB")
        list.moveSelection(by: -100)
        XCTAssertEqual(list.selected?.call, "K2AB")
        list.moveSelection(by: Int.min)
        XCTAssertEqual(list.selected?.call, "K2AB")
        list.moveSelection(by: Int.max)
        XCTAssertEqual(list.selected?.call, "K0AB")
    }

    func testMoveSelectionFromNothingPicksTheFirst() {
        var list = DecodeList()
        list.moveSelection(by: 1)
        XCTAssertNil(list.selectedID)
        list.add(decode("CQ A1AAA", at: ms(10, 0, 0)), status: .unworked)
        list.add(decode("CQ B1BBB", at: ms(10, 0, 15)), status: .unworked)
        list.moveSelection(by: 1)
        XCTAssertEqual(list.selected?.call, "B1BBB")
    }

    func testClearDropsEntriesAndSelection() {
        var list = DecodeList()
        list.add(decode("CQ A1AAA", at: ms(10, 0, 0)), status: .unworked)
        list.moveSelection(by: 1)
        list.clear()
        XCTAssertTrue(list.entries.isEmpty)
        XCTAssertNil(list.selectedID)
    }

    func testRestatusRewritesEveryEntry() {
        var list = DecodeList()
        list.add(decode("CQ A1AAA", at: ms(10, 0, 0)), status: .unworked)
        list.add(decode("CQ B1BBB", at: ms(10, 0, 0)), status: .unworked)
        list.rejudge {
            $0.call == "A1AAA" ? .init(status: .worked) : .init(status: .neededMultiplier, need: "new state TX")
        }
        XCTAssertEqual(list.entries.map(\.status), [.worked, .neededMultiplier])
    }

    private func fullList(from start: UInt32) -> DecodeList {
        var list = DecodeList()
        for i in 0..<60 {
            list.add(decode("CQ K\(i)AB", at: start + UInt32(i) * 15_000), status: .unworked)
        }
        return list
    }

    func testADecodeAfterALongGapGoesOnTop() {
        var list = fullList(from: ms(8, 0, 0))
        list.add(decode("CQ W9NEW", at: ms(21, 0, 0)), status: .unworked)
        XCTAssertEqual(list.entries.first?.call, "W9NEW")
        XCTAssertEqual(list.entries.count, 60)
        XCTAssertFalse(list.entries.contains { $0.call == "K0AB" })
        XCTAssertTrue(list.entries.contains { $0.call == "K1AB" })
    }

    func testADecodeAfterALongGapTheOtherWayRoundTheClock() {
        var list = fullList(from: ms(21, 0, 0))
        list.add(decode("CQ W9NEW", at: ms(8, 0, 0)), status: .unworked)
        XCTAssertEqual(list.entries.first?.call, "W9NEW")
        XCTAssertEqual(list.entries.count, 60)
        XCTAssertFalse(list.entries.contains { $0.call == "K0AB" })
    }

    func testALateDecodeWithinTwoMinutesSitsWithItsPeriod() {
        var list = DecodeList()
        list.add(decode("CQ A1AAA", at: ms(18, 52, 0)), status: .unworked)
        list.add(decode("CQ B1BBB", at: ms(18, 52, 15)), status: .unworked)
        list.add(decode("CQ C1CCC", at: ms(18, 52, 30)), status: .unworked)
        list.add(decode("CQ D1DDD", at: ms(18, 52, 15)), status: .unworked)
        XCTAssertEqual(list.entries.map(\.call), ["C1CCC", "B1BBB", "D1DDD", "A1AAA"])
        // Exactly two minutes behind is still late.
        list.add(decode("CQ E1EEE", at: ms(18, 50, 30)), status: .unworked)
        XCTAssertEqual(list.entries.last?.call, "E1EEE")
    }

    func testADecodeJustOutsideTheLateWindowGoesOnTop() {
        var list = DecodeList()
        list.add(decode("CQ A1AAA", at: ms(18, 52, 30)), status: .unworked)
        list.add(decode("CQ B1BBB", at: ms(18, 50, 29)), status: .unworked)
        XCTAssertEqual(list.entries.map(\.call), ["B1BBB", "A1AAA"])
    }

    func testAnOlderDecodeDoesNotReplaceANewerOne() {
        var list = DecodeList()
        list.add(decode("CQ K1ABC FN42", at: ms(18, 52, 15)), status: .unworked)
        list.add(decode("CQ K1ABC EN52", at: ms(18, 52, 0)), status: .worked)
        XCTAssertEqual(list.entries.count, 1)
        XCTAssertEqual(list.entries.first?.grid, "FN42")
        XCTAssertEqual(list.entries.first?.status, .unworked)
        list.add(decode("CQ K1ABC EN52", at: ms(18, 52, 15)), status: .worked)
        XCTAssertEqual(list.entries.first?.grid, "EN52")
    }

    func testReplacingTheSelectedCallKeepsTheSelectionOnThatStation() {
        var list = DecodeList()
        list.add(decode("CQ K1ABC FN42", at: ms(18, 52, 0)), status: .unworked)
        list.add(decode("CQ W9XYZ EN52", at: ms(18, 52, 0)), status: .unworked)
        list.moveSelection(by: 1)
        XCTAssertEqual(list.selected?.call, "K1ABC")
        list.add(decode("CQ K1ABC FN43", at: ms(18, 52, 15)), status: .unworked)
        XCTAssertEqual(list.selected?.call, "K1ABC")
        XCTAssertEqual(list.selected?.grid, "FN43")
        XCTAssertEqual(list.selected?.id, list.entries.first?.id)
    }

    func testReplacingAnotherCallLeavesTheSelectionAlone() {
        var list = DecodeList()
        list.add(decode("CQ K1ABC FN42", at: ms(18, 52, 0)), status: .unworked)
        list.add(decode("CQ W9XYZ EN52", at: ms(18, 52, 0)), status: .unworked)
        list.moveSelection(by: 1)
        let id = list.selectedID
        list.add(decode("CQ W9XYZ EN53", at: ms(18, 52, 15)), status: .unworked)
        XCTAssertEqual(list.selectedID, id)
        XCTAssertEqual(list.selected?.call, "K1ABC")
    }

    func testAlternatePeriodParity() {
        var list = DecodeList()
        list.add(decode("CQ A1AAA", at: ms(18, 52, 0)), status: .unworked)
        list.add(decode("CQ B1BBB", at: ms(18, 52, 15)), status: .unworked)
        let b = list.entries[0], a = list.entries[1]
        XCTAssertNotEqual(list.isAlternatePeriod(a, periodMs: 15_000),
                          list.isAlternatePeriod(b, periodMs: 15_000))
        XCTAssertFalse(list.isAlternatePeriod(a, periodMs: 0))
    }
}
