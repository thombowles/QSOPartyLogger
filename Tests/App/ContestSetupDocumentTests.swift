import XCTest
@testable import QSOPartyLogger

/// Contest Setup's Save, for a contest that is its own exchange spec: what
/// `ContestSetup` hands `LogDocument.updateStation` reaches the log, moves
/// the score, undoes exactly, and takes the F-key messages with it only
/// while they are untouched.
///
/// The standalone contests are `ContestSetupTests`' — built in the test and
/// handed to the document through `standaloneContest`, never read from the
/// bundle. POTA and a party are the bundled ones: what is pinned for them is
/// that nothing here changed what their Setup stores.
final class ContestSetupDocumentTests: XCTestCase {

    // MARK: Helpers

    /// A new document that knows `contests` as standalone ones. The saved
    /// station profile `updateStation` writes is put back afterwards, so no
    /// other suite opens a new log on this one's station.
    @MainActor
    func document(_ contests: ContestDefinition...) -> LogDocument {
        let remembered = AppSettings.shared.lastStationProfile
        addTeardownBlock { @MainActor in AppSettings.shared.lastStationProfile = remembered }
        let doc = LogDocument()
        doc.log.station = StationProfile()
        doc.standaloneContest = { id in contests.first { $0.id == id } }
        return doc
    }

    func station(_ call: String = "KE5CW", power: StationProfile.CategoryPower = .low) -> StationProfile {
        var station = StationProfile()
        station.callsign = call
        station.categoryPower = power
        return station
    }

    @MainActor
    func setup(_ contest: ContestDefinition, in doc: LogDocument, station: StationProfile) -> ContestSetup {
        ContestSetup(contest: contest, standalone: true, log: doc.log, station: station)
    }

    /// `SetupSheet.save()`'s call, argument for argument: the station with
    /// what was sent remembered, no party location where the contest owns
    /// its exchange, and the side and sent map only then.
    @MainActor
    func save(_ setup: ContestSetup, station: StationProfile, partyID: String,
              location: MyLocation = .outOfState(location: "TX"),
              into doc: LogDocument, undoManager: UndoManager? = nil) {
        doc.updateStation(
            setup.remembering(in: station),
            location: setup.ownsExchange ? .outOfState(location: "") : location,
            partyID: partyID,
            exchangeName: "", exchangeMember: "",
            entryClassID: setup.entryClassID, myPotaRefs: [],
            eventName: "", sendsToLogbook: false,
            sideID: setup.ownsExchange ? setup.sideID : nil,
            sentExchange: setup.ownsExchange ? setup.storedSentExchange() : nil,
            selectedObjectives: setup.storedObjectives,
            declaredBonuses: setup.storedBonuses,
            bonusStations: setup.storedBonusStations,
            undoManager: undoManager)
    }

    func row(_ call: String, rcvd: [String: String], sent: [String: String], minute: Int) -> QSO {
        QSO(timestampUTC: Date(timeIntervalSince1970: 1_795_824_000 + Double(minute) * 60), call: call, band: .m20,
            modeClass: .cw, rawMode: "CW", sent: sent, rcvd: rcvd)
    }

    // MARK: The new-log flow

    /// A new log is a draft on the default party; picking a standalone
    /// contest in Setup and answering what its side sends makes it that
    /// contest's log, ready to send a complete exchange.
    @MainActor
    func testANewLogSetUpForAStandaloneContestIsReadyToSend() throws {
        let c = try ContestSetupTests.sweepstakes()
        let doc = document(c)
        XCTAssertFalse(doc.log.setupCompleted, "a new log opens in Contest Setup")
        XCTAssertEqual(doc.log.partyID, "ksqp")

        let me = station(power: .low)
        var s = setup(c, in: doc, station: me)
        XCTAssertTrue(s.ownsExchange)
        XCTAssertFalse(s.canSave(log: doc.log, station: me), "Save waits for the check and the section")
        s.setSent("check", "71")
        s.setSent("section", "ntx")
        XCTAssertTrue(s.canSave(log: doc.log, station: me))
        save(s, station: me, partyID: c.id, into: doc)

        XCTAssertTrue(doc.log.setupCompleted)
        XCTAssertEqual(doc.log.partyID, c.id)
        XCTAssertEqual(doc.log.sideID, "all", "the contest's one side, not the party pair's `outside`")
        XCTAssertEqual(doc.log.sentExchange, ["check": ["71"], "section": ["NTX"]])
        XCTAssertEqual(doc.log.station.exchangeDefaults, ["check": "71", "section": "NTX"])

        let form = ContestEntryForm(contest: c, sideID: doc.log.sideID)
        XCTAssertEqual(form.missingSent(log: doc.log), [])
        XCTAssertEqual(form.sent(log: doc.log, rst: "599", serial: 1),
                       ["serial": "1", "prec": "A", "check": "71", "section": "NTX"])
        XCTAssertEqual(form.exchangeMacro(log: doc.log), "A KE5CW 71 NTX")

        // Opened again, Setup shows what was saved.
        let again = setup(c, in: doc, station: doc.log.station)
        XCTAssertEqual(again.sentText("check"), "71")
        XCTAssertEqual(again.sentText("section"), "NTX")
        XCTAssertTrue(again.canSave(log: doc.log, station: doc.log.station))
    }

