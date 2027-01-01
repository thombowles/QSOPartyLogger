import XCTest
@testable import QSOPartyLogger

/// N1MM Logger+'s messages between stations, as text. The samples are the
/// notes' (`docs/research/n1mm-station-network.md`).
final class N1MMProtocolTests: XCTestCase {

    func testAFrameRoundTrips() throws {
        let frame = N1MMFrame(station: "RUN-1", command: "qsodelete", fields: ["K1AA", "2026-12-31 04:06:25"])
        XCTAssertEqual(String(decoding: frame.data, as: UTF8.self),
                       "DATA__00%RUN-1%QSODELETE%K1AA%2026-12-31 04:06:25%~__DATA")
        var framer = N1MMFramer()
        XCTAssertEqual(framer.receive(frame.data), [frame])
    }

    /// Whatever the operator typed, it cannot end the message or shift a field.
    func testMarksInsideAFieldAreReplaced() {
        XCTAssertEqual(N1MMFrame.clean("50% ~ off\nnow"), "50! ! off now")
    }

    func testFramesSurviveAnyCutAndWhateverLiesBetween() {
        let frames = (1...3).map { N1MMFrame(station: "A", command: "QSO", fields: ["\($0)", "", "é"]) }
        let stream = Data([0, 0, 0, 0, 0, 0]) + frames[0].data + Data([0, 0]) + frames[1].data + frames[2].data
        for size in [1, 2, 7, 64, stream.count] {
            var framer = N1MMFramer(), out: [N1MMFrame] = []
            for start in stride(from: 0, to: stream.count, by: size) {
                out += framer.receive(Data(stream[start..<min(start + size, stream.count)]))
            }
            XCTAssertEqual(out, frames, "in pieces of \(size)")
        }
    }

    func testAMessageThatIsNotOneIsSkipped() {
        var framer = N1MMFramer()
        let good = N1MMFrame(station: "A", command: "IAM")
        XCTAssertEqual(framer.receive(Data("DATA__junk%~__DATA".utf8) + good.data), [good])
    }

    func testTheBeaconReadsAndWrites() throws {
        let text = "N1MM-A%192.0.2.10%12070%1.0.11469.0%N0CALL%%"
        let beacon = try XCTUnwrap(N1MMBeacon(Data(text.utf8)))
        XCTAssertEqual(beacon.station, "N1MM-A")
        XCTAssertEqual(beacon.version, "1.0.11469.0")
        XCTAssertEqual(String(decoding: beacon.data, as: UTF8.self), text)
        XCTAssertNil(N1MMBeacon(Data("hello".utf8)))
    }

    func testAStationNameIsOneN1MMCanUse() {
        XCTAssertEqual(N1MMStationName.make("Tom’s MacBook Air"), "TOM-S-MACBOOK-A")
        XCTAssertEqual(N1MMStationName.make("Émile"), "EMILE")
        XCTAssertEqual(N1MMStationName.make("fourteen chars x"), "FOURTEEN-CHARS")
        XCTAssertEqual(N1MMStationName.make("% ~"), "MAC")
        XCTAssertLessThanOrEqual(N1MMStationName.make(String(repeating: "a", count: 40)).count, 15)
    }

    func testTimesAreWholeSecondsUTC() throws {
        let date = try XCTUnwrap(N1MMTime.date("2026-12-31 04:06:25"))
        XCTAssertEqual(date.timeIntervalSince1970, 1_798_689_985)
        XCTAssertEqual(N1MMTime.text(date), "2026-12-31 04:06:25")
        XCTAssertNil(N1MMTime.date("31/12/2026 04:06"))
    }

    /// The published check value of this CRC, signed as N1MM writes it.
    func testTheChecksumIsCRC32() {
        XCTAssertEqual(N1MMChecksum.text(of: "123456789".utf8), String(Int32(bitPattern: 0xCBF4_3926)))
    }

    /// The sums two real stations worked out for each other's contacts while
    /// catching up: what each sent, and what it said that came to.
    func testTheChecksumIsN1MMs() throws {
        for name in ["wfd", "ksqp", "arrlrtty"] { try checkChecksums(in: name) }
    }

    private func checkChecksums(in name: String) throws {
        let file = URL(filePath: #filePath).deletingLastPathComponent()
            .appending(path: "../Fixtures/N1MM/\(name).txt").standardizedFileURL
        var sent: [String: [N1MMContact]] = [:], checked = 0
        for line in try String(contentsOf: file, encoding: .utf8).split(separator: "\n") {
            var framer = N1MMFramer()
            guard let frame = framer.receive(Data(line.utf8)).first else { continue }
            if frame.command == "RESYNCQSO" {
                sent[frame.station, default: []].append(try XCTUnwrap(N1MMContact(fields: Array(frame.fields.dropFirst()))))
            } else if frame.command == "CONFIRMED" {
                XCTAssertEqual(N1MMChecksum.text(of: (sent.removeValue(forKey: frame.station) ?? []).shuffled()), frame[2])
                checked += 1
            }
        }
        XCTAssertEqual(checked, 4)
    }

    func testAContactNeedsAllItsFieldsAndKeepsItsID() throws {
        XCTAssertNil(N1MMContact(fields: Array(repeating: "", count: 42)))
        var contact = N1MMContact()
        let id = UUID()
        contact.id = id
        XCTAssertEqual(contact[.id].count, 32)
        XCTAssertEqual(N1MMContact(fields: contact.values)?.id, id)
        XCTAssertEqual(contact.values.count, 43)
    }
}
