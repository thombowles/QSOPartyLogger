import XCTest
@testable import QSOPartyLogger

/// The RTTY message set: a third set beside CW and phone, stored with the
/// log's other messages (`ContestLog.messages`), defaulted per contest through
/// a fallback, never written into a party or contest file.
///
/// The default strings are fixed here from the banked practice,
/// `docs/research/rtty_message_practice.md` — W0YK's "Tips to Improve Your
/// RTTY Contest Performance" (CTU, 15 May 2025), slides 22–24 and 26, read on
/// the page 2026-12-10:
///
/// - slide 22, the basic sequence: `RU NW6P NW6P CQ` / `AA5AU AA5AU` /
///   `AA5AU 599 CA CA` / `[NW6P] TU 599 LA LA` / `[AA5AU] TU NW6P CQ`
/// - slide 23, his own Roundup keys: `%RRU P49X P49X CQ %O%E`,
///   `%R%C 599 %N %N %E`, `%RTU P49X CQ %O%E`, `P49X %E`, `%RAGN %E`,
///   and on his second set `%RQRZ %E`, `%RCALL? %E`, `%RTU 599 %N %N %L%E`
/// - "599, not 5NN", "Space (not hyphen)", "Omit 'DE'", "'CQ' at end of CQ
///   message"
///
/// `%R` (a new line) and the space before `%E` are framing, which the sender
/// adds (design, "### Messages"), so a stored message carries neither.
final class RTTYMessageSetTests: XCTestCase {

    private func roundup() throws -> ContestDefinition {
        try XCTUnwrap(ContestCatalog.loadBundled(bundle: .main).first { $0.id == "arrlrtty" })
    }

    private func fixture(_ name: String) throws -> Data {
        let url = try XCTUnwrap(Bundle(for: Self.self).url(forResource: name, withExtension: "qplog"),
                                "\(name).qplog missing from Tests/Fixtures/Logs")
        return try Data(contentsOf: url)
    }

    // MARK: The log file

    /// `pre-rtty-roundup.qplog` was written by commit 07e40cd, the build
    /// before this set existed. It decodes, has no RTTY set of its own (the
    /// contest's defaults stand in), and re-encodes byte for byte: a log that
    /// never touches RTTY never gains the key.
    func testALogWrittenBeforeTheRTTYSetReEncodesByteForByte() throws {
        let data = try fixture("pre-rtty-roundup")
        let log = try ContestLog.decode(from: data)
        XCTAssertNil(log.messages.rtty)
        XCTAssertEqual(log.messages.run[0], "CQ RU {MYCALL} {MYCALL}", "the CW set is untouched")
        XCTAssertEqual(log.messages.phoneRun[7], 5, "the phone set is untouched")
        let again = try log.encoded()
        XCTAssertEqual(String(decoding: again, as: UTF8.self), String(decoding: data, as: UTF8.self))
        XCTAssertFalse(String(decoding: again, as: UTF8.self).contains("\"rtty\""))
        // The fixture is `ContestLog.encoded()` output, not a file the app
        // saved (no score stamp). Saved the way the app saves it, at this
        // build, with the RTTY set untouched, it still gains no `rtty` key.
        let saved = try LogDocument.dataForSaving(log)
        XCTAssertFalse(String(decoding: saved, as: UTF8.self).contains("\"rtty\""))
        XCTAssertNil(try ContestLog.decode(from: saved).messages.rtty)
    }

    /// An edited set is written under its own key, and only then — and comes
    /// back whole. The key is the one optional addition to the file.
    func testAnEditedRTTYSetIsWrittenAndReadBack() throws {
        let data = try fixture("pre-rtty-roundup")
        var log = try ContestLog.decode(from: data)
        var rtty = MessageSets.rttyDefaults(for: try roundup(), sideID: "wve")
        rtty.run[0] = "CQ RU {MYCALL} {MYCALL} {MYCALL} CQ"
        log.messages.rtty = rtty
        let written = try log.encoded()
        XCTAssertTrue(String(decoding: written, as: UTF8.self).contains("\"rtty\""))
        XCTAssertEqual(try ContestLog.decode(from: written).messages.rtty, rtty)

        // Take the key away again and the rest of the file is the old file.
        log.messages.rtty = nil
        XCTAssertEqual(try log.encoded(), data)
    }

