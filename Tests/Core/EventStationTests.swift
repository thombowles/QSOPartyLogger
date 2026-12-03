import XCTest
@testable import QSOPartyLogger

/// The one place that answers "which call is this?" for a log operated under
/// an event callsign — W1AW/5 on the air, KE5CW at the key. Spec:
/// docs/superpowers/specs/2026-12-03-special-event-station-design.md,
/// "Two calls".
final class EventStationTests: XCTestCase {

    /// A minimal v2 contest, decoded the way a bundled file is.
    static func contestJSON(eventStation: Bool, cabrillo: String = "X", extra: String = "") -> String {
        """
        {
          "schemaVersion": 2, "id": "\(eventStation ? "event" : "plain")", "name": "X",
          "family": "\(eventStation ? "specialEvent" : "domestic")",
          \(eventStation ? "\"eventStation\": true," : "") \(extra)
          "cabrillo": { "contest": "\(cabrillo)", "location": "state" },
          "bands": ["20m"], "modeClasses": ["cw"],
          "sides": [{ "id": "all", "label": "Everyone", "predicate": { "kind": "always" }, "workedPredicate": { "kind": "always" } }],
          "exchange": [{ "id": "rst", "kind": "rst", "sentBy": { "all": {} } }],
          "multipliers": [], "points": [{ "points": 0 }], "dupe": { "scope": "bandMode" }
        }
        """
    }

    private func contest(eventStation: Bool, cabrillo: String = "X") -> ContestDefinition {
        try! JSONDecoder().decode(ContestDefinition.self,
                                  from: Data(Self.contestJSON(eventStation: eventStation, cabrillo: cabrillo).utf8))
    }

    // MARK: The contest's own declarations

    func testAContestWithoutTheNewKeysDecodesToTheDefaults() {
        let plain = contest(eventStation: false)
        XCTAssertFalse(plain.eventStation)
        XCTAssertEqual(plain.entryRow, .none)
        XCTAssertFalse(plain.rowShowsState)
        XCTAssertFalse(plain.rowShowsNotes)
        XCTAssertFalse(plain.rowReportsInSpaceCycle)
    }

    func testAnEventContestDecodesItsFlagFamilyAndRowTraits() throws {
        let json = Self.contestJSON(eventStation: true, extra: "\"entryRow\": { \"state\": true },")
        let event = try JSONDecoder().decode(ContestDefinition.self, from: Data(json.utf8))
        XCTAssertTrue(event.eventStation)
        XCTAssertEqual(event.family, .specialEvent)
        XCTAssertTrue(event.entryRow.state)
        XCTAssertFalse(event.entryRow.notes)
        XCTAssertFalse(event.entryRow.reportsInSpaceCycle)
        XCTAssertTrue(event.rowShowsState)
        XCTAssertFalse(event.rowShowsNotes)
        XCTAssertNoThrow(try event.validate())
    }

    func testTheNewDeclarationsSurviveAnEncodeRoundTrip() throws {
        let json = Self.contestJSON(eventStation: true, extra: "\"entryRow\": { \"state\": true, \"notes\": true, \"reportsInSpaceCycle\": true },")
        let event = try JSONDecoder().decode(ContestDefinition.self, from: Data(json.utf8))
        let again = try JSONDecoder().decode(ContestDefinition.self, from: JSONEncoder().encode(event))
        XCTAssertEqual(again, event)
    }

    /// POTA's row has always had these three; the traits read through.
    func testPotaKeepsItsRowThroughTheSameQuestions() throws {
        let pota = try XCTUnwrap(ContestCatalog.loadBundled(bundle: .main).first { $0.id == "pota" })
        XCTAssertEqual(pota.entryRow, .none, "pota.json is not edited")
        XCTAssertTrue(pota.rowShowsState)
        XCTAssertTrue(pota.rowShowsNotes)
        XCTAssertTrue(pota.rowReportsInSpaceCycle)
        XCTAssertFalse(pota.eventStation)
    }

    private func station(callsign: String, operators: String = "") -> StationProfile {
        var s = StationProfile()
        s.callsign = callsign
        s.operators = operators
        return s
    }

    private func log(callsign: String = "W1AW/5", operators: String = "KE5CW",
                     eventName: String = "", sends: Bool = false) -> ContestLog {
        var log = ContestLog(partyID: "event", station: station(callsign: callsign, operators: operators),
                             myLocation: .outOfState(location: ""))
        log.eventName = eventName
        log.sendsToLogbook = sends
        return log
    }

    // MARK: The operator