    // MARK: Side and sent exchange

    @MainActor
    func testEachSideStoresItsOwnSideAndWhatItSends() throws {
        let c = try ContestSetupTests.dxContest()

        let home = document(c)
        var na = setup(c, in: home, station: station("KE5CW"))
        na.setSent("qth", "tx")
        save(na, station: station("KE5CW"), partyID: c.id, into: home)
        XCTAssertEqual(home.log.sideID, "na")
        XCTAssertEqual(home.log.sentExchange, ["qth": ["TX"]])
        XCTAssertEqual(ContestEntryForm(contest: c, sideID: "na").sent(log: home.log, rst: "599", serial: nil),
                       ["rst": "599", "qth": "TX"])

        let away = document(c)
        var dx = setup(c, in: away, station: station("DL1QPL"))
        dx.setSent("power", "kw")
        save(dx, station: station("DL1QPL"), partyID: c.id, into: away)
        XCTAssertEqual(away.log.sideID, "dx")
        XCTAssertEqual(away.log.sentExchange, ["power": ["KW"]])
    }

    @MainActor
    func testChangingSideReplacesWhatIsSent() throws {
        let c = try ContestSetupTests.dxContest()
        let doc = document(c)
        var s = setup(c, in: doc, station: station())
        s.setSent("qth", "TX")
        save(s, station: station(), partyID: c.id, into: doc)

        var moved = setup(c, in: doc, station: doc.log.station)
        XCTAssertTrue(moved.sideChosen, "a saved side is the operator's")
        moved.chooseSide("dx", station: doc.log.station)
        moved.setSent("power", "100")
        save(moved, station: doc.log.station, partyID: c.id, into: doc)
        XCTAssertEqual(doc.log.sideID, "dx")
        XCTAssertEqual(doc.log.sentExchange, ["power": ["100"]], "the state W/VE sends does not ride along")
    }

    @MainActor
    func testUndoPutsTheSideAndTheSentExchangeBackExactly() throws {
        let c = try ContestSetupTests.fieldDay()
        let doc = document(c)
        // A party log first, set up without undo: one undo group below.
        doc.updateStation(station(), location: .outOfState(location: "TX"), partyID: "ksqp", undoManager: nil)
        let before = doc.log

        let undo = UndoManager()
        var s = setup(c, in: doc, station: station())
        s.setSent("class", "1H")
        s.setSent("section", "NTX")
        s.entryClassID = "QRP"
        s.setObjective("away", claimed: true)
        s.setBonus("emergency", count: 2)
        save(s, station: station(), partyID: c.id, into: doc, undoManager: undo)
        XCTAssertEqual(doc.log.sideID, "all", "precondition")
        XCTAssertEqual(doc.log.sentExchange, ["class": ["1H"], "section": ["NTX"]], "precondition")

        undo.undo()
        XCTAssertEqual(doc.log.partyID, "ksqp")
        XCTAssertEqual(doc.log.sideID, before.sideID)
        XCTAssertEqual(doc.log.sentExchange, before.sentExchange)
        XCTAssertEqual(doc.log.station, before.station, "nothing remembered is left behind")
        XCTAssertEqual(doc.log.entryClassID, before.entryClassID)
        XCTAssertEqual(doc.log.selectedObjectives, [])
        XCTAssertEqual(doc.log.declaredBonuses, [:])
        XCTAssertEqual(doc.log.messages, before.messages)

        undo.redo()
        XCTAssertEqual(doc.log.sideID, "all")
        XCTAssertEqual(doc.log.sentExchange, ["class": ["1H"], "section": ["NTX"]])
        XCTAssertEqual(doc.log.selectedObjectives, ["away"])
        XCTAssertEqual(doc.log.declaredBonuses, ["emergency": 2])
    }