    // MARK: Defaults, expanded for the Roundup

    private func expand(_ template: String, log: ContestLog, contest: ContestDefinition,
                        call: String, serial: String = "") -> String {
        let form = ContestEntryForm(contest: contest, sideID: log.sideID)
        return AppSettings.expandMacros(
            template, myCall: log.station.callsign, call: call, rst: ModeClass.digital.defaultRST,
            exchange: form.exchangeMacro(log: log), serial: serial)
    }

    private func roundupLog(call: String, side: String, location: String?) throws -> ContestLog {
        var log = ContestLog(partyID: "arrlrtty")
        log.station.callsign = call
        log.sideID = side
        log.sentExchange = location.map { ["rst": ["599"], "location": [$0]] } ?? ["rst": ["599"]]
        return log
    }

    /// A W/VE station sends its state twice (slide 22: `AA5AU 599 CA CA`).
    func testTheRoundupDefaultsForAWVEStation() throws {
        let c = try roundup()
        let log = try roundupLog(call: "KE5CW", side: "wve", location: "TX")
        let d = LogDocument.defaultRTTYMessages(contestID: "arrlrtty", sideID: "wve")
        XCTAssertEqual(expand(d.run[0], log: log, contest: c, call: "AA5AU"), "RU KE5CW KE5CW CQ")
        XCTAssertEqual(expand(d.run[1], log: log, contest: c, call: "AA5AU"), "AA5AU 599 TX TX")
        XCTAssertEqual(expand(d.run[2], log: log, contest: c, call: "AA5AU"), "TU KE5CW CQ")
        XCTAssertEqual(expand(d.searchPounce[0], log: log, contest: c, call: "NW6P"), "KE5CW KE5CW")
        XCTAssertEqual(expand(d.searchPounce[1], log: log, contest: c, call: "NW6P"), "TU 599 TX TX")
    }

    /// A DX station sends its serial number twice (slide 23: `%R%C 599 %N %N %E`,
    /// "Serial number twice").
    func testTheRoundupDefaultsForADXStation() throws {
        let c = try roundup()
        let log = try roundupLog(call: "DL1QW", side: "dx", location: nil)
        let d = LogDocument.defaultRTTYMessages(contestID: "arrlrtty", sideID: "dx")
        XCTAssertEqual(d.run[1], "{CALL} {RST} {SERIAL} {SERIAL}")
        XCTAssertEqual(expand(d.run[0], log: log, contest: c, call: "KE5CW"), "RU DL1QW DL1QW CQ")
        XCTAssertEqual(expand(d.run[1], log: log, contest: c, call: "KE5CW", serial: "1"), "KE5CW 599 1 1")
        XCTAssertEqual(expand(d.searchPounce[1], log: log, contest: c, call: "KE5CW", serial: "12"),
                       "TU 599 12 12")
    }

    /// The whole set, as stored: the tokens CW messages use, no framing.
    func testTheWholeRoundupSet() throws {
        let d = MessageSets.rttyDefaults(for: try roundup(), sideID: "wve")
        XCTAssertEqual(d.run, [
            "RU {MYCALL} {MYCALL} CQ", "{CALL} {RST} {EXCH} {EXCH}", "TU {MYCALL} CQ", "{MYCALL}",
            "AGN", "CALL?", "QRZ", "",
        ])
        XCTAssertEqual(d.searchPounce, [
            "{MYCALL} {MYCALL}", "TU {RST} {EXCH} {EXCH}", "{EXCH} {EXCH}", "{MYCALL}",
            "AGN", "", "", "",
        ])
    }

