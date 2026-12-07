import XCTest
@testable import QSOPartyLogger

/// The DX Lab Commander protocol as WSJT-X speaks it, against
/// `docs/research/wsjtx/DXLabSuiteCommanderTransceiver.cpp`. Zero-parameter
/// commands are quoted whole from that file; the rest are built by `cmd`, whose
/// lengths are counted, not typed.
final class CommanderProtocolTests: XCTestCase {

    private func cmd(_ name: String, _ params: String) -> Data {
        // Lengths are UTF-16 units, as QString::size() writes them.
        Data("<command:\(name.utf16.count)>\(name)<parameters:\(params.utf16.count)>\(params)".utf8)
    }

    private let narrowNBSP = "\u{202F}"   // fr group separator: 3 bytes, 1 unit
    private let nbsp = "\u{00A0}"         // ru and others: 2 bytes, 1 unit

    private func parse(_ data: Data) -> [CommanderRequest] {
        var parser = CommanderParser()
        return parser.feed(data)
    }

    private func parse(_ text: String) -> [CommanderRequest] { parse(Data(text.utf8)) }

    func testQueriesQuotedWhole() {
        XCTAssertEqual(parse("<command:10>CmdGetFreq<parameters:0>"), [.getFrequency])
        XCTAssertEqual(parse("<command:12>CmdGetTXFreq<parameters:0>"), [.getTXFrequency])
        XCTAssertEqual(parse("<command:12>CmdSendSplit<parameters:0>"), [.getSplit])
        XCTAssertEqual(parse("<command:11>CmdSendMode<parameters:0>"), [.getMode])
        XCTAssertEqual(parse("<command:9>CmdSendTx<parameters:0>"), [.getTX])
        XCTAssertEqual(parse("<command:5>CmdTX<parameters:0>"), [.transmit(true)])
        XCTAssertEqual(parse("<command:5>CmdRX<parameters:0>"), [.transmit(false)])
    }

    func testSetFrequencyEnglishLocale() {
        XCTAssertEqual(parse(cmd("CmdSetFreq", "<xcvrfreq:10>14,074.000")),
                       [.setFrequency(hz: 14_074_000)])
    }

    func testSetFrequencyCommaDecimalLocale() {
        XCTAssertEqual(parse(cmd("CmdSetFreq", "<xcvrfreq:10>14.074,000")),
                       [.setFrequency(hz: 14_074_000)])
    }

    func testSetFrequencySpacePadded() {
        XCTAssertEqual(parse(cmd("CmdSetFreq", "<xcvrfreq:10> 7,074.000")),
                       [.setFrequency(hz: 7_074_000)])
    }

    func testSetFrequencyAndMode() {
        XCTAssertEqual(
            parse(cmd("CmdSetFreqMode", "<xcvrfreq:10>14,074.000<xcvrmode:6>DATA-U<preservesplitanddual:1>Y")),
            [.setFrequencyAndMode(hz: 14_074_000, mode: "DATA-U")])
    }

    func testSetMode() {
        XCTAssertEqual(parse(cmd("CmdSetMode", "<1:3>USB")), [.setMode("USB")])
    }

    func testSplitCommandsAreSplit() {
        XCTAssertEqual(parse(cmd("CmdQSXSplit", "<xcvrfreq:10>14,075.000<SuppressDual:1>Y")), [.split])
        XCTAssertEqual(parse(cmd("CmdSplit", "<1:2>on")), [.split])
    }

    /// `<command:8>CmdSplit<parameters:8><1:3>off` is what WSJT-X writes with
    /// every mode change when its Split is None or Fake It
    /// (`do_tx_frequency (0, …)`, DXLabSuiteCommanderTransceiver.cpp 239–242):
    /// a request for no split, not for split (bench, 2026-12-07).
    func testSplitOffIsNotARequestForSplit() {
        XCTAssertEqual(parse(Data("<command:8>CmdSplit<parameters:8><1:3>off".utf8)), [.splitOff])
        XCTAssertEqual(parse(cmd("CmdSplit", "<1:3>OFF")), [.splitOff])
    }

