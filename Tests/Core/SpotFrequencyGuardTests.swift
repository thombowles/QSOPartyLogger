import XCTest
@testable import QSOPartyLogger

/// A frequency is a number somebody else typed — a cluster node, a hub poster,
/// a POTA activator, or the operator's own paste — and Swift reads "nan",
/// "inf" and "1e30" as numbers without complaint. `Int(_:)` traps on all
/// three (NaN, infinity, anything beyond `Int.max`), so one malformed spot
/// could end a contest run wherever a kilohertz turned into a band.
///
/// The contract these tests hold: a value that is not a whole number of
/// kilohertz `Int` can hold is on no band; a spot carrying one is dropped like
/// any other line that is not a spot; and nothing that looks one up, formats
/// it or judges it traps.
final class SpotFrequencyGuardTests: XCTestCase {

    /// Spellings `Double(_:)` accepts that no spot can have as a frequency.
    private static let notAFrequency = [
        "nan", "inf", "-inf",
        "1e30", "-1e30",
        "9223372036854775808",      // Int.max + 1: the first integer `Int(_:)` traps on
    ]

    private static var notAFrequencyValues: [Double] {
        notAFrequency.compactMap(Double.init)
    }

    private func party(_ id: String) throws -> PartyDefinition {
        try XCTUnwrap(PartyCatalog.party(id: id))
    }

    /// The premise of every test below, pinned: none of these is a parse
    /// failure. If Swift ever stopped reading them, the tests would pass
    /// for the wrong reason.
    func testSwiftReadsEveryOneOfThemAsANumber() {
        XCTAssertEqual(Self.notAFrequencyValues.count, Self.notAFrequency.count)
        XCTAssertTrue(Self.notAFrequencyValues.contains { $0.isNaN })
        XCTAssertTrue(Self.notAFrequencyValues.contains { $0.isInfinite })
    }

    // MARK: The one conversion

    /// `Band.from(freqKHz: Double)` replaces `Band.from(freqKHz: Int(x.rounded()))`
    /// and answers exactly what that spelling did wherever the spelling did
    /// not trap — at every band edge, rounded either way.
    func testBandFromDoubleAnswersWhatTheIntSpellingDid() {
        XCTAssertEqual(Band.from(freqKHz: 14025.4), .m20, "control")
        XCTAssertEqual(Band.from(freqKHz: 1799.5), .m160, "rounds up onto the edge, as Int(x.rounded()) did")
        XCTAssertNil(Band.from(freqKHz: 1799.4), "and rounds down off it")

        var samples: [Double] = [0, 1, -1, -14025, 599, 144_200, 146_520.51, 432_100, 1_296_100]
        for band in Band.allCases {
            for edge in [Double(band.rangeKHz.lowerBound), Double(band.rangeKHz.upperBound)] {
                samples += [edge - 0.6, edge - 0.5, edge - 0.4, edge, edge + 0.4, edge + 0.5, edge + 0.6]
            }
        }
        for kHz in samples {
            XCTAssertEqual(Band.from(freqKHz: kHz), Band.from(freqKHz: Int(kHz.rounded())), "\(kHz) kHz")
        }
    }

    func testBandFromDoubleIsNilForWhatIsNoFrequency() {
        let beyond: [Double] = [.greatestFiniteMagnitude, -.greatestFiniteMagnitude, Double(Int.max)]
        for kHz in Self.notAFrequencyValues + beyond {
            XCTAssertNil(Band.from(freqKHz: kHz), "\(kHz)")
            XCTAssertNil(Band.wholeKHz(kHz), "\(kHz)")
        }
    }

    /// Whole kilohertz stop exactly where `Int` does, on both sides — just
    /// inside converts (and is on no band), just outside does not.
    func testWholeKilohertzStopsExactlyWhereIntDoes() {
        let largest = Double(Int.max).nextDown      // 2^63 − 1024: Double(Int.max) itself rounds up to 2^63
        XCTAssertEqual(Band.wholeKHz(largest), 9_223_372_036_854_774_784)
        XCTAssertNil(Band.from(freqKHz: largest), "an integer, and on no band")
        XCTAssertEqual(Band.wholeKHz(Double(Int.min)), Int.min)
        XCTAssertNil(Band.wholeKHz(Double(Int.min).nextDown))
        XCTAssertEqual(Band.wholeKHz(14025.5), 14026, "halves go away from zero, as rounded() always did")
        XCTAssertEqual(Band.wholeKHz(-14025.5), -14026)
    }

    // MARK: DX cluster lines

    private func broadcast(_ frequency: String) -> String {
        "DX de W3LPL:     \(frequency)  K5ABC        loud in VA                    1523Z"
    }

    private func showDX(_ frequency: String) -> String {
        "\(frequency)  K5ABC     24-Jul-2026 1523Z  loud in VA  <W3LPL>"
    }

