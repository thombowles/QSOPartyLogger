import XCTest
@testable import QSOPartyLogger

/// Copies of one log, changed apart and brought together in any order, end
/// up the same log.
final class TeamLedgerTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_790_000_000)

    private func row(_ call: String, at offset: TimeInterval = 0) -> QSO {
        QSO(timestampUTC: start.addingTimeInterval(offset), call: call, band: .m20, modeClass: .cw,
            rawMode: "CW", freqKHz: 14_035, rstSent: "599", rstRcvd: "599", myLoc: "TX", theirLoc: "KS")
    }

    /// One copy: its contacts and its stamps, changed together.
    private struct Copy {
        let station: String
        var rows: [QSO] = []
        var ledger = TeamLedger(isShared: true)

        mutating func add(_ row: QSO, now: Date) -> [TeamOperation] {
            rows.append(row)
            return ledger.record(.added([row]), now: now, station: station)
        }
        mutating func edit(_ id: UUID, call: String, now: Date) -> [TeamOperation] {
            let i = rows.firstIndex { $0.id == id }!, old = rows[i]
            rows[i].call = call
            return ledger.record(.replaced([.init(old: old, new: rows[i])]), now: now, station: station)
        }
        mutating func delete(_ id: UUID, now: Date) -> [TeamOperation] {
            let gone = rows.filter { $0.id == id }
            rows.removeAll { $0.id == id }
            return ledger.record(.removed(gone), now: now, station: station)
        }
        mutating func take(_ operations: [TeamOperation]) {
            let merge = ledger.merge(operations)
            rows.removeAll { merge.removed.contains($0.id) }
            for new in merge.updated { rows[rows.firstIndex { $0.id == new.id }!] = new }
            rows += merge.added
        }
        mutating func catchUp(from other: Copy) {
            take(other.ledger.operations(missingFrom: ledger.digest, rows: other.rows))
        }
        var contents: [UUID: String] { Dictionary(uniqueKeysWithValues: rows.map { ($0.id, $0.call) }) }
    }

    func testAContactEditAndDeletionReachTheOtherCopy() {
        var a = Copy(station: "A"), b = Copy(station: "B")
        let first = row("K1AA"), second = row("K2BB", at: 60)
        b.take(a.add(first, now: start))
        b.take(a.add(second, now: start.addingTimeInterval(60)))
        XCTAssertEqual(b.contents, a.contents)
        a.take(b.edit(first.id, call: "K1AB", now: start.addingTimeInterval(70)))
        a.take(b.delete(second.id, now: start.addingTimeInterval(80)))
        XCTAssertEqual(a.contents, [first.id: "K1AB"])
        XCTAssertEqual(a.ledger.fingerprint, b.ledger.fingerprint)
    }

    func testTheLaterChangeWinsWhicheverArrivesFirst() {
        var a = Copy(station: "A"), b = Copy(station: "B")
        let contact = row("K1AA")
        b.take(a.add(contact, now: start))
        let early = a.edit(contact.id, call: "EARLY1", now: start.addingTimeInterval(10))
        let late = b.edit(contact.id, call: "LATE1", now: start.addingTimeInterval(20))
        a.take(late)
        b.take(early)
        XCTAssertEqual(a.contents, [contact.id: "LATE1"])
        XCTAssertEqual(b.contents, a.contents)
    }

    /// An old edit of a contact deleted since must not bring it back.
    func testADeletionIsNotUndoneByAnOlderEditStillOnItsWay() {
        var a = Copy(station: "A"), b = Copy(station: "B")
        let contact = row("K1AA")
        b.take(a.add(contact, now: start))
        let edit = a.edit(contact.id, call: "K1AB", now: start.addingTimeInterval(10))
        let deletion = b.delete(contact.id, now: start.addingTimeInterval(20))
        b.take(edit)
        a.take(deletion)
        XCTAssertTrue(a.rows.isEmpty)
        XCTAssertTrue(b.rows.isEmpty)
        XCTAssertEqual(a.ledger.fingerprint, b.ledger.fingerprint)
    }

    /// A clock ten minutes slow still makes the last word the last word, once
    /// it has seen what it is answering.
    func testAChangeMadeAfterSeeingAnotherWinsOnASlowClock() {
        var fast = Copy(station: "A"), slow = Copy(station: "B")
        let contact = row("K1AA")
        slow.take(fast.add(contact, now: start))
        fast.take(slow.edit(contact.id, call: "K1AB", now: start.addingTimeInterval(-600)))
        XCTAssertEqual(fast.contents, [contact.id: "K1AB"])
    }

    func testTheSameChangeTwiceChangesNothing() {
        var a = Copy(station: "A"), b = Copy(station: "B")
        let operations = a.add(row("K1AA"), now: start)
        b.take(operations)
        XCTAssertTrue(b.ledger.merge(operations).isEmpty)
        XCTAssertEqual(b.rows.count, 1)
    }

    func testManyCopiesChangedApartAgreeWhateverTheOrder() {
        for seed in UInt64(1)...40 {
            var random = Seeded(state: seed)
            var copies = ["A", "B", "C", "D"].map { Copy(station: $0) }
            for step in 0..<120 {
                let i = Int.random(in: 0..<4, using: &random)
                // Each Mac's clock is wrong by its own amount.
                let now = start.addingTimeInterval(Double(step) + Double(i) * 3)
                var said: [TeamOperation] = []
                let target = copies[i].rows.randomElement(using: &random)?.id
                switch (Int.random(in: 0..<10, using: &random), target) {
                case (0, let id?): said = copies[i].delete(id, now: now)
                case (1...3, let id?): said = copies[i].edit(id, call: "E\(step)X", now: now)
                default: said = copies[i].add(row("K\(step)A", at: Double(step)), now: now)
                }
                // Most messages arrive, some are lost.
                for j in 0..<4 where j != i && Int.random(in: 0..<3, using: &random) > 0 { copies[j].take(said) }
            }
            for _ in 0..<2 {
                for i in 0..<4 { for j in 0..<4 where i != j { copies[i].catchUp(from: copies[j]) } }
            }
            for other in copies.dropFirst() {
                XCTAssertEqual(other.contents, copies[0].contents, "seed \(seed)")
                XCTAssertEqual(other.ledger.fingerprint, copies[0].ledger.fingerprint, "seed \(seed)")
            }
            XCTAssertEqual(copies[0].rows.count, copies[0].ledger.live.count, "seed \(seed)")
        }
    }

    func testDifferentLogsHaveDifferentFingerprints() {
        var a = Copy(station: "A"), b = Copy(station: "B")
        b.take(a.add(row("K1AA"), now: start))
        _ = a.add(row("K2BB"), now: start.addingTimeInterval(1))
        XCTAssertNotEqual(a.ledger.fingerprint, b.ledger.fingerprint)
    }

    func testALogChangedWhileItsStampsWereNotKeptIsBroughtIntoLine() {
        var a = Copy(station: "A")
        let kept = row("K1AA"), gone = row("K2BB", at: 1)
        _ = a.add(kept, now: start)
        _ = a.add(gone, now: start)
        let new = row("K3CC", at: 2)
        a.rows = [kept, new]
        a.ledger.reconcile(rows: a.rows, now: start.addingTimeInterval(9), station: "A")
        XCTAssertEqual(Set(a.ledger.live.keys), [kept.id, new.id])
        XCTAssertEqual(Set(a.ledger.deleted.keys), [gone.id])
    }

    func testTheStampsSurviveTheFile() throws {
        var a = Copy(station: "A")
        let first = row("K1AA"), second = row("K2BB", at: 1)
        _ = a.add(first, now: start)
        _ = a.add(second, now: start)
        _ = a.delete(second.id, now: start.addingTimeInterval(2))
        let read = try JSONDecoder().decode(TeamLedger.self, from: JSONEncoder().encode(a.ledger))
        XCTAssertEqual(read, a.ledger)
        XCTAssertEqual(read.fingerprint, a.ledger.fingerprint)
    }

    private struct Seeded: RandomNumberGenerator {
        var state: UInt64
        mutating func next() -> UInt64 {
            state &+= 0x9E37_79B9_7F4A_7C15
            var z = state
            z = (z ^ (z >> 30)) &* 0xBF58_476D_1CE4_E5B9
            z = (z ^ (z >> 27)) &* 0x94D0_49BB_1331_11EB
            return z ^ (z >> 31)
        }
    }
}