    // MARK: Bonus stations

    /// The list goes into the log, comes back on undo, and does not follow
    /// the log to another contest.
    @MainActor
    func testTheEditedBonusStationsAreTheLogs() throws {
        let doc = document()
        let undo = UndoManager()
        undo.groupsByEvent = false
        func setup(_ id: String) throws -> ContestSetup {
            ContestSetup(contest: try XCTUnwrap(ContestCatalog.contest(id: id)), standalone: false, log: doc.log, station: station())
        }
        func save(_ s: ContestSetup, _ id: String) {
            undo.beginUndoGrouping()
            self.save(s, station: station(), partyID: id, into: doc, undoManager: undo)
            undo.endUndoGrouping()
        }
        save(try setup("ksqp"), "ksqp")
        XCTAssertNil(doc.log.bonusStations, "nothing edited, so the contest's list as it stands")

        var edited = try setup("ksqp")
        edited.setBonusStation(edited.addBonusStation(), call: "w0bh")
        save(edited, "ksqp")
        XCTAssertEqual(doc.log.bonusStations?.map(\.call), ["KS0KS", "W0BH"])
        undo.undo()
        XCTAssertNil(doc.log.bonusStations)
        undo.redo()
        XCTAssertEqual(doc.log.bonusStations?.map(\.call), ["KS0KS", "W0BH"])

        save(try setup("azqp"), "azqp")
        XCTAssertNil(doc.log.bonusStations, "Kansas's list is not Arizona's")
        undo.undo()
        XCTAssertEqual(doc.log.bonusStations?.map(\.call), ["KS0KS", "W0BH"])
    }

    /// A caller with nothing to say about the list leaves it alone, unless
    /// the contest changes under it.
    @MainActor
    func testASetupThatSaysNothingLeavesTheListAlone() throws {
        let doc = document()
        doc.log.bonusStations = [.init(call: "W0BH", points: 150, scope: .once)]
        doc.updateStation(station(), location: .outOfState(location: "TX"), partyID: doc.log.partyID, undoManager: nil)
        XCTAssertEqual(doc.log.bonusStations?.count, 1)
        doc.updateStation(station(), location: .outOfState(location: "TX"), partyID: "azqp", undoManager: nil)
        XCTAssertNil(doc.log.bonusStations)
    }

    @MainActor
    func testJoiningATeamTakesItsBonusStations() throws {
        var theirs = ContestLog(partyID: "ksqp")
        theirs.station.callsign = "W5XYZ"
        theirs.bonusStations = [.init(call: "W0BH", points: 150, scope: .once)]
        let doc = document()
        doc.adopt(TeamSetup(theirs), undoManager: nil)
        XCTAssertEqual(doc.log.bonusStations, theirs.bonusStations)
    }

    // MARK: The Cabrillo header's section