    func testCommandSplitAcrossTwoReads() {
        let whole = cmd("CmdSetFreq", "<xcvrfreq:10>14,074.000")
        var parser = CommanderParser()
        XCTAssertEqual(parser.feed(whole.prefix(20)), [])
        XCTAssertEqual(parser.feed(whole.dropFirst(20)), [.setFrequency(hz: 14_074_000)])
    }

    func testTwoCommandsInOneRead() {
        let both = Data("<command:10>CmdGetFreq<parameters:0>".utf8)
            + Data("<command:11>CmdSendMode<parameters:0>".utf8)
        XCTAssertEqual(parse(both), [.getFrequency, .getMode])
    }

    func testUnknownCommandIsReportedAndSkipped() {
        let data = cmd("CmdFoo", "<1:1>x") + Data("<command:10>CmdGetFreq<parameters:0>".utf8)
        XCTAssertEqual(parse(data), [.unknown("CmdFoo"), .getFrequency])
    }

    // MARK: Strict framing (ruling R13)

    /// WSJT-X writes nothing between commands, so anything at a command
    /// boundary that is not `<command:` breaks the stream for good.
    func testGarbageBeforeACommandIsAViolation() {
        var parser = CommanderParser()
        XCTAssertEqual(parser.feed(Data("\r\n<command:10>CmdGetFreq<parameters:0>".utf8)), [])
        XCTAssertTrue(parser.violated)
        XCTAssertEqual(parser.feed(Data("<command:10>CmdGetFreq<parameters:0>".utf8)), [],
                       "nothing more is parsed from a broken stream")
    }

    /// The browser route: an HTTP request a web page aims at the port, with a
    /// Commander command as its body. The request line is at the boundary.
    func testAnHTTPRequestIsAViolationAndItsBodyIsNeverParsed() {
        var parser = CommanderParser()
        let request = "POST / HTTP/1.1\r\nHost: 127.0.0.1:52002\r\nContent-Length: 31\r\n\r\n"
            + "<command:5>CmdTX<parameters:0>"
        XCTAssertEqual(parser.feed(Data(request.utf8)), [])
        XCTAssertTrue(parser.violated)
    }

    /// Seen as early as the first byte that cannot begin `<command:`.
    func testAViolationIsSeenAtTheFirstWrongByte() {
        var parser = CommanderParser()
        XCTAssertEqual(parser.feed(Data("<comm".utf8)), [])
        XCTAssertFalse(parser.violated, "a true prefix waits for more")
        XCTAssertEqual(parser.feed(Data("x".utf8)), [])
        XCTAssertTrue(parser.violated)
        var other = CommanderParser()
        XCTAssertEqual(other.feed(Data("G".utf8)), [])
        XCTAssertTrue(other.violated)
    }

    func testMisframedCommandsAreViolations() {
        for text in ["<parameters:0><command:5>CmdTX",          // tokens out of order
                     "<command:5>CmdTX<params:0>",              // the wrong second token
                     "<command:99999>CmdTX<parameters:0>",      // a length past the limit
                     "<command:x>CmdTX<parameters:0>",          // a length that is no number
                     "<command:5>CmdTX<parameters:0>\r\n",      // bytes after a whole command
                     "<command:5>CmdTX<parameters:0><x"] {      // a tail that cannot be a command
            var parser = CommanderParser()
            XCTAssertEqual(parser.feed(Data(text.utf8)), [], text)
            XCTAssertTrue(parser.violated, text)
        }
    }

    /// A read that ends a command and breaks the framing yields nothing at
    /// all: none of a broken read is acted on.
    func testAReadThatBreaksTheFramingYieldsNothing() {
        var parser = CommanderParser()
        XCTAssertEqual(parser.feed(Data("<command:5>CmdTX<parameters:0>GET".utf8)), [])
        XCTAssertTrue(parser.violated)
    }