    func testOperatorIsTheFirstCallWithoutTheHostMark() {
        XCTAssertEqual(EventStation.operatorCall(station(callsign: "W1AW/5", operators: "KE5CW @W5XYZ")), "KE5CW")
        XCTAssertEqual(EventStation.operatorCall(station(callsign: "W1AW/5", operators: "KE5CW,N5ABC")), "KE5CW")
        XCTAssertEqual(EventStation.operatorCall(station(callsign: "W1AW/5", operators: " ke5cw ")), "KE5CW")
    }

    /// Contest Setup's own caption: "@ marks the host station". A host is
    /// a station, not a person — wherever it sits in the list it is never
    /// the operator, or spots would go out under somebody else's call.
    func testTheHostStationIsNeverTheOperator() {
        XCTAssertEqual(EventStation.operatorCall(station(callsign: "W1AW/5", operators: "@W5XYZ ke5cw")), "KE5CW")
        XCTAssertEqual(EventStation.operatorCall(station(callsign: "W1AW/5", operators: "@ke5cw N5ABC")), "N5ABC")
        XCTAssertEqual(EventStation.operatorCall(station(callsign: "W1AW/5", operators: "KE5CW@W5XYZ")), "KE5CW",
                       "run together, the call before the mark is the person")
        XCTAssertEqual(EventStation.operatorCall(station(callsign: "W1AW/5", operators: "@W5XYZ")), "W1AW/5",
                       "a host alone names nobody")
        XCTAssertFalse(EventStation.hasBothCalls(StationProfile(callsign: "W1AW/5", operators: "@W5XYZ")))
    }

    func testWithNoOperatorTheCallsignStands() {
        XCTAssertEqual(EventStation.operatorCall(station(callsign: "w1aw/5", operators: "  ")), "W1AW/5")
        XCTAssertEqual(EventStation.operatorCall(station(callsign: "w1aw/5", operators: "@")), "W1AW/5")
    }

    func testLoginCallIsTheOperatorOnlyInAnEventLog() {
        let l = log()
        XCTAssertEqual(EventStation.loginCall(log: l, contest: contest(eventStation: true)), "KE5CW")
        XCTAssertEqual(EventStation.loginCall(log: l, contest: contest(eventStation: false)), "W1AW/5")
        XCTAssertEqual(EventStation.loginCall(log: l, contest: nil), "W1AW/5")
    }

    // MARK: Crossing into and out of an event log in Contest Setup

    func testEnteringMovesTheCallsignToOperator() {
        let entered = EventStation.entering(station(callsign: "KE5CW"))
        XCTAssertEqual(entered.callsign, "")
        XCTAssertEqual(entered.operators, "KE5CW")
    }

    func testEnteringLeavesAnEventLogThatAlreadyHasItsOperatorAlone() {
        let already = station(callsign: "W1AW/5", operators: "KE5CW")
        XCTAssertEqual(EventStation.entering(already), already)
    }

    func testLeavingBringsTheOperatorBackAsCallsign() {
        let left = EventStation.leaving(station(callsign: "W1AW/5", operators: "KE5CW"))
        XCTAssertEqual(left.callsign, "KE5CW")
        XCTAssertEqual(left.operators, "")
        let leftBlank = EventStation.leaving(station(callsign: "", operators: "KE5CW"))
        XCTAssertEqual(leftBlank.callsign, "KE5CW")
        XCTAssertEqual(leftBlank.operators, "")
    }

    func testLeavingWithNoOperatorKeepsWhatWasTyped() {
        let typed = station(callsign: "W1AW/5")
        XCTAssertEqual(EventStation.leaving(typed), typed)
    }

    func testEnteringThenLeavingIsTheIdentity() {
        let mine = station(callsign: "KE5CW")
        XCTAssertEqual(EventStation.leaving(EventStation.entering(mine)), mine)
    }

    /// Plenty of profiles list the operator in Operators as well. The
    /// callsign is then the person's own, not an event's: it is cleared for
    /// the event's call exactly as if Operators had been empty.
    func testEnteringClearsACallsignThatIsTheOperatorsOwn() {
        let entered = EventStation.entering(station(callsign: "KE5CW", operators: "ke5cw"))
        XCTAssertEqual(entered.callsign, "")
        XCTAssertEqual(entered.operators, "ke5cw")
    }

    /// Picking the event log to look, then the party again, must change
    /// nothing — Setup hands back the station it had before the crossing.
    /// Without that, a multi-op party log (W5XYZ, operators KE5CW N5ABC)
    /// came back as callsign KE5CW with no operators.
    func testLookingAtAnEventLogAndGoingBackChangesNothing() {
        let stations = [
            station(callsign: "W5XYZ", operators: "KE5CW N5ABC"),
            station(callsign: "KE5CW", operators: "KE5CW"),
            station(callsign: "KE5CW"),
        ]
        for before in stations {
            let entered = EventStation.entering(before)
            XCTAssertEqual(EventStation.leaving(entered, restoring: before), before)
        }
    }

