import XCTest
@testable import QSOPartyLogger

/// Outgoing spots from a log that is not a QSO party — a POTA log, a special
/// event log. The scope carries what every log has (the cluster remark's
/// tag) and, optionally, what only a party has (the hub, the county row).
/// Spec: docs/superpowers/specs/2026-12-03-special-event-station-design.md,
/// "Outgoing spots".
final class SpotScopeTests: XCTestCase {

    private func draft(_ networks: Set<SpotNetwork>) -> SpotDraft {
        SpotDraft(station: "W1AW/5", frequencyKHz: 14250, county: nil, comment: "",
                  poster: "KE5CW", park: "", mode: "SSB", networks: networks)
    }

    func testClusterRemarkCarriesTheScopeTag() {
        XCTAssertEqual(draft([.cluster]).preview(for: .cluster, scope: SpotScope(clusterTag: "WAS-250")),
                       "DX 14250 W1AW/5 WAS-250")
    }

    func testNoTagWritesNoRemark() {
        XCTAssertEqual(draft([.cluster]).preview(for: .cluster, scope: SpotScope(clusterTag: nil)),
                       "DX 14250 W1AW/5")
    }

    func testAClusterSpotNeedsNoParty() {
        XCTAssertNil(draft([.cluster]).problem(for: .cluster, scope: SpotScope(clusterTag: nil)))
        XCTAssertTrue(draft([.cluster]).canPost(scope: SpotScope(clusterTag: nil)))
    }

    func testPartyScopeEqualsThePartyForm() throws {
        let ksqp = try XCTUnwrap(PartyCatalog.party(id: "ksqp"))
        var d = draft([.cluster, .hub])
        d.county = ksqp.counties.first?.abbr
        let scope = SpotScope(party: ksqp)
        XCTAssertEqual(scope.clusterTag, ksqp.cabrilloContest)
        XCTAssertEqual(d.preview(for: .cluster, scope: scope), d.preview(for: .cluster, party: ksqp))
        XCTAssertEqual(d.preview(for: .hub, scope: scope), d.preview(for: .hub, party: ksqp))
        XCTAssertEqual(d.problems(scope: scope), d.problems(party: ksqp))
        XCTAssertEqual(d.canPost(scope: scope), d.canPost(party: ksqp))
    }

    func testHubIsNeverPostableWithoutAParty() {
        let scope = SpotScope(clusterTag: nil)
        XCTAssertEqual(draft([.hub]).problem(for: .hub, scope: scope),
                       SpotNetworkAvailability.hubPartiesOnly)
        XCTAssertFalse(draft([.hub]).canPost(scope: scope))
    }

    func testHubUnavailableSaysWhyWithoutAParty() {
        let context = SpotNetworkAvailability.Context(
            clusterConnected: true, clusterHost: "node", clusterBlockedReason: nil,
            hubHost: nil, target: .myself, myParks: [], draftPark: "", isParty: false)
        XCTAssertEqual(SpotNetworkAvailability.availability(of: .hub, in: context),
                       .unavailable("QSO Party Hub takes QSO party spots only"))
        XCTAssertEqual(SpotNetworkAvailability.available(in: context), [.cluster])
    }

    /// A party with no hub page keeps the sentence it has always had.
    func testAPartyWithoutAHubPageKeepsItsOwnReason() {
        let context = SpotNetworkAvailability.Context(
            clusterConnected: true, clusterHost: "node", clusterBlockedReason: nil,
            hubHost: nil, target: .myself, myParks: [], draftPark: "")
        XCTAssertEqual(SpotNetworkAvailability.availability(of: .hub, in: context),
                       .unavailable(SpotNetworkAvailability.noHubPage))
    }

    @MainActor
    func testDispatcherNeverPostsToTheHubWithoutAParty() {
        var hubPosts = 0
        var clusterCommands: [String] = []
        let dispatcher = SpotDispatcher(transports: .init(
            sendClusterCommand: { clusterCommands.append($0); return true },
            postToHub: { _, _ in hubPosts += 1 },
            postToPota: { _ in }))
        dispatcher.send(draft([.cluster, .hub]), scope: SpotScope(clusterTag: "WAS-250"))
        XCTAssertEqual(clusterCommands, ["DX 14250 W1AW/5 WAS-250"])
        XCTAssertEqual(hubPosts, 0)
    }
}