    func testACleanStreamIsNeverAViolation() {
        var parser = CommanderParser()
        XCTAssertEqual(parser.feed(Data("<command:10>CmdGetFreq<parameters:0><command:5>Cm".utf8)),
                       [.getFrequency])
        XCTAssertEqual(parser.feed(Data("dTX<parameters:0>".utf8)), [.transmit(true)])
        XCTAssertFalse(parser.violated)
    }

    /// A command still incomplete past `bufferLimit` is nothing WSJT-X sends.
    func testAnOversizedTailIsAViolation() {
        var parser = CommanderParser()
        // A 39-byte header declaring 4096 units of parameters: incomplete, kept.
        XCTAssertEqual(parser.feed(Data("<command:10>CmdGetFreq<parameters:4096>".utf8)), [])
        XCTAssertEqual(parser.feed(Data(repeating: 0x20, count: 4000)), [])   // 4039 bytes held
        XCTAssertFalse(parser.violated)
        // 4100 bytes held, still short of the 4135 the command needs: past the cap.
        XCTAssertEqual(parser.feed(Data(repeating: 0x20, count: 61)), [])
        XCTAssertTrue(parser.violated)
        // Without the cap this would complete the old command (4200 >= 4135).
        XCTAssertEqual(parser.feed(Data(repeating: 0x20, count: 100)), [])
    }

    // MARK: Lengths count UTF-16 units, not bytes

    func testMultibyteGroupSeparators() {
        XCTAssertEqual(parse(cmd("CmdSetFreq", "<xcvrfreq:10>14\(narrowNBSP)074,000")),
                       [.setFrequency(hz: 14_074_000)])
        XCTAssertEqual(parse(cmd("CmdSetFreq", "<xcvrfreq:10>14\(nbsp)074,000")),
                       [.setFrequency(hz: 14_074_000)])
    }

    func testMultibyteSeparatorInSetFreqModeKeepsTheModeAndFlag() {
        let data = cmd("CmdSetFreqMode",
                       "<xcvrfreq:10>14\(narrowNBSP)074,000<xcvrmode:6>DATA-U<preservesplitanddual:1>Y")
        XCTAssertEqual(parse(data), [.setFrequencyAndMode(hz: 14_074_000, mode: "DATA-U")])
    }

    func testMultibyteRequestSplitInsideTheSeparator() {
        let whole = cmd("CmdSetFreq", "<xcvrfreq:10>14\(narrowNBSP)074,000")
        let cut = whole.firstRange(of: Data(narrowNBSP.utf8))!.lowerBound + 1   // between its bytes
        var parser = CommanderParser()
        XCTAssertEqual(parser.feed(whole.prefix(cut)), [])
        XCTAssertEqual(parser.feed(whole.dropFirst(cut)), [.setFrequency(hz: 14_074_000)])
    }

    func testMultibyteRequestThenAnotherCommandInOneFeed() {
        let data = cmd("CmdSetFreq", "<xcvrfreq:10>14\(narrowNBSP)074,000")
            + Data("<command:11>CmdSendMode<parameters:0>".utf8)
        XCTAssertEqual(parse(data), [.setFrequency(hz: 14_074_000), .getMode])
    }

    func testInvalidUTF8InAValueCannotTrapOrStall() {
        // 0xFF is not UTF-8; it counts as one unit, so "x\u{FF}yz" is 4 units.
        var bad = Data("<command:10>CmdSetMode<parameters:9><1:4>x".utf8)
        bad.append(0xFF)
        bad.append(Data("yz".utf8))
        bad.append(Data("<command:10>CmdGetFreq<parameters:0>".utf8))
        let out = parse(bad)
        XCTAssertEqual(out.count, 2)
        XCTAssertEqual(out.last, .getFrequency)
    }

