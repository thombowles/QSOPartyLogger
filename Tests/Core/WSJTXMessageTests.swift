import XCTest
@testable import QSOPartyLogger

/// The WSJT-X UDP codec, byte for byte against `docs/research/wsjtx/NetworkMessage.hpp`.
///
/// Every expected datagram is written out as quoted hex with a comment per
/// field. None is produced by the encoder under test (Article 12).
final class WSJTXMessageTests: XCTestCase {

    // MARK: Building blocks, as hex

    /// Whitespace-separated hex pairs to bytes.
    private func hex(_ parts: String...) -> Data {
        var out = Data()
        for part in parts {
            for pair in part.split(whereSeparator: { $0 == " " || $0 == "\n" }) {
                out.append(UInt8(pair, radix: 16)!)
            }
        }
        return out
    }

    private let magic = "ad bc cb da"
    private let schema3 = "00 00 00 03"
    private let id = "00 00 00 06  57 53 4a 54 2d 58"        // "WSJT-X"
    private let nullString = "ff ff ff ff"                    // null QByteArray reads as ""
    private let emptyString = "00 00 00 00"                   // length 0

    /// The decode's fields from `time` through `lowConfidence`.
    private var decodeTail: String {
        """
        04 0c 60 80                      // time: 67_920_000 ms = 18:52:00
        ff ff ff f9                      // snr: -7
        3f d3 33 33 33 33 33 33          // delta time: 0.3 as a double
        00 00 04 e2                      // delta frequency: 1250
        00 00 00 01  7e                  // mode: "~"
        00 00 00 0d  43 51 20 4b 31 41 42 43 20 46 4e 34 32   // message: "CQ K1ABC FN42"
        00                               // low confidence: false
        """
    }

    private func stripComments(_ s: String) -> String {
        s.split(separator: "\n").map { line in
            line.components(separatedBy: "//")[0]
        }.joined(separator: " ")
    }

    private var decodeDatagram: Data {
        hex(magic, schema3,
            "00 00 00 02",                       // type: Decode
            id,
            "01",                                // new: true
            stripComments(decodeTail),
            "00")                                // off air: false
    }

    private var expectedDecode: WSJTXDecode {
        WSJTXDecode(id: "WSJT-X", isNew: true, timeMs: 67_920_000, snr: -7,
                    deltaTime: 0.3, deltaFrequency: 1250, mode: "~",
                    message: "CQ K1ABC FN42", lowConfidence: false, offAir: false)
    }

    /// Status up to and including the `decoding` flag.
    private var statusHead: String {
        """
        00 00 00 01                      // type: Status
        00 00 00 06  57 53 4a 54 2d 58   // id: "WSJT-X"
        00 00 00 00 00 d6 c0 90          // dial frequency: 14074000 Hz
        00 00 00 03  46 54 38            // mode: "FT8"
        00 00 00 05  4b 31 41 42 43      // DX call: "K1ABC"
        00 00 00 03  2d 30 37            // report: "-07"
        00 00 00 03  46 54 38            // tx mode: "FT8"
        00                               // tx enabled: false
        00                               // transmitting: false
        01                               // decoding: true
        """
    }

    private var statusTail: String {
        """
        00 00 05 dc                      // rx DF: 1500
        00 00 04 e2                      // tx DF: 1250
        00 00 00 05  4b 45 35 43 57      // DE call: "KE5CW"
        00 00 00 04  45 4d 31 30         // DE grid: "EM10"
        00 00 00 04  46 4e 34 32         // DX grid: "FN42"
        00                               // tx watchdog: false
        ff ff ff ff                      // sub-mode: null
        00                               // fast mode: false
        00                               // special operation mode: 0 (none)
        00 00 00 32                      // frequency tolerance: 50
        00 00 00 0f                      // T/R period: 15
        00 00 00 07  44 65 66 61 75 6c 74                         // configuration: "Default"
        00 00 00 0d  43 51 20 4b 45 35 43 57 20 45 4d 31 30       // tx message: "CQ KE5CW EM10"
        """
    }

    private var fullStatus: Data {
        hex(magic, schema3, stripComments(statusHead), stripComments(statusTail))
    }

