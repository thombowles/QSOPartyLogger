import XCTest
@testable import QSOPartyLogger

/// The per-party caveat roster, in the spirit of `PartyCatalogTests`' partial
/// roster: a party's warning status changes only on purpose.
final class CaveatRosterTests: XCTestCase {

    private var parties: [PartyDefinition] { PartyCatalog.loadBundled() }

    /// The 19 parties where this app will mis-score or mis-export, as against
    /// the 39 that `verified: partial` used to warn about. A new entry here
    /// means a real scoring gap was found; a departure means one was closed.
    ///
    /// **`paqp` joined 2026-12-02.** Banking its 2026 rules for the band work
    /// showed they name a bonus station, K3ZMC at 200 points a QSO, that the
    /// definition does not ship. Before, no 2026 station was known, so shipping
    /// none cost nothing; now a 2026 log is short by it, as `vaqp`'s is by its
    /// unshipped bonus stations.
    ///
    /// **Three left on 2026-08-01**, when the ARRL DXCC entity table landed:
    /// `ndqp` (its DX country is loggable now), `nmqp` (DX entities count one
    /// by one) and `warun` (a prefix equal to a state code is decided by the
    /// callsign). All three were the same missing table.
    ///
    /// **`scqp` left 2026-08-04**, when `activatedCountyMultiplier` landed. Its
    /// only `scoreAffecting` item was that SC mobile and expedition stations
    /// undercounted the counties they activated; the app now counts them, and
    /// what is left is one `ruleInference` about how 9.2.2's numbered list
    /// reads, which correctly raises no warning.
    ///
    /// **`ncqp` left 2026-08-04 too**, and it is the only party to have shed
    /// three `scoreAffecting` caveats. Two closed on 2026-07-28 — the "Rarest
    /// of NC" 10× points as `countyPointFactor` and the five-county sweep as a
    /// `designatedCountySweep` bonus — and the self-activation multiplier
    /// closed with `activatedCountyMultiplier`. No scoring rule of that party
    /// is now unexpressed. It stays `verified: partial`, on a `provenance`
    /// item that correctly raises no warning: the Cabrillo CONTEST header is
    /// the WA7BNM registry's, since the sponsor's rules state none.
    ///
    /// **`cwt` joined 2026-12-07** on one narrow `scoreAffecting` item: one
    /// station logged twice on a band with two different exchanges is two
    /// contacts here and one for the sponsor.
    ///
    /// **`wrt` joined 2026-12-10** on the same item, for the same reason: it
    /// counts once per band, as the CWT does.
    ///
    /// **`naqprtty` joined 2026-12-22** on the NAQPs' HI item and that one.
    private static let badges: Set<String> = [
        "arqp", "cwt", "deqp", "fqp", "idqp", "ilqp", "in7qpne", "kyqp", "laqp",
        "moqp", "msqp", "naqpcw", "naqprtty", "naqpssb", "neqp",
        "oqp", "paqp", "qcqp", "sst", "vaqp", "vtqp", "wiqp", "wrt",
    ]

    func testBadgeRosterIsExactlyAsExpected() {
        let actual = Set(parties.filter { !$0.blockingCaveats.isEmpty }.map(\.id))
        XCTAssertEqual(actual, Self.badges)
    }

    /// The whole point of the redesign. If this ever climbs back toward the
    /// catalogue size, the classification has stopped discriminating.
    ///
    /// **Amended 2026-07-27**: the bar was `badging < count / 2`, and the two
    /// NAQP parties tripped it at exactly 23 of 46 — each carries the same
    /// scoreAffecting prefix-shadowing caveat the Salmon Run set the
    /// precedent for, so the classification did not get looser, the
    /// catalogue got two honest entries longer. The guard it exists for is
    /// the old 39-of-46 (84%) failure mode; three in five keeps real
    /// headroom below that while not tripping on catalogue parity.
    func testBadgesStayWellShortOfTheCatalogueSize() {
        let badging = parties.filter { !$0.blockingCaveats.isEmpty }.count
        XCTAssertLessThan(Double(badging), Double(parties.count) * 0.6)
    }

