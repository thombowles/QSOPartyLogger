import XCTest
@testable import QSOPartyLogger

/// The TCI command grammar, the mode map and the CW text rule — the pure half
/// of the TCI radio. Strings are the examples printed in *TCI Protocol 2.1*
/// (Expert Electronics, September 2026), banked as
/// `docs/research/tci_protocol_2_1.txt` (Article 12).
final class TCIProtocolTests: XCTestCase {

    private typealias Command = TCIProtocol.Command

    // MARK: Parsing (spec 3.1, 4.7)

    /// Spec 4.2's own examples, in the upper case it prints them in.
    func testParsesSpecExamples() {
        XCTAssertEqual(
            TCIProtocol.parse("VFO:0,1,7100000;MODULATION:1,NFM;READY;"),
            [
                Command(name: "vfo", args: ["0", "1", "7100000"]),
                Command(name: "modulation", args: ["1", "NFM"]),
                Command(name: "ready", args: []),
            ]
        )
    }

    /// Spec 4.7 note 1: "Empty arguments are discarded during parsing."
    func testParseDropsEmptyArguments() {
        XCTAssertEqual(
            TCIProtocol.parse("vfo:0,,7100000;"),
            [Command(name: "vfo", args: ["0", "7100000"])]
        )
    }

    func testParseTrimsWhitespaceAndLineEnds() {
        XCTAssertEqual(
            TCIProtocol.parse(" vfo:0, 0 ,14025000;\r\n trx:0,false;\n"),
            [
                Command(name: "vfo", args: ["0", "0", "14025000"]),
                Command(name: "trx", args: ["0", "false"]),
            ]
        )
    }

    func testParseSurvivesJunk() {
        XCTAssertEqual(TCIProtocol.parse(""), [])
        XCTAssertEqual(TCIProtocol.parse(";;"), [])
        XCTAssertEqual(TCIProtocol.parse(":"), [])
        XCTAssertEqual(TCIProtocol.parse(":1,2;"), [])
        XCTAssertEqual(TCIProtocol.parse("vfo:;"), [Command(name: "vfo", args: [])])
        // No terminator: still one command — the frame boundary ends it.
        XCTAssertEqual(TCIProtocol.parse("ready"), [Command(name: "ready", args: [])])
    }

    /// Spec 4.7 note 3: "A logical argument is true if it equals true or 1 in
    /// any case; any other value is considered false."
    func testBool() {
        XCTAssertTrue(TCIProtocol.bool("true"))
        XCTAssertTrue(TCIProtocol.bool("TRUE"))
        XCTAssertTrue(TCIProtocol.bool("1"))
        XCTAssertFalse(TCIProtocol.bool("false"))
        XCTAssertFalse(TCIProtocol.bool("yes"))
        XCTAssertFalse(TCIProtocol.bool(""))
    }

    // MARK: Builders (spec 4.2)

    func testBuilders() {
        XCTAssertEqual(TCIProtocol.vfo(trx: 1, hz: 14_030_000), "vfo:1,0,14030000;")
        XCTAssertEqual(TCIProtocol.modulation(trx: 0, name: "lsb"), "modulation:0,lsb;")
        XCTAssertEqual(TCIProtocol.readMacroSpeed, "cw_macros_speed;")
        XCTAssertEqual(TCIProtocol.readVFO(trx: 1), "vfo:1,0;")
        XCTAssertEqual(TCIProtocol.readModulation(trx: 1), "modulation:1;")
        XCTAssertEqual(TCIProtocol.macroSpeed(42), "cw_macros_speed:42;")
        XCTAssertEqual(TCIProtocol.keyerSpeed(35), "cw_keyer_speed:35;")
        XCTAssertEqual(TCIProtocol.cwStop, "cw_macros_stop;")
        XCTAssertEqual(TCIProtocol.cwMacro(trx: 0, text: "TU RA6LH 599"), "cw_macros:0,TU RA6LH 599;")
    }