    func testBroadcastLineWhoseFrequencyIsNoFrequencyIsDropped() {
        XCTAssertEqual(
            SpotParser.parseBroadcast(broadcast("14026.1"), receivedAt: Date())?.band, .m20,
            "control: the line is a spot but for its frequency")
        for text in Self.notAFrequency {
            XCTAssertNil(SpotParser.parseBroadcast(broadcast(text), receivedAt: Date()), "\(text) kHz")
            XCTAssertNil(SpotParser.parse(broadcast(text), receivedAt: Date()), "\(text) kHz")
        }
    }

    func testShowDXLineWhoseFrequencyIsNoFrequencyIsDropped() {
        XCTAssertEqual(
            SpotParser.parseShowDX(showDX("14026.1"), receivedAt: Date())?.band, .m20,
            "control: the line is a spot but for its frequency")
        for text in Self.notAFrequency {
            XCTAssertNil(SpotParser.parseShowDX(showDX(text), receivedAt: Date()), "\(text) kHz")
            XCTAssertNil(SpotParser.parse(showDX(text), receivedAt: Date()), "\(text) kHz")
        }
    }

    // MARK: The hub

    /// `[time, spot, freq, qth, comment, poster]` rows in the page's own table.
    private func hubPage(rows: [[String]]) -> String {
        let header = HubSpotParser.expectedHeader.map { "<th>\($0)</th>" }.joined()
        let body = rows
            .map { "<tr>" + $0.map { "<td>\($0)</td>" }.joined() + "</tr>" }
            .joined(separator: "\n")
        return "<html><body><table id=spots><tr>\(header)</tr>\n\(body)</table></body></html>"
    }

    /// The hub's frequency column is free text. `normalize` only asks for
    /// `value > 0`, so "inf" reaches the band test — which has to refuse it.
    /// "1e306" is finite but overflows to infinity in the MHz reading.
    func testHubFrequencyTextThatIsNoFrequencyIsNotReadAsOne() {
        XCTAssertEqual(HubFrequency.normalize("14045.25")?.kHz, 14045.25, "control")
        for text in Self.notAFrequency + ["Infinity", "NaN", "1e306"] {
            XCTAssertNil(HubFrequency.normalize(text), text)
        }
    }

    func testHubRowWhoseFrequencyIsNoFrequencyIsRejectedLikeAnyUnreadableRow() throws {
        let alqp = try party("alqp")
        let good = ["2026-07-25 22:56:10", "W4NBS", "7041.4", "LAWR", "", "N4EMP"]
        let control = HubSpotParser.parse(html: hubPage(rows: [good]), party: alqp)
        XCTAssertEqual(control.spots.map(\.call), ["W4NBS"], "control: the page and the row read")

        for text in Self.notAFrequency {
            let bad = ["2026-07-25 22:55:48", "W5LNX", text, "CHIL", "", "W6ECK"]
            let result = HubSpotParser.parse(html: hubPage(rows: [bad, good]), party: alqp)
            XCTAssertEqual(result.spots.map(\.call), ["W4NBS"], "\(text): only the readable row survives")
            XCTAssertEqual(result.rejected.count, 1, "\(text): the unreadable row is reported, not lost")
            XCTAssertFalse(result.headerMismatch)
        }
    }

    // MARK: The POTA board

    private func boardRow(_ frequency: String) -> PotaSpot.BoardSpot {
        PotaSpot.BoardSpot(activator: "W1AW", reference: "US-0001", spotter: "W1AW",
                           frequency: frequency, mode: "CW", spotTime: nil, source: nil)
    }

    /// `api.pota.app` takes a spot with no authentication: the frequency
    /// string is whatever the poster sent, and `kHz > 1000` lets infinity by.
    func testBoardRowWhoseFrequencyIsNoFrequencyIsDropped() {
        let now = Date(timeIntervalSince1970: 0)
        XCTAssertEqual(PotaSpot.mapToSpots([boardRow("14039.5")], now: now).count, 1, "control")
        for text in Self.notAFrequency {
            XCTAssertTrue(PotaSpot.mapToSpots([boardRow(text)], now: now).isEmpty,
                          "\(text): a board row that is no frequency is not a spot")
        }
    }

    /// How a poisoned row actually hurt. The row itself is only data; what
    /// traps is the store comparing ids — `call|band`, and the band is an
    /// `Int` conversion of the frequency — on the *next* spot added.
    @MainActor
    func testBoardWithPoisonedRowsFeedsTheStoreWithoutTrapping() throws {
        let json = """
        [{"activator":"W1AW","reference":"US-0001","spotter":"N1XX","frequency":"inf","mode":"SSB"},
         {"activator":"K1AA","reference":"US-0002","spotter":"N1XX","frequency":"14285","mode":"SSB"},
         {"activator":"W2BB","reference":"US-0003","spotter":"N1XX","frequency":"1e30","mode":"CW"},
         {"activator":"N3CC","reference":"US-0004","spotter":"N1XX","frequency":"7185.5","mode":"SSB"}]
        """
        let rows = try XCTUnwrap(PotaSpot.board(from: Data(json.utf8)))
        XCTAssertEqual(rows.count, 4, "the page decodes — the rows are the poison, not the page")

        let store = SpotStore()
        store.replace(source: .pota, with: PotaSpot.mapToSpots(rows, now: Date(timeIntervalSince1970: 0)))

        XCTAssertEqual(Set(store.all.map(\.call)), ["K1AA", "N3CC"])
        XCTAssertEqual(store.spots(band: .m20).map(\.call), ["K1AA"])
        XCTAssertEqual(store.spots(band: .m40).map(\.call), ["N3CC"])
    }

