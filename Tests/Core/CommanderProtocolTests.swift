import XCTest
@testable import QSOPartyLogger

/// The DX Lab Commander protocol as WSJT-X speaks it, against
/// `docs/research/wsjtx/DXLabSuiteCommanderTransceiver.cpp`. Zero-parameter
/// commands are quoted whole from that file; the rest are built by `cmd`, whose
/// lengths are counted, not typed.
final class CommanderProtocolTests: XCTestCase {

    private func cmd(_ name: String, _ params: String) -> Data {
        Data("<command:\(name.count)>\(name)<parameters:\(params.count)>\(params)".utf8)
    }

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
        XCTAssertEqual(parse(cmd("CmdSplit", "<1:3>off")), [.split])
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

    func testGarbageBeforeACommandIsDiscarded() {
        XCTAssertEqual(parse("\r\n<command:10>CmdGetFreq<parameters:0>"), [.getFrequency])
    }

    func testOversizedBufferIsCleared() {
        var parser = CommanderParser()
        // An unterminated header that never completes.
        XCTAssertEqual(parser.feed(Data("<command:10>CmdGetFreq<parameters:9999>".utf8)), [])
        XCTAssertEqual(parser.feed(Data(repeating: 0x41, count: 5000)), [])
        XCTAssertEqual(parser.feed(Data("<command:10>CmdGetFreq<parameters:0>".utf8)), [.getFrequency])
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