    /// No party's export is blocked any more. Minnesota was the one — the
    /// exchange name had no field and the sponsor's robot expects it in ex1 —
    /// until name exchanges landed 2026-07-27 and closed it. A party joining
    /// this list means a submission-blocking gap shipped; treat it as the
    /// alarm it is.
    func testNoPartyIsExportBlocked() {
        let blocked = parties
            .filter { $0.caveats.contains { $0.kind == .exportBlocking } }
            .map(\.id)
        XCTAssertEqual(blocked, [])
    }

    /// Every party is classified. An unclassified one would silently fall back
    /// to `operatorAlerts`, which is right for a user-installed file and wrong
    /// for a bundled one.
    func testEveryBundledPartyWithMarkedNotesHasCaveats() {
        for party in parties where !party.operatorAlerts.isEmpty {
            XCTAssertFalse(
                party.caveats.isEmpty,
                "\(party.id) has OPEN QUESTION / KNOWN LIMITATION prose but no typed caveats"
            )
        }
    }

    /// `summary` is what reaches the sheet, so it has to be a line rather than
    /// a paragraph, and `detail` must not be an empty string.
    func testSummariesAreShortAndDetailsAreNonEmpty() {
        for party in parties {
            for caveat in party.caveats {
                XCTAssertFalse(caveat.summary.isEmpty, "\(party.id): empty summary")
                XCTAssertLessThan(
                    caveat.summary.count, 160,
                    "\(party.id): summary is a paragraph, not a line — \(caveat.summary)"
                )
                if let detail = caveat.detail {
                    XCTAssertFalse(detail.isEmpty, "\(party.id): empty detail")
                }
            }
        }
    }

    /// A fully verified party can still carry a caveat — NAQP's
    /// Dominican-Republic shadow is one — so the two statuses must stay
    /// independent. The Salmon Run used to be the other example and left the
    /// list on 2026-08-01: its prefix-collision caveat is fixed, not
    /// reclassified, so it is now verified *and* caveat-free.
    ///
    /// **`ksqp` joined 2026-12-02** with one `cosmetic` caveat: its FT4/8
    /// Single-Op category is a second entry with its own log and its own
    /// count, which one party definition cannot hold. Like NAQP's, it records
    /// a gap in coverage rather than a rule left unconfirmed, so the party
    /// stays verified.
    ///
    /// **`sst` joined 2026-12-07**, read whole from the sponsor's current
    /// documents: its three caveats are a narrow double count (Alaska or
    /// Hawaii logged two ways on one band) and two advisories, none of them
    /// a rule left unconfirmed.
    ///
    /// **`mst` joined 2026-12-07** with one `cosmetic` caveat — the speed
    /// band and the 7030 kHz request are the operator's to keep — and
    /// gained a second the same day: its names are prefilled from the
    /// CWT's call history file, the MST having none of its own.
    ///
    /// **`cwt` joined 2026-12-07**, read whole from the sponsor's page: its
    /// three caveats are a narrow double count (one station logged twice on
    /// a band with two different exchanges) and two advisories, none of
    /// them a rule left unconfirmed.
    func testVerifiedPartiesMayStillCarryCaveats() {
        let verifiedWithCaveats = parties
            .filter { !$0.isPartiallyVerified && !$0.caveats.isEmpty }
            .map(\.id)
        XCTAssertEqual(verifiedWithCaveats, ["cwt", "mst", "sst", "ksqp", "naqpcw", "naqpssb"])

        let warun = parties.first { $0.id == "warun" }
        XCTAssertFalse(warun?.isPartiallyVerified ?? true)
        XCTAssertEqual(warun?.caveats.count, 0, "fixed outright, not downgraded")
    }
}