    /// The practice's rules, held across every bundled contest and party:
    /// `CQ` last in the CQ, `599` never cut, no `DE`, spaces not hyphens, no
    /// framing in the stored text.
    func testEveryContestsDefaultsKeepThePractice() {
        let contests = ContestCatalog.loadBundled(bundle: .main)
        XCTAssertFalse(contests.isEmpty)
        for contest in contests {
            for side in contest.sides.map(\.id) + [nil] {
                let d = side.map { MessageSets.rttyDefaults(for: contest, sideID: $0) }
                    ?? MessageSets.rttyDefaults(for: contest)
                XCTAssertTrue(d.run[0].hasSuffix(" CQ"), "\(contest.id): \(d.run[0])")
                XCTAssertEqual(d.run[0].components(separatedBy: "{MYCALL}").count - 1, 2, contest.id)
                XCTAssertEqual(d.searchPounce[0], "{MYCALL} {MYCALL}", contest.id)
                for message in d.run + d.searchPounce {
                    XCTAssertFalse(message.contains("5NN"), "\(contest.id): \(message)")
                    XCTAssertFalse(message.split(separator: " ").contains("DE"), "\(contest.id): \(message)")
                    XCTAssertFalse(message.contains("-"), "\(contest.id): \(message)")
                    XCTAssertEqual(message, message.trimmingCharacters(in: .whitespacesAndNewlines),
                                   "\(contest.id): framing is the sender's")
                    XCTAssertLessThanOrEqual(message.components(separatedBy: "{RST}").count - 1, 1,
                                             "\(contest.id): the report goes once — \(message)")
                }
            }
        }
    }

    /// A contest with no CQ word of its own leads with `CQ`; a nil contest
    /// (an unknown id) takes the report-and-exchange form, as CW does.
    func testAContestWithNoCQWordAndAnUnknownOne() {
        let d = MessageSets.rttyDefaults(for: nil as ContestDefinition?)
        XCTAssertEqual(d.run[0], "CQ {MYCALL} {MYCALL} CQ")
        XCTAssertEqual(d.run[1], "{CALL} {RST} {EXCH} {EXCH}")
        XCTAssertEqual(MessageSets.defaults(for: nil as PartyDefinition?).searchPounce[1], "{RST} {EXCH}",
                       "the CW form the nil fallback mirrors")
    }

    /// The special-event CQ, as built — the app's own, not the banked
    /// practice: the event's name stands where a contest's word would, and
    /// with no name there is no leading word at all (not `CQ`), because the
    /// name macro takes its gap with it.
    func testTheSpecialEventCQAsBuilt() throws {
        let event = try XCTUnwrap(ContestCatalog.loadBundled(bundle: .main).first { $0.id == "specialevent" })
        let d = MessageSets.rttyDefaults(for: event, sideID: "all")
        XCTAssertEqual(d.run[0], "{EVENT} {MYCALL} {MYCALL} CQ")
        XCTAssertEqual(MessageSets.rttyDefaults(for: event).run[0], d.run[0])
        func expanded(_ name: String) -> String {
            AppSettings.expandMacros(d.run[0], myCall: "W1AW/5", call: "", rst: "599", exchange: "", event: name)
        }
        XCTAssertEqual(expanded("ALAMO 290"), "ALAMO 290 W1AW/5 W1AW/5 CQ")
        XCTAssertEqual(expanded(""), "W1AW/5 W1AW/5 CQ")
    }

    /// The defaults reach a log only through the fallback: an untouched log
    /// holds nil and reads its contest's set, whichever side it is on.
    func testAnUntouchedLogReadsItsContestsDefaults() throws {
        let sets = MessageSets.standard
        let wve = LogDocument.defaultRTTYMessages(contestID: "arrlrtty", sideID: "wve")
        XCTAssertNil(sets.rtty)
        XCTAssertEqual(sets.rttyMessages(defaults: wve), wve)
        XCTAssertEqual(sets.rttyMessages(defaults: wve).messages(for: .searchPounce), wve.searchPounce)
        var edited = sets
        edited.rtty = MessageSets.RTTYMessages(run: ["X"], searchPounce: ["Y"])
        XCTAssertEqual(edited.rttyMessages(defaults: wve).messages(for: .run), ["X"])
    }

    // MARK: Characters RTTY cannot send

    /// The macros are not text and are never flagged; lower case goes out as
    /// upper case and is not flagged; each unsendable character is listed
    /// once, in the order typed.
    func testUnsendableCharactersIgnoreMacrosAndCase() {
        XCTAssertEqual(MessageSets.rttyUnsendable(in: "RU {MYCALL} {MYCALL} CQ"), [])
        XCTAssertEqual(MessageSets.rttyUnsendable(in: "tu {mycall} cq"), ["{", "}"])
        XCTAssertEqual(MessageSets.rttyUnsendable(in: "QRZ [TX] [TX] é"), ["[", "]", "é"])
        XCTAssertEqual(MessageSets.rttyUnsendable(in: "599 1234 1234? NR/2"), [])
    }
}