    /// The two calls come back as they were; anything else typed while the
    /// event log was showing — the grid, a county — is kept.
    func testGoingBackRestoresTheCallsAndKeepsOtherEdits() {
        let before = station(callsign: "KE5CW")
        var edited = EventStation.entering(before)
        edited.callsign = "W1AW/5"
        edited.operators = "N5ABC"
        edited.gridLocator = "DM95"
        let back = EventStation.leaving(edited, restoring: before)
        XCTAssertEqual(back.callsign, "KE5CW")
        XCTAssertEqual(back.operators, "")
        XCTAssertEqual(back.gridLocator, "DM95")
    }

    // MARK: What Setup may remember

    func testRememberedProfileKeepsThePreviousIdentityAndTakesTheFacts() {
        var previous = station(callsign: "KE5CW")
        previous.gridLocator = "DM95"
        var event = previous
        event.callsign = "W1AW/5"; event.operators = "KE5CW"
        event.county = "POTTER"; event.cqZone = "4"; event.ituZone = "7"; event.gridLocator = "DM95AA"
        let kept = EventStation.profileToRemember(event, previous: previous)
        XCTAssertEqual(kept.callsign, "KE5CW")
        XCTAssertEqual(kept.operators, "")
        XCTAssertEqual([kept.county, kept.cqZone, kept.ituZone, kept.gridLocator], ["POTTER", "4", "7", "DM95AA"])
    }

    func testRememberedProfileKeepsAMultiOpListThatWasThereBefore() {
        let previous = station(callsign: "KE5CW", operators: "KE5CW N0AX")
        let kept = EventStation.profileToRemember(station(callsign: "W1AW/5", operators: "KE5CW"), previous: previous)
        XCTAssertEqual(kept.callsign, "KE5CW")
        XCTAssertEqual(kept.operators, "KE5CW N0AX")
    }

    /// The first log ever made is an event log: nothing was remembered, so
    /// the operator is who the next log should open as — never the event.
    func testRememberedProfileWithNoPreviousUsesTheOperator() {
        let kept = EventStation.profileToRemember(station(callsign: "W1AW/5", operators: "KE5CW"), previous: nil)
        XCTAssertEqual(kept.callsign, "KE5CW")
        XCTAssertEqual(kept.operators, "")
    }

    // MARK: What Contest Setup needs before it saves

    /// An event log is two calls or it is not an event log: without the
    /// operator the ADIF would credit the event call as the person.
    func testAnEventLogNeedsBothCalls() {
        XCTAssertTrue(EventStation.hasBothCalls(StationProfile(callsign: "W1AW/5", operators: "KE5CW")))
        XCTAssertFalse(EventStation.hasBothCalls(StationProfile(callsign: "W1AW/5", operators: "  ")))
        XCTAssertFalse(EventStation.hasBothCalls(StationProfile(callsign: " ", operators: "KE5CW")))
        XCTAssertFalse(EventStation.hasBothCalls(StationProfile(callsign: "W1AW/5", operators: "@")),
                       "a host mark alone names nobody")
    }

    // MARK: RUMlogNG

    func testBroadcastsUnlessAnEventLogWithTheSwitchOff() {
        XCTAssertFalse(EventStation.broadcasts(log: log(sends: false), contest: contest(eventStation: true)))
        XCTAssertTrue(EventStation.broadcasts(log: log(sends: true), contest: contest(eventStation: true)))
        XCTAssertTrue(EventStation.broadcasts(log: log(sends: false), contest: contest(eventStation: false)))
        XCTAssertTrue(EventStation.broadcasts(log: log(sends: false), contest: nil))
    }

    // MARK: Cluster tag and file names

    func testClusterTag() {
        XCTAssertEqual(EventStation.clusterTag(log: log(eventName: " WAS-250 "), contest: contest(eventStation: true)), "WAS-250")
        XCTAssertNil(EventStation.clusterTag(log: log(eventName: "  "), contest: contest(eventStation: true)))
        XCTAssertEqual(EventStation.clusterTag(log: log(eventName: "WAS-250"), contest: contest(eventStation: false, cabrillo: "POTA")), "POTA")
    }