    /// Spec 4.2 `TRX` (the third argument names the audio source) and 4.3.
    func testTransmitAudioBuilders() {
        XCTAssertEqual(TCIProtocol.audioRate48k, "audio_samplerate:48000;")
        XCTAssertEqual(TCIProtocol.audioStart(trx: 1), "audio_start:1;")
        XCTAssertEqual(TCIProtocol.audioStop(trx: 1), "audio_stop:1;")
        XCTAssertEqual(TCIProtocol.key(trx: 1, on: true), "trx:1,true,tci;")
        XCTAssertEqual(TCIProtocol.key(trx: 0, on: false), "trx:0,false;")
    }

    // MARK: CW text (spec 3.2.1)

    /// `:` `,` `;` are the protocol's own separators; `<` `>` change the speed
    /// by 5 WPM and `|` runs letters together. None may reach the wire.
    func testCleanCWText() {
        XCTAssertEqual(
            TCIProtocol.cleanCWText("tu k5abc 5nn, tx: <fast> |sk|;"),
            "TU K5ABC 5NN TX FAST SK"
        )
    }

    func testCleanCWTextCollapsesWhitespace() {
        XCTAssertEqual(TCIProtocol.cleanCWText("  cq   test\tke5cw \n"), "CQ TEST KE5CW")
    }

    func testCleanCWTextKeepsWhatAContestSends() {
        XCTAssertEqual(TCIProtocol.cleanCWText("KE5CW/M 5NN TX? = +"), "KE5CW/M 5NN TX? = +")
    }

    func testCWMacroIsNilForNothingToSend() {
        XCTAssertNil(TCIProtocol.cwMacro(trx: 0, text: ";,:"))
        XCTAssertNil(TCIProtocol.cwMacro(trx: 0, text: "   "))
    }

    // MARK: Modes

    func testModeMapIn() {
        XCTAssertEqual(TCIProtocol.appRawMode(tciName: "usb"), "USB")
        XCTAssertEqual(TCIProtocol.appRawMode(tciName: "LSB"), "LSB")
        XCTAssertEqual(TCIProtocol.appRawMode(tciName: "cw"), "CW")
        XCTAssertEqual(TCIProtocol.appRawMode(tciName: "cwr"), "CW")
        XCTAssertEqual(TCIProtocol.appRawMode(tciName: "am"), "AM")
        XCTAssertEqual(TCIProtocol.appRawMode(tciName: "fm"), "FM")
        XCTAssertEqual(TCIProtocol.appRawMode(tciName: "NFM"), "FM")
        XCTAssertEqual(TCIProtocol.appRawMode(tciName: "digu"), "RTTY")
        XCTAssertEqual(TCIProtocol.appRawMode(tciName: "digl"), "RTTY")
        XCTAssertEqual(TCIProtocol.appRawMode(tciName: "rtty"), "RTTY")
        XCTAssertEqual(TCIProtocol.appRawMode(tciName: "sam"), "AM")
        XCTAssertEqual(TCIProtocol.appRawMode(tciName: "dsb"), "DSB")
    }

    func testModeMapOut() {
        let all: Set<String> = ["usb", "lsb", "cw", "cwr", "am", "sam", "dsb", "fm", "nfm", "digu", "digl", "rtty"]
        XCTAssertEqual(TCIProtocol.tciName(forAppMode: "CW", frequencyHz: 7_030_000, offered: all), "cw")
        XCTAssertEqual(TCIProtocol.tciName(forAppMode: "usb", frequencyHz: 7_030_000, offered: all), "usb")
        XCTAssertEqual(TCIProtocol.tciName(forAppMode: "LSB", frequencyHz: 14_200_000, offered: all), "lsb")
        XCTAssertEqual(TCIProtocol.tciName(forAppMode: "RTTY", frequencyHz: 14_080_000, offered: all), "digl")
        XCTAssertEqual(TCIProtocol.tciName(forAppMode: "DIGI", frequencyHz: 14_080_000, offered: all), "digu")
        XCTAssertEqual(TCIProtocol.tciName(forAppMode: "AM", frequencyHz: 3_885_000, offered: all), "am")
        XCTAssertEqual(TCIProtocol.tciName(forAppMode: "FM", frequencyHz: 29_600_000, offered: all), "fm")
        XCTAssertNil(TCIProtocol.tciName(forAppMode: "PSK31", frequencyHz: 14_070_000, offered: all))
    }