    /// ARRL DX's shape: the header names a section, a W/VE entrant sends a
    /// state or province. What Setup asked for is what the header says —
    /// and it is the header's alone, never part of what a contact sent.
    @MainActor
    func testAWVEEntrantsHeaderCarriesTheSectionAndADXEntrantsSaysDX() throws {
        let c = try ContestSetupTests.sectionHeaderDX()
        func header(_ doc: LogDocument) -> [String] {
            CabrilloExporter.export(log: doc.log, contest: c, score: ScoreEngine.score(log: doc.log, contest: c))
                .components(separatedBy: "\n").filter { $0.hasPrefix("LOCATION:") }
        }

        let home = document(c)
        var na = setup(c, in: home, station: station("KE5CW"))
        na.setSent("location", "tx")
        na.setSent("section", "ntx")
        save(na, station: station("KE5CW"), partyID: c.id, into: home)
        XCTAssertEqual(home.log.sentExchange, ["location": ["TX"], "section": ["NTX"]])
        XCTAssertEqual(header(home), ["LOCATION: NTX"])
        XCTAssertEqual(ContestEntryForm(contest: c, sideID: "na").sent(log: home.log, rst: "599", serial: nil),
                       ["rst": "599", "location": "TX"], "the section is not sent, so no contact is stamped with it")
        XCTAssertEqual(ContestEntryForm(contest: c, sideID: "na").exchangeMacro(log: home.log), "TX")

        // A DX entrant whose profile remembers a section from another
        // contest: the header still says DX.
        let away = document(c)
        var visitor = station("DL/KE5CW")
        visitor.exchangeDefaults = ["section": "NTX"]
        var dx = setup(c, in: away, station: visitor)
        XCTAssertEqual(dx.sideID, "dx", "precondition")
        dx.setSent("power", "100")
        save(dx, station: visitor, partyID: c.id, into: away)
        XCTAssertEqual(away.log.station.exchangeDefaults["section"], "NTX", "precondition: the fallback the exporter would read")
        XCTAssertEqual(header(away), ["LOCATION: DX"])
        XCTAssertEqual(ContestEntryForm(contest: c, sideID: "dx").sent(log: away.log, rst: "599", serial: nil),
                       ["rst": "599", "power": "100"])
    }

    // MARK: Entry class, objectives, declared bonuses

    @MainActor
    func testTheEntryClassObjectivesAndBonusesReachTheLogAndMoveTheScore() throws {
        let c = try ContestSetupTests.fieldDay()
        let doc = document(c)
        var s = setup(c, in: doc, station: station())
        s.setSent("class", "1H")
        s.setSent("section", "NTX")
        save(s, station: station(), partyID: c.id, into: doc)
        let sent = ContestEntryForm(contest: c, sideID: "all").sent(log: doc.log, rst: "599", serial: nil)
        doc.append(qsos: [row("W1AW", rcvd: ["class": "3A", "section": "CT"], sent: sent, minute: 1),
                          row("K5ABC", rcvd: ["class": "1D", "section": "STX"], sent: sent, minute: 2)], undoManager: nil)

        let plain = ScoreEngine.score(log: doc.log, contest: c)
        XCTAssertEqual(doc.log.entryClassID, "HIGH", "never chosen: the first listed class")
        XCTAssertEqual(plain.categoryFactor, .one)
        XCTAssertEqual(plain.bonusPoints, 0)

        var claimed = setup(c, in: doc, station: doc.log.station)
        claimed.entryClassID = "QRP"
        claimed.setObjective("outdoors", claimed: true)
        claimed.setObjective("away", claimed: true)
        claimed.setBonus("emergency", count: 3)
        claimed.setBonus("media", count: 1)
        save(claimed, station: doc.log.station, partyID: c.id, into: doc)
        XCTAssertEqual(doc.log.entryClassID, "QRP")
        XCTAssertEqual(doc.log.selectedObjectives, ["outdoors", "away"])
        XCTAssertEqual(doc.log.declaredBonuses, ["emergency": 3, "media": 1])

        let scored = ScoreEngine.score(log: doc.log, contest: c)
        XCTAssertEqual(scored.categoryFactor, ScoreFactor(5 * (1 + 1 + 2)), "the class's ×5, and 1 + the objectives")
        XCTAssertEqual(scored.bonusPoints, 3 * 100 + 100)
        XCTAssertEqual(scored.qsoPoints, plain.qsoPoints)
        XCTAssertGreaterThan(scored.total, plain.total)

        // Unclaiming is stored too.
        var dropped = setup(c, in: doc, station: doc.log.station)
        dropped.setObjective("away", claimed: false)
        dropped.setBonus("media", count: 0)
        save(dropped, station: doc.log.station, partyID: c.id, into: doc)
        XCTAssertEqual(doc.log.selectedObjectives, ["outdoors"])
        XCTAssertEqual(doc.log.declaredBonuses, ["emergency": 3])
    }

    // MARK: Messages