    func testFileNameSafe() {
        XCTAssertEqual(EventStation.fileNameSafe("W1AW/5"), "W1AW-5")
        XCTAssertEqual(EventStation.fileNameSafe("WAS 250/TX"), "WAS 250-TX")
        XCTAssertEqual(EventStation.fileNameSafe("KE5CW"), "KE5CW")
    }

    // MARK: The spot an event log composes

    /// End to end through the pure pieces the window wires together: the
    /// spotted call is the event's, the poster is the operator, and the
    /// cluster remark is the event's name on one sanitised line.
    func testAnEventSelfSpotIsTheEventCallFromTheOperator() {
        let contest = contest(eventStation: true, cabrillo: "SPECIAL-EVENT")
        var log = ContestLog(partyID: "event", station: StationProfile(callsign: "W1AW/5", operators: "KE5CW"))
        log.eventName = "WAS 250/TX"
        let scope = SpotScope(clusterTag: EventStation.clusterTag(log: log, contest: contest))
        let draft = SpotDraft(station: log.station.callsign, frequencyKHz: 14250, county: nil, comment: "",
                              poster: EventStation.loginCall(log: log, contest: contest), park: "US-1234",
                              mode: "SSB", networks: [.cluster, .pota])
        XCTAssertEqual(draft.preview(for: .cluster, scope: scope), "DX 14250 W1AW/5 WAS 250/TX")
        XCTAssertEqual(draft.potaFields.activator, "W1AW/5")
        XCTAssertEqual(draft.potaFields.spotter, "KE5CW")
        XCTAssertNil(scope.party, "no party: the hub is never on offer")
        XCTAssertEqual(draft.problem(for: .hub, scope: scope), SpotNetworkAvailability.hubPartiesOnly)
    }

    /// An event name pasted with a line break cannot end the cluster command
    /// early; with no name there is no remark at all — "SPECIAL-EVENT" would
    /// tell a cluster reader nothing.
    func testAnEventSpotRemarkIsOneLineAndEmptyWithoutAName() {
        let contest = contest(eventStation: true, cabrillo: "SPECIAL-EVENT")
        var log = ContestLog(partyID: "event", station: StationProfile(callsign: "W1AW/5", operators: "KE5CW"))
        let draft = SpotDraft(station: "W1AW/5", frequencyKHz: 7180, county: nil, comment: "",
                              poster: "KE5CW", park: "", mode: "SSB", networks: [.cluster])
        XCTAssertEqual(draft.preview(for: .cluster,
                                     scope: SpotScope(clusterTag: EventStation.clusterTag(log: log, contest: contest))),
                       "DX 7180 W1AW/5")
        log.eventName = "WAS-250\nDX 14000 EVIL"
        XCTAssertEqual(draft.preview(for: .cluster,
                                     scope: SpotScope(clusterTag: EventStation.clusterTag(log: log, contest: contest))),
                       "DX 7180 W1AW/5 WAS-250 DX 14000 EVIL")
    }

    // MARK: Persistence

    func testEventLogRoundTripsItsNameAndSwitch() throws {
        var original = log(eventName: "WAS-250", sends: true)
        original.station.county = "POTTER"; original.station.cqZone = "4"; original.station.ituZone = "7"
        let decoded = try JSONDecoder().decode(ContestLog.self, from: JSONEncoder().encode(original))
        XCTAssertEqual(decoded.eventName, "WAS-250")
        XCTAssertTrue(decoded.sendsToLogbook)
        XCTAssertEqual([decoded.station.county, decoded.station.cqZone, decoded.station.ituZone], ["POTTER", "4", "7"])
    }

    /// A log that never used the new fields is written exactly as before —
    /// no key an older build has not seen.
    func testAPlainLogWritesNoNewKeys() throws {
        let plain = ContestLog(partyID: "ksqp", station: station(callsign: "KE5CW"),
                               myLocation: .outOfState(location: "TX"))
        let json = String(decoding: try JSONEncoder().encode(plain), as: UTF8.self)
        for key in ["eventName", "sendsToLogbook", "county", "cqZone", "ituZone"] {
            XCTAssertFalse(json.contains("\"\(key)\""), "\(key) must not be written when unset")
        }
    }

    func testALogFromBeforeTheseFieldsDecodesWithTheirDefaults() throws {
        let plain = ContestLog(partyID: "ksqp", station: station(callsign: "KE5CW"),
                               myLocation: .outOfState(location: "TX"))
        let decoded = try JSONDecoder().decode(ContestLog.self, from: JSONEncoder().encode(plain))
        XCTAssertEqual(decoded.eventName, "")
        XCTAssertFalse(decoded.sendsToLogbook)
        XCTAssertEqual(decoded.station.county, "")
    }
}