    // MARK: Whatever reaches a Spot

    /// Defence in depth: whatever builds a `Spot`, asking it for its band or
    /// its id is never what ends the run.
    func testSpotCarryingNoFrequencyHasNoBandAndStillHasAnID() {
        for kHz in Self.notAFrequencyValues {
            let spot = Spot(call: "K5ABC", freqKHz: kHz, spotter: "W3LPL", comment: "",
                            receivedAt: Date(timeIntervalSince1970: 0))
            XCTAssertNil(spot.band, "\(kHz)")
            XCTAssertEqual(spot.id, "K5ABC|?", "\(kHz)")
        }
    }

    /// No band is the answer `modeClass` already gives for a frequency
    /// outside every band; a non-frequency is no different.
    func testModeClassOfNoFrequencyIsTheNoBandAnswer() {
        XCTAssertEqual(SpotFilter.modeClass(freqKHz: 599, comment: ""), .phone, "control: no band")
        for kHz in Self.notAFrequencyValues {
            XCTAssertEqual(SpotFilter.modeClass(freqKHz: kHz, comment: ""), .phone, "\(kHz)")
        }
    }

    // MARK: Going out

    /// "Whole kilohertz print as integers" — only when there is an integer.
    /// A garbage value stays visibly garbage in the sheet's preview.
    func testSpotFrequencyTextNeverTrapsOnWhatIsNoFrequency() {
        XCTAssertEqual(SpotFrequency.text(kHz: 14150), "14150", "control")
        XCTAssertEqual(SpotFrequency.text(kHz: .infinity), "inf")
        XCTAssertEqual(SpotFrequency.text(kHz: -.infinity), "-inf")
        XCTAssertEqual(SpotFrequency.text(kHz: .nan), "nan")
        XCTAssertGreaterThan(SpotFrequency.text(kHz: 1e30).count, 10,
                             "longer than the hub's 10-character field, so it can never pass for a frequency")
    }

    func testHubSelfSpotRefusesWhatIsNoFrequency() throws {
        let alqp = try party("alqp")
        func fields(_ kHz: Double) -> HubSelfSpot.Fields {
            HubSelfSpot.Fields(station: "KE5CW", frequencyKHz: kHz, county: "MDSN",
                               comment: "", poster: "KE5CW")
        }
        XCTAssertNil(HubSelfSpot.validate(fields(7047), party: alqp), "control")
        for kHz in Self.notAFrequencyValues {
            XCTAssertNotNil(HubSelfSpot.validate(fields(kHz), party: alqp), "\(kHz)")
        }
        XCTAssertEqual(HubSelfSpot.validate(fields(.infinity), party: alqp), .frequencyNotOnAPartyBand)
    }

    /// The premise of the sheet test below, pinned. The sheet's frequency
    /// field is `TextField(value: $draft.frequencyKHz, format: .number)`, and
    /// that format's own parse strategy accepts three of the four spellings
    /// that trap `Int(_:)` — and a 22-digit string, which is only a long
    /// number. So a keyboard reaches this with no network involved. (The
    /// spelled-out "inf" it refuses.)
    func testTheSpotSheetsFrequencyFieldAcceptsWhatTrappedInt() throws {
        let strategy = FloatingPointFormatStyle<Double>.number
            .locale(Locale(identifier: "en_US")).parseStrategy
        XCTAssertEqual(try strategy.parse("1e30"), 1e30)
        XCTAssertEqual(try strategy.parse("∞"), .infinity)
        XCTAssertTrue(try strategy.parse("nan").isNaN)
        XCTAssertEqual(try strategy.parse("1000000000000000000000"), 1e21)
    }

    /// The spot sheet re-judges its draft, and re-previews what each network
    /// would carry, whenever the frequency field commits — and that field takes
    /// `1e30` and `∞`. No network may accept such a draft, and none of them
    /// may trap on it.
    func testSpotSheetNeverTrapsAndNeverOffersToPostWhatIsNoFrequency() throws {
        let alqp = try party("alqp")
        var draft = SpotDraft.empty
        draft.station = "K5ABC"
        draft.poster = "KE5CW"
        draft.county = "MDSN"
        draft.park = "US-0001"
        draft.mode = "SSB"
        draft.networks = Set(SpotNetwork.allCases)

        draft.frequencyKHz = 7047
        XCTAssertTrue(draft.canPost(party: alqp), "control: the draft is postable but for its frequency")

        for kHz in Self.notAFrequencyValues {
            draft.frequencyKHz = kHz
            for network in SpotNetwork.allCases {
                XCTAssertNotNil(draft.problem(for: network, party: alqp), "\(network) took \(kHz)")
                XCTAssertFalse(draft.preview(for: network, party: alqp).isEmpty, "\(network) preview of \(kHz)")
            }
            XCTAssertFalse(draft.canPost(party: alqp), "\(kHz)")
        }
    }
}