    func testSplitInsideTheParametersBlock() {
        let whole = cmd("CmdSetFreqMode", "<xcvrfreq:10>14,074.000<xcvrmode:6>DATA-U<preservesplitanddual:1>Y")
        let cut = whole.count - 12   // inside the preservesplitanddual token
        var parser = CommanderParser()
        XCTAssertEqual(parser.feed(whole.prefix(cut)), [])
        XCTAssertEqual(parser.feed(whole.dropFirst(cut)), [.setFrequencyAndMode(hz: 14_074_000, mode: "DATA-U")])
    }

    func testOneByteAtATime() {
        let whole = cmd("CmdSetFreqMode",
                        "<xcvrfreq:10>14\(narrowNBSP)074,000<xcvrmode:6>DATA-U<preservesplitanddual:1>Y")
        var parser = CommanderParser()
        var out: [CommanderRequest] = []
        for byte in whole { out += parser.feed(Data([byte])) }
        XCTAssertEqual(out, [.setFrequencyAndMode(hz: 14_074_000, mode: "DATA-U")])
    }

    func testReplies() {
        XCTAssertEqual(CommanderReply.frequency(hz: 14_074_000), Data("<CmdFreq:9>14074.000".utf8))
        XCTAssertEqual(CommanderReply.frequency(hz: 7_074_055), Data("<CmdFreq:8>7074.055".utf8))
        XCTAssertEqual(CommanderReply.txFrequency(hz: 14_074_000), Data("<CmdTXFreq:9>14074.000".utf8))
        XCTAssertEqual(CommanderReply.split(false), Data("<CmdSplit:3>OFF".utf8))
        XCTAssertEqual(CommanderReply.split(true), Data("<CmdSplit:2>ON".utf8))
        XCTAssertEqual(CommanderReply.tx(true), Data("<CmdTX:2>ON".utf8))
        XCTAssertEqual(CommanderReply.tx(false), Data("<CmdTX:3>OFF".utf8))
        XCTAssertEqual(CommanderReply.mode("DATA-U"), Data("<CmdMode:6>DATA-U".utf8))
    }

    /// No real frequency is negative; a bad one is answered as 0, never as
    /// a malformed number.
    func testANegativeFrequencyIsAnsweredAsZero() {
        XCTAssertEqual(CommanderReply.frequency(hz: -5), Data("<CmdFreq:5>0.000".utf8))
        XCTAssertEqual(CommanderReply.txFrequency(hz: -42), Data("<CmdTXFreq:5>0.000".utf8))
    }

    /// Before the clamp, a negative frequency whose last three digits were
    /// 100 or more asked `String(repeating:count:)` for a negative count: a trap.
    func testAFarNegativeFrequencyDoesNotTrap() {
        XCTAssertEqual(CommanderReply.frequency(hz: -14_074_500), Data("<CmdFreq:5>0.000".utf8))
        XCTAssertEqual(CommanderReply.frequency(hz: Int.min), Data("<CmdFreq:5>0.000".utf8))
    }

    func testModeTable() {
        for m in ["DATA-U", "DATA-L"] {
            XCTAssertEqual(CommanderMode.radioMode(for: m), ModeCatalog.dataModeToken, m)
        }
        for m in ["USB", "LSB", "CW", "AM", "FM", "RTTY"] {
            XCTAssertEqual(CommanderMode.radioMode(for: m), m)
        }
        XCTAssertEqual(CommanderMode.radioMode(for: "CW-R"), "CW")
        XCTAssertEqual(CommanderMode.radioMode(for: "RTTY-R"), "RTTY")

        XCTAssertEqual(CommanderMode.commanderMode(forRadio: "RTTY"), "DATA-U")
        for m in ["USB", "LSB", "CW", "AM", "FM"] {
            XCTAssertEqual(CommanderMode.commanderMode(forRadio: m), m)
        }
        XCTAssertEqual(CommanderMode.commanderMode(forRadio: nil), "USB")
        XCTAssertEqual(CommanderMode.commanderMode(forRadio: "WXYZ"), "USB")
    }
}