    private var expectedStatus: WSJTXStatus {
        WSJTXStatus(id: "WSJT-X", dialFrequencyHz: 14_074_000, mode: "FT8", dxCall: "K1ABC",
                    report: "-07", txMode: "FT8", txEnabled: false, transmitting: false,
                    decoding: true, rxDF: 1500, txDF: 1250, deCall: "KE5CW", deGrid: "EM10",
                    dxGrid: "FN42", txWatchdog: false, subMode: "", fastMode: false,
                    specialOperationMode: 0, frequencyTolerance: 50, trPeriod: 15,
                    configurationName: "Default", txMessage: "CQ KE5CW EM10")
    }

    // MARK: Parsing

    func testHeartbeat() {
        let d = hex(magic, schema3,
                    "00 00 00 00",                           // type: Heartbeat
                    id,
                    "00 00 00 03",                           // maximum schema: 3
                    "00 00 00 05  33 2e 30 2e 32",           // version: "3.0.2"
                    "00 00 00 04  61 31 62 32")              // revision: "a1b2"
        XCTAssertEqual(WSJTXMessage.parse(d),
                       .heartbeat(id: "WSJT-X", maxSchema: 3, version: "3.0.2", revision: "a1b2"))
    }

    func testStatusAllFields() {
        XCTAssertEqual(WSJTXMessage.parse(fullStatus), .status(expectedStatus))
    }

    /// Review Focus 4: a Status that ends after the decoding flag keeps what it
    /// carried and defaults the rest.
    func testStatusEndingAfterDecodingFlag() {
        let d = hex(magic, schema3, stripComments(statusHead))
        guard case .status(let s)? = WSJTXMessage.parse(d) else { return XCTFail("not a status") }
        XCTAssertEqual(s.dialFrequencyHz, 14_074_000)
        XCTAssertEqual(s.dxCall, "K1ABC")
        XCTAssertTrue(s.decoding)
        XCTAssertEqual(s.rxDF, 0)
        XCTAssertEqual(s.txDF, 0)
        XCTAssertEqual(s.deCall, "")
        XCTAssertEqual(s.deGrid, "")
        XCTAssertEqual(s.dxGrid, "")
        XCTAssertFalse(s.txWatchdog)
        XCTAssertEqual(s.subMode, "")
        XCTAssertFalse(s.fastMode)
        XCTAssertEqual(s.specialOperationMode, 0)
        XCTAssertEqual(s.frequencyTolerance, 0)
        XCTAssertEqual(s.trPeriod, 0)
        XCTAssertEqual(s.configurationName, "")
        XCTAssertEqual(s.txMessage, "")
    }

    func testDecode() {
        XCTAssertEqual(WSJTXMessage.parse(decodeDatagram), .decode(expectedDecode))
    }

    func testClearAndClose() {
        let clear = hex(magic, schema3, "00 00 00 03", id)
        let close = hex(magic, schema3, "00 00 00 06", id)
        XCTAssertEqual(WSJTXMessage.parse(clear), .clear(id: "WSJT-X"))
        XCTAssertEqual(WSJTXMessage.parse(close), .close(id: "WSJT-X"))
    }