    /// The driver owns the band plan (Article 13): the same rule the other
    /// drivers use — upper sideband at and above 10 MHz, lower below.
    func testSSBResolvesByFrequency() {
        XCTAssertEqual(TCIProtocol.tciName(forAppMode: "SSB", frequencyHz: 7_200_000, offered: []), "lsb")
        XCTAssertEqual(TCIProtocol.tciName(forAppMode: "SSB", frequencyHz: 9_999_999, offered: []), "lsb")
        XCTAssertEqual(TCIProtocol.tciName(forAppMode: "SSB", frequencyHz: 10_000_000, offered: []), "usb")
        XCTAssertEqual(TCIProtocol.tciName(forAppMode: "SSB", frequencyHz: 14_200_000, offered: []), "usb")
    }

    /// A server that offers only narrow FM gets `nfm`.
    func testFMFallsBackToNFMWhenThatIsWhatIsOffered() {
        XCTAssertEqual(TCIProtocol.tciName(forAppMode: "FM", frequencyHz: 29_600_000, offered: ["usb", "nfm"]), "nfm")
    }

    /// An empty list means it has not arrived, not that nothing is allowed.
    func testAnEmptyOfferedListSendsAnyway() {
        XCTAssertEqual(TCIProtocol.tciName(forAppMode: "CW", frequencyHz: 7_030_000, offered: []), "cw")
    }

    func testAModeTheServerDidNotListIsNotSent() {
        XCTAssertNil(TCIProtocol.tciName(forAppMode: "RTTY", frequencyHz: 14_080_000, offered: ["usb", "lsb", "cw"]))
    }

    /// `RTTY` is the lower data mode, where the app's tones put the mark
    /// 2125 Hz below the dial; a server without `digl` gets nothing — not
    /// the upper mode, and not its own `rtty`.
    func testRTTYIsTheLowerDataModeOrNothing() {
        XCTAssertEqual(TCIProtocol.tciName(forAppMode: "RTTY", frequencyHz: 7_080_000, offered: []), "digl")
        XCTAssertNil(TCIProtocol.tciName(forAppMode: "RTTY", frequencyHz: 14_080_000,
                                         offered: ["usb", "lsb", "digu", "rtty"]))
        XCTAssertEqual(TCIProtocol.tciName(forAppMode: "DIGI", frequencyHz: 14_080_000,
                                           offered: ["usb", "lsb", "digu", "rtty"]), "digu")
    }

    /// A server whose own `rtty` has a known mark gets it when it lists it,
    /// and `digl` when it does not, or before its list has arrived.
    func testRTTYIsTheServersOwnModeWhereItsMarkIsKnown() {
        XCTAssertEqual(TCIProtocol.tciName(forAppMode: "RTTY", frequencyHz: 14_080_000,
                                           offered: ["usb", "digl", "rtty"], serversOwnRTTY: true), "rtty")
        XCTAssertEqual(TCIProtocol.tciName(forAppMode: "RTTY", frequencyHz: 14_080_000,
                                           offered: ["usb", "digl"], serversOwnRTTY: true), "digl")
        XCTAssertEqual(TCIProtocol.tciName(forAppMode: "RTTY", frequencyHz: 14_080_000,
                                           offered: [], serversOwnRTTY: true), "digl")
        XCTAssertEqual(TCIProtocol.tciName(forAppMode: "DIGI", frequencyHz: 14_080_000,
                                           offered: ["usb", "digu", "rtty"], serversOwnRTTY: true), "digu")
    }

    /// The sideband of the server's data modes; nil for its own `rtty` and
    /// every other mode.
    func testDataSidebandOfTheServersModes() {
        XCTAssertEqual(TCIProtocol.dataSideband(tciName: "digl"), .lower)
        XCTAssertEqual(TCIProtocol.dataSideband(tciName: "DIGU"), .upper)
        XCTAssertNil(TCIProtocol.dataSideband(tciName: "rtty"))
        XCTAssertNil(TCIProtocol.dataSideband(tciName: "usb"))
    }
}