    /// W/VE send a report, a name and a state; DX sends a report and a
    /// number. Three different sets of defaults — each side's, and the
    /// side-less ones — and none of them the standard set, so each test
    /// below can only pass for the reason it names.
    func threeWay() throws -> ContestDefinition {
        let c = try ContestSetupTests.contest(sides: ContestSetupTests.twoSides, exchange: [
            ExchangeElement(id: "rst", kind: .rst, sentBy: ["na": .init(), "dx": .init()]),
            ExchangeElement(id: "serial", kind: .serial, sentBy: ["dx": .init()]),
            ExchangeElement(id: "name", kind: .name, sentBy: ["na": .init()], fixed: true),
            ExchangeElement(id: "qth", kind: .token, label: "State/Prov",
                            sentBy: ["na": .init(sets: ["usStates", "provinces"])], fixed: true),
        ])
        let na = MessageSets.defaults(for: c, sideID: "na"), dx = MessageSets.defaults(for: c, sideID: "dx")
        let sideLess = MessageSets.defaults(for: c)
        XCTAssertEqual(na.run[1], "{CALL} {RST} {NAME} {EXCH}", "precondition")
        XCTAssertEqual(dx.run[1], "{CALL} {RST} {SERIAL}", "precondition")
        XCTAssertEqual(Set([na.run[1], dx.run[1], sideLess.run[1], MessageSets.standard.run[1]]).count, 4,
                       "precondition: four different exchange messages")
        return c
    }

    /// A new document set up on the W/VE side of `threeWay`.
    @MainActor
    func homeLog(_ c: ContestDefinition) -> LogDocument {
        let doc = document(c)
        var s = setup(c, in: doc, station: station("KE5CW"))
        s.setSent("name", "tom")
        s.setSent("qth", "tx")
        save(s, station: station("KE5CW"), partyID: c.id, into: doc)
        XCTAssertEqual(doc.log.sideID, "na", "precondition")
        XCTAssertEqual(doc.log.sentExchange, ["name": ["TOM"], "qth": ["TX"]], "precondition")
        return doc
    }

    /// Setup again, moved to the DX side.
    @MainActor
    func moveToDX(_ doc: LogDocument, _ c: ContestDefinition, undoManager: UndoManager? = nil) {
        var moved = setup(c, in: doc, station: doc.log.station)
        moved.chooseSide("dx", station: doc.log.station)
        save(moved, station: doc.log.station, partyID: c.id, into: doc, undoManager: undoManager)
        XCTAssertEqual(doc.log.sideID, "dx", "precondition")
    }

    @MainActor
    func testUntouchedMessagesTakeTheChosenSidesDefaults() throws {
        let c = try threeWay()
        let fresh = document(c)
        XCTAssertEqual(fresh.log.messages, MessageSets.standard, "precondition: what a new log starts with")
        let doc = homeLog(c)
        XCTAssertEqual(doc.log.messages, MessageSets.defaults(for: c, sideID: "na"))
        XCTAssertEqual(doc.log.messages.searchPounce[1], "{RST} {NAME} {EXCH}")
    }

    @MainActor
    func testUntouchedMessagesFollowTheSideWhenSetupChangesIt() throws {
        let c = try threeWay()
        let doc = homeLog(c)
        moveToDX(doc, c)
        XCTAssertEqual(doc.log.messages, MessageSets.defaults(for: c, sideID: "dx"),
                       "still the old side's defaults, so they become the new side's")
        XCTAssertEqual(doc.log.messages.run[1], "{CALL} {RST} {SERIAL}")
        XCTAssertEqual(doc.log.messages.searchPounce[6], "R {RST} {SERIAL}")
    }

    @MainActor
    func testTheSideLessDefaultsCountAsUntouchedToo() throws {
        let c = try threeWay()
        let doc = homeLog(c)
        // A log written before the side decided the defaults.
        doc.log.messages = MessageSets.defaults(for: c)
        moveToDX(doc, c)
        XCTAssertEqual(doc.log.messages, MessageSets.defaults(for: c, sideID: "dx"))
    }

    @MainActor
    func testEditedMessagesSurviveASideChange() throws {
        let c = try threeWay()
        let doc = homeLog(c)
        var mine = doc.log.messages
        mine.run[0] = "CQ TEN {MYCALL} {MYCALL}"
        doc.log.messages = mine
        moveToDX(doc, c)
        XCTAssertEqual(doc.log.messages, mine, "an edited set is the operator's, whichever side they move to")
    }