    func testQSOLoggedDatesAreUTC() {
        let d = hex(magic, schema3,
                    "00 00 00 05",                           // type: QSO Logged
                    id,
                    "00 00 00 00 00 25 8e c5",               // time off: Julian day 2461381 (2026-12-06)
                    "04 03 73 58",                           //   67_335_000 ms = 18:42:15
                    "01",                                    //   timespec 1 = UTC
                    "00 00 00 05  4b 31 41 42 43",           // DX call: "K1ABC"
                    "00 00 00 04  46 4e 34 32",              // DX grid: "FN42"
                    "00 00 00 00 00 d6 c0 90",               // tx frequency: 14074000
                    "00 00 00 03  46 54 38",                 // mode: "FT8"
                    "00 00 00 03  2d 30 37",                 // report sent: "-07"
                    "00 00 00 03  2d 31 32",                 // report received: "-12"
                    nullString,                              // tx power: null
                    emptyString,                             // comments: empty
                    "00 00 00 03  42 6f 62",                 // name: "Bob"
                    "00 00 00 00 00 25 8e c5",               // time on: same day
                    "04 01 9e 98",                           //   67_215_000 ms = 18:40:15
                    "01",                                    //   UTC
                    "00 00 00 05  4b 45 35 43 57",           // operator call: "KE5CW"
                    "00 00 00 05  4b 45 35 43 57",           // my call: "KE5CW"
                    "00 00 00 04  45 4d 31 30",              // my grid: "EM10"
                    emptyString,                             // exchange sent
                    nullString,                              // exchange received
                    emptyString)                             // propagation mode
        guard case .qsoLogged(let q)? = WSJTXMessage.parse(d) else { return XCTFail("not a QSO") }
        var cal = Calendar(identifier: .gregorian)
        cal.timeZone = TimeZone(identifier: "UTC")!
        let off = cal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 18, minute: 42, second: 15))!
        let on = cal.date(from: DateComponents(year: 2026, month: 12, day: 6, hour: 18, minute: 40, second: 15))!
        XCTAssertEqual(q.timeOff, off)
        XCTAssertEqual(q.timeOn, on)
        XCTAssertEqual(q.dxCall, "K1ABC")
        XCTAssertEqual(q.dxGrid, "FN42")
        XCTAssertEqual(q.txFrequencyHz, 14_074_000)
        XCTAssertEqual(q.mode, "FT8")
        XCTAssertEqual(q.reportSent, "-07")
        XCTAssertEqual(q.reportReceived, "-12")
        XCTAssertEqual(q.txPower, "")
        XCTAssertEqual(q.name, "Bob")
        XCTAssertEqual(q.operatorCall, "KE5CW")
        XCTAssertEqual(q.myCall, "KE5CW")
        XCTAssertEqual(q.myGrid, "EM10")
        XCTAssertEqual(q.exchangeReceived, "")
    }

    /// A QSO Logged datagram whose time-off day is `day` (hex of a qint64), with
    /// the given timespec bytes after the time of day; the rest is valid.
    private func loggedWithDay(_ day: String, spec: String = "01") -> Data {
        hex(magic, schema3,
            "00 00 00 05",                                   // type: QSO Logged
            id,
            day,                                             // time off: Julian day, as given
            "04 03 73 58",                                   //   67_335_000 ms
            spec,                                            //   timespec (and offset if 2)
            "00 00 00 05  4b 31 41 42 43",                   // DX call: "K1ABC"
            "00 00 00 04  46 4e 34 32",                      // DX grid: "FN42"
            "00 00 00 00 00 d6 c0 90",                       // tx frequency
            "00 00 00 03  46 54 38",                         // mode
            nullString, nullString, nullString, nullString, nullString,  // report sent/received, power, comments, name
            "00 00 00 00 00 25 8e c5", "04 03 73 58", "01",  // time on: a valid UTC stamp
            nullString, nullString, nullString, nullString, nullString, nullString) // operator .. propagation mode
    }

    /// Nothing a datagram says may trap the app: an absurd Julian day is a
    /// message that does not parse.
    func testJulianDayAtInt64MinIsNilNotATrap() {
        XCTAssertNil(WSJTXMessage.parse(loggedWithDay("80 00 00 00 00 00 00 00")))
    }

    func testJulianDayAtInt64MaxIsNilNotATrap() {
        XCTAssertNil(WSJTXMessage.parse(loggedWithDay("7f ff ff ff ff ff ff ff")))
    }

    func testOffsetTimespecWithExtremeOffsetDoesNotTrap() {
        // timespec 2 with offset 0x7fffffff, and a valid day: parses, no trap.
        XCTAssertNotNil(WSJTXMessage.parse(loggedWithDay("00 00 00 00 00 25 8e c5", spec: "02 7f ff ff ff")))
        XCTAssertNotNil(WSJTXMessage.parse(loggedWithDay("00 00 00 00 00 25 8e c5", spec: "02 80 00 00 00")))
    }

    func testWrongMagicIsNil() {
        let d = hex("ad bc cb db", schema3, "00 00 00 03", id)
        XCTAssertNil(WSJTXMessage.parse(d))
    }

    func testSchemaFourIsNil() {
        let d = hex(magic, "00 00 00 04", "00 00 00 03", id)
        XCTAssertNil(WSJTXMessage.parse(d))
    }

    /// WSJT-X 2.x sends schema 2; the fields read here are the same.
    func testSchemaTwoIsAccepted() {
        let d = hex(magic, "00 00 00 02",
                    "00 00 00 00",                           // type: Heartbeat
                    id,
                    "00 00 00 02",                           // maximum schema: 2
                    "00 00 00 05  32 2e 37 2e 30",           // version: "2.7.0"
                    "00 00 00 04  61 31 62 32")              // revision: "a1b2"
        XCTAssertEqual(WSJTXMessage.parse(d),
                       .heartbeat(id: "WSJT-X", maxSchema: 2, version: "2.7.0", revision: "a1b2"))
    }

    /// A string declaring nearly 4 GiB in a short datagram is refused, not
    /// allocated or read past the end.
    func testAnOversizedDeclaredStringLengthIsNil() {
        let d = hex(magic, schema3, "00 00 00 00",
                    "ff ff ff fe  57 53 4a 54 2d 58")        // id length 4294967294
        XCTAssertNil(WSJTXMessage.parse(d))
        let big = hex(magic, schema3, "00 00 00 00",
                      "7f ff ff ff  57 53")                  // id length Int32.max
        XCTAssertNil(WSJTXMessage.parse(big))
    }

    func testTruncatedMidStringIsNil() {
        // A Decode cut inside its message string.
        let full = decodeDatagram
        XCTAssertNil(WSJTXMessage.parse(full.prefix(full.count - 6)))
    }

    func testEmptyDatagramIsNil() {
        XCTAssertNil(WSJTXMessage.parse(Data()))
    }

    func testBodyTooShortForAnIdIsNil() {
        XCTAssertNil(WSJTXMessage.parse(hex(magic, schema3, "00 00 00 03")))
    }

    func testUnknownTypeIsOther() {
        let d = hex(magic, schema3,
                    "00 00 00 0c",                           // type 12: Logged ADIF
                    id,
                    "00 00 00 03  3c 45 4f")                 // ADIF text, ignored
        XCTAssertEqual(WSJTXMessage.parse(d), .other(type: 12, id: "WSJT-X"))
    }

    // MARK: Encoding

    func testReplyEchoesTheDecodeByteForByte() {
        let expected = hex(magic, schema3,
                           "00 00 00 04",                    // type: Reply
                           id,                               // id of the target
                           stripComments(decodeTail),        // time ... low confidence, as received
                           "00")                             // modifiers: none
        let sent = WSJTXCommand.reply(to: expectedDecode, modifiers: 0).encoded(schema: 3)
        XCTAssertEqual(sent, expected)
    }

    func testHaltTx() {
        let expected = hex(magic, schema3,
                           "00 00 00 08",                    // type: Halt Tx
                           id,
                           "00")                             // auto Tx only: false
        XCTAssertEqual(WSJTXCommand.haltTx(id: "WSJT-X", autoTxOnly: false).encoded(schema: 3), expected)
    }

    func testSwitchConfiguration() {
        let expected = hex(magic, schema3,
                           "00 00 00 0e",                    // type 14: Switch Configuration
                           id,
                           "00 00 00 0e  51 53 4f 50 61 72 74 79 4c 6f 67 67 65 72")  // "QSOPartyLogger"
        XCTAssertEqual(WSJTXCommand.switchConfiguration(id: "WSJT-X", name: "QSOPartyLogger").encoded(schema: 3), expected)
    }

    func testCloseCommand() {
        let expected = hex(magic, schema3, "00 00 00 06", id)
        XCTAssertEqual(WSJTXCommand.close(id: "WSJT-X").encoded(schema: 3), expected)
    }

    /// The header's Configure paragraph: an empty utf8 string, or the maximum
    /// quint32 in Rx DF and Frequency Tolerance, means "no change". Fast Mode,
    /// T/R Period and Generate Messages have no such value, so Fast Mode and
    /// T/R Period carry the current Status's values and Generate Messages is
    /// false (the app never asks WSJT-X to write its Tx messages).
    func testConfigureModeChangesOnlyTheMode() {
        let expected = hex(magic, schema3,
                           "00 00 00 0f",                    // type 15: Configure
                           id,
                           "00 00 00 03  46 54 34",          // mode: "FT4" (the change)
                           "ff ff ff ff",                    // frequency tolerance: max = no change
                           emptyString,                      // sub-mode: empty = no change
                           "00",                             // fast mode: kept from Status (false)
                           "00 00 00 0f",                    // T/R period: kept from Status (15)
                           "ff ff ff ff",                    // Rx DF: max = no change
                           emptyString,                      // DX call: empty = no change
                           emptyString,                      // DX grid: empty = no change
                           "00")                             // generate messages: false
        let sent = WSJTXCommand.configureMode(id: "WSJT-X", mode: "FT4", keeping: expectedStatus).encoded(schema: 3)
        XCTAssertEqual(sent, expected)
    }

    func testConfigureModeKeepsFastModeAndPeriodFromStatus() {
        var s = expectedStatus
        s.fastMode = true
        s.trPeriod = 30
        let sent = WSJTXCommand.configureMode(id: "WSJT-X", mode: "FT8", keeping: s).encoded(schema: 3)
        let expected = hex(magic, schema3, "00 00 00 0f", id,
                           "00 00 00 03  46 54 38",
                           "ff ff ff ff", emptyString,
                           "01",                             // fast mode: true
                           "00 00 00 1e",                    // T/R period: 30
                           "ff ff ff ff", emptyString, emptyString, "00")
        XCTAssertEqual(sent, expected)
    }

    /// Highlight Callsign (13): id, callsign, background QColor, foreground
    /// QColor, highlight last. A QColor is qtbase's `operator<<` for stream
    /// versions 7 and later (`qt-datastream-format.md`): qint8 spec, then
    /// quint16 alpha, red, green, blue, pad. nil is an invalid QColor: spec 0
    /// and the fields `QColor::invalidate()` leaves.
    func testHighlightBytes() {
        let coloured = hex(magic, schema3,
                           "00 00 00 0d",                    // type 13: Highlight Callsign
                           id,
                           "00 00 00 05  4b 31 41 42 43",    // callsign: "K1ABC"
                           "01",                             // background spec: 1 = Rgb
                           "ff ff",                          //   alpha: opaque
                           "ff ff  38 38  3c 3c",            //   red, green, blue
                           "00 00",                          //   pad
                           "01  ff ff  00 00  00 00  00 00  00 00",  // foreground: Rgb, opaque black
                           "00")                             // highlight last: false
        let sent = WSJTXCommand.highlight(id: "WSJT-X", call: "K1ABC",
                                          background: WSJTXColor(red: 0xFFFF, green: 0x3838, blue: 0x3C3C),
                                          foreground: WSJTXColor(red: 0, green: 0, blue: 0),
                                          lastOnly: false).encoded(schema: 3)
        XCTAssertEqual(sent, coloured)

        let cleared = hex(magic, schema3,
                          "00 00 00 0d", id,
                          "00 00 00 09  43 4c 45 41 52 41 4c 4c 21",   // callsign: "CLEARALL!"
                          "00  ff ff  00 00  00 00  00 00  00 00",     // background: spec 0 = Invalid
                          "00  ff ff  00 00  00 00  00 00  00 00",     // foreground: Invalid
                          "01")                                        // highlight last: true
        XCTAssertEqual(WSJTXCommand.highlight(id: "WSJT-X", call: "CLEARALL!", background: nil, foreground: nil,
                                              lastOnly: true).encoded(schema: 3), cleared)
    }

    /// Qt's own `setRgb` stores an 8-bit component as `c * 0x101`.
    func testColourFromEightBitComponents() {
        XCTAssertEqual(WSJTXColor(red8: 0xFF, green8: 0x38, blue8: 0x00),
                       WSJTXColor(red: 0xFFFF, green: 0x3838, blue: 0x0000))
    }

    func testEncodedSchemaIsTheOneAsked() {
        let sent = WSJTXCommand.close(id: "WSJT-X").encoded(schema: 2)
        XCTAssertEqual(sent.prefix(8), hex(magic, "00 00 00 02"))
    }
}