    /// A Setup that leaves the side alone leaves the messages alone, edited
    /// or not.
    @MainActor
    func testSavingSetupOnTheSameSideChangesNoMessages() throws {
        let c = try threeWay()
        let doc = homeLog(c)
        let untouched = doc.log.messages
        var again = setup(c, in: doc, station: doc.log.station)
        again.setSent("qth", "OK")
        save(again, station: doc.log.station, partyID: c.id, into: doc)
        XCTAssertEqual(doc.log.sentExchange["qth"], ["OK"], "precondition")
        XCTAssertEqual(doc.log.messages, untouched)
    }

    @MainActor
    func testUndoingASideChangeRestoresTheMessages() throws {
        let c = try threeWay()
        let doc = homeLog(c)
        let before = doc.log

        let undo = UndoManager()
        moveToDX(doc, c, undoManager: undo)
        XCTAssertEqual(doc.log.messages.run[1], "{CALL} {RST} {SERIAL}", "precondition")
        XCTAssertEqual(doc.log.sentExchange, [:], "precondition: DX has nothing to set up")

        undo.undo()
        XCTAssertEqual(doc.log.sideID, "na")
        XCTAssertEqual(doc.log.sentExchange, before.sentExchange)
        XCTAssertEqual(doc.log.messages, before.messages)
    }

    /// The open path's upgrade and Setup read one rule.
    func testDefaultMessagesAreTheSidesOnlyForAStandaloneContest() throws {
        let c = try ContestSetupTests.tenMeter()
        let known: (String) -> ContestDefinition? = { $0 == c.id ? c : nil }
        XCTAssertEqual(LogDocument.defaultMessages(contestID: c.id, sideID: "dx", standalone: known),
                       MessageSets.defaults(for: c, sideID: "dx"))
        XCTAssertEqual(LogDocument.defaultMessages(contestID: c.id, sideID: "na", standalone: known),
                       MessageSets.defaults(for: c, sideID: "na"))
        // A party's are the party's, whatever side its log is on.
        for side in ["inside", "outside"] {
            XCTAssertEqual(LogDocument.defaultMessages(contestID: "cqp", sideID: side),
                           MessageSets.defaults(for: PartyCatalog.party(id: "cqp")))
        }
        // POTA's one side sends a report and nothing else: unchanged.
        XCTAssertEqual(LogDocument.defaultMessages(contestID: "pota", sideID: "outside"),
                       MessageSets.defaults(for: ContestCatalog.contest(id: "pota")))
        XCTAssertEqual(LogDocument.defaultMessages(contestID: "no-such-contest", sideID: "outside"), MessageSets.standard)
        XCTAssertNil(LogDocument.catalogStandaloneContest(id: "ksqp"), "a party is never standalone")
        XCTAssertNotNil(LogDocument.catalogStandaloneContest(id: "pota"))
    }

    // MARK: POTA and a party are stored exactly as before

    /// Saving through `ContestSetup` and saving the way Setup always did
    /// leave the same log, for a contest that does not own its exchange.
    @MainActor
    func testAPartyAndPotaAreStoredExactlyAsBefore() throws {
        for id in ["ksqp", "cqp", "skeeter", "pota", "specialevent"] {
            let contest = try XCTUnwrap(ContestCatalog.contest(id: id), id)
            let standalone = PartyCatalog.party(id: id) == nil
            var me = station()
            me.operators = "KE5CW"

            let before = document()
            let s = ContestSetup(contest: contest, standalone: standalone, log: before.log, station: me)
            XCTAssertFalse(s.ownsExchange, id)
            before.updateStation(
                me, location: .outOfState(location: "TX"), partyID: id,
                exchangeName: "", exchangeMember: "", entryClassID: s.entryClassID, myPotaRefs: [],
                eventName: "", sendsToLogbook: false, undoManager: nil)

            let after = document()
            save(s, station: me, partyID: id, into: after)
            XCTAssertEqual(after.log, before.log, id)
            XCTAssertEqual(after.log.sideID, "outside", id)
            XCTAssertEqual(after.log.sentExchange, ["location": ["TX"]], id)
            XCTAssertEqual(after.log.station.exchangeDefaults, [:], id)
            XCTAssertEqual(after.log.messages, MessageSets.defaults(for: contest), id)
        }
    }
}
