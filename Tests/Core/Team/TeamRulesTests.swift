import XCTest
@testable import QSOPartyLogger

final class TeamRulesTests: XCTestCase {
    private let start = Date(timeIntervalSince1970: 1_790_000_000)

    private func hello(contest: String = "ksqp", call: String = "W5XYZ", version: Int = 1,
                       from: Date? = nil, to: Date? = nil) -> TeamHello {
        TeamHello(version: version, appVersion: "1.15", stationID: "B", stationName: "RUN-2", contestID: contest,
                  contestName: contest.uppercased(), callsign: call, firstContact: from, lastContact: to)
    }

    func testOneEntryIsOneLog() {
        XCTAssertNil(TeamCompatibility.refusal(mine: hello(), theirs: hello(call: "w5xyz ")))
    }

    func testAnotherContestCallVersionOrYearIsRefused() {
        XCTAssertNotNil(TeamCompatibility.refusal(mine: hello(), theirs: hello(contest: "tqp")))
        XCTAssertNotNil(TeamCompatibility.refusal(mine: hello(), theirs: hello(call: "W0BH")))
        XCTAssertNotNil(TeamCompatibility.refusal(mine: hello(), theirs: hello(call: "")))
        XCTAssertNotNil(TeamCompatibility.refusal(mine: hello(), theirs: hello(version: 2)))
        let lastYear = start.addingTimeInterval(-365 * 86_400)
        XCTAssertNotNil(TeamCompatibility.refusal(
            mine: hello(from: start, to: start), theirs: hello(from: lastYear, to: lastYear)))
    }

    func testAnOldLogWaitsToBeAsked() {
        XCTAssertTrue(TeamResume.isAutomatic(lastContact: nil, now: start))
        XCTAssertTrue(TeamResume.isAutomatic(lastContact: start.addingTimeInterval(-86_400), now: start))
        XCTAssertFalse(TeamResume.isAutomatic(lastContact: start.addingTimeInterval(-5 * 86_400), now: start))
    }

    // MARK: Addresses

    func testAnAddressIsAHostAndPerhapsAPort() {
        XCTAssertEqual(TeamAddress("100.101.102.103"), TeamAddress(host: "100.101.102.103"))
        XCTAssertEqual(TeamAddress(" shack-mac:52771 "), TeamAddress(host: "shack-mac", port: 52_771))
        XCTAssertEqual(TeamAddress("fd7a:115c:a1e0::1")?.host, "fd7a:115c:a1e0::1")
        for bad in ["", "shack:mac", ":52770", "shack:0", "shack:99999"] { XCTAssertNil(TeamAddress(bad), bad) }
        XCTAssertEqual(TeamAddress(host: "a").text, "a")
        XCTAssertEqual(TeamAddress(host: "a", port: 9).text, "a:9")
        XCTAssertEqual(TeamAddress.list("a, b;c  d:9"), ["a", "b", "c", "d:9"])
    }

    func testSeveralAddressesAreEditedOneRowAtATime() {
        XCTAssertEqual(TeamAddress.list("", replacing: 0, with: "10.0.0.1"), "10.0.0.1")
        XCTAssertEqual(TeamAddress.list("10.0.0.1", replacing: 1, with: "tent, 10.0.0.3:9"), "10.0.0.1 tent 10.0.0.3:9")
        XCTAssertEqual(TeamAddress.list("a b c", replacing: 1, with: "d"), "a d c")
        XCTAssertEqual(TeamAddress.list("a b c", replacing: 1, with: " "), "a c")
        XCTAssertEqual(TeamAddress.list("a b", replacing: .max, with: "B"), "a b", "there already")
        XCTAssertEqual(TeamAddress.list("a, b", replacing: 9, with: ""), "a b")
    }

    func testAnEmptyLogTakesTheSetupOnlyWhenThereIsOneToTake() {
        func setup(_ call: String, _ contest: String = "ksqp") -> TeamSetup {
            var log = ContestLog(partyID: contest)
            log.station.callsign = call
            return TeamSetup(log)
        }
        XCTAssertNil(TeamSetup.agreed([]))
        XCTAssertEqual(TeamSetup.agreed([setup("W5XYZ"), setup("W5XYZ")])?.station.callsign, "W5XYZ")
        XCTAssertNil(TeamSetup.agreed([setup("W5XYZ"), setup("W0BH")]))
        XCTAssertNil(TeamSetup.agreed([setup("W5XYZ"), setup("W5XYZ", "cqp")]))
    }

    // MARK: One entry, two Contest Setups

    /// Everything Contest Setup will not save without, and every category, in
    /// every contest on every side (Tom, 2027-01-01).
    func testEveryContestsSetupIsComparedWithTheOtherStations() {
        let contests = ContestCatalog.loadBundled()
        XCTAssertEqual(contests.count, 68)
        for contest in contests where !contest.eventStation {
            for side in contest.sides.map(\.id) {
                let name = "\(contest.id) \(side)"
                var log = ContestLog(partyID: contest.id)
                log.sideID = side
                let asked = ContestEntryForm.setupElements(contest: contest, side: side)
                log.sentExchange = Dictionary(uniqueKeysWithValues: asked.map { ($0.id, ["AAA"]) })
                let mine = TeamSetup(log)
                XCTAssertNil(TeamSetup.difference(mine: mine, theirs: mine, in: contest), name)
                func said(_ change: (inout ContestLog) -> Void) -> String {
                    var other = log
                    change(&other)
                    return TeamSetup.difference(mine: mine, theirs: TeamSetup(other), in: contest) ?? ""
                }
                for element in asked {
                    let other = said { $0.sentExchange[element.id] = ["BBB"] }
                    let missing = said { $0.sentExchange[element.id] = nil }
                    if element.id == "name", !["naqpcw", "naqpssb", "naqprtty", "mnqp"].contains(contest.id) {
                        XCTAssertEqual(other + missing, "", "\(name): the operator's own name")
                    } else {
                        XCTAssertTrue(other.hasPrefix("sends BBB, not AAA"), "\(name) \(element.id): \(other)")
                        XCTAssertFalse(missing.isEmpty, "\(name) \(element.id)")
                    }
                }
                XCTAssertTrue(said { $0.station.categoryOperator = .multiOp }.contains("Operator MULTI-OP, not SINGLE-OP"), name)
                XCTAssertTrue(said { $0.station.categoryAssisted = .assisted }.contains("Assisted ASSISTED, not NON-ASSISTED"), name)
                XCTAssertTrue(said { $0.station.categoryPower = .high }.contains("Power HIGH, not LOW"), name)
                XCTAssertTrue(said { $0.station.categoryStation = .mobile }.contains("Station MOBILE, not FIXED"), name)
                XCTAssertTrue(said { $0.station.categoryTransmitter = .two }.contains("Transmitters TWO, not ONE"), name)
                XCTAssertTrue(said { $0.station.categoryBand = "20M" }.contains("Band 20M, not ALL"), name)
                XCTAssertTrue(said { $0.station.categoryOverlay = "ROOKIE" }.contains("Overlay ROOKIE, not None"), name)
                XCTAssertTrue(said { $0.station.categoryTime = "24-HOURS" }.contains("Time 24-HOURS, not None"), name)
                XCTAssertTrue(said { $0.myPotaRefs = ["US-1234"] }.contains("at US-1234, not no park"), name)
                for other in contest.scoreFactors?.entryClasses.dropFirst() ?? [] {
                    XCTAssertTrue(said { $0.entryClassID = other.id }.contains("Entry class \(other.id)"), name)
                }
                for other in contest.sides.map(\.id) where other != side {
                    XCTAssertFalse(said { $0.sideID = other }.isEmpty, "\(name), \(other)")
                }
            }
        }
    }

    /// GOV at one station, KIN at another, and nothing said so (Tom, 2027-01-01).
    func testADifferenceIsSaidInFull() throws {
        func setup(_ location: MyLocation, in party: String = "ksqp", _ change: (inout ContestLog) -> Void = { _ in }) -> TeamSetup {
            var log = ContestLog(partyID: party, myLocation: location)
            change(&log)
            return TeamSetup(log)
        }
        let kansas = try XCTUnwrap(ContestCatalog.contest(id: "ksqp"))
        let mine = setup(.inState(counties: ["GOV"]))
        func said(_ theirs: TeamSetup) -> String? { TeamSetup.difference(mine: mine, theirs: theirs, in: kansas) }
        XCTAssertEqual(said(setup(.inState(counties: ["KIN"])) { $0.station.categoryPower = .high }),
                       "sends KIN, not GOV; has Power HIGH, not LOW — make them the same in Contest Setup")
        XCTAssertEqual(said(setup(.outOfState(location: "TX")))?.hasPrefix("sends TX, not GOV; is on the other side"), true)
        XCTAssertNil(said(setup(.inState(counties: ["gov "])) { $0.station.operators = "N0Z W0BH" }))
        let line = setup(.inState(counties: ["GOV", "KIN"]))
        XCTAssertNil(TeamSetup.difference(mine: line, theirs: setup(.inState(counties: ["KIN", "GOV"])), in: kansas))

        let event = try XCTUnwrap(ContestCatalog.contest(id: "specialevent"))
        func station(_ state: String, _ name: String) -> TeamSetup {
            setup(.outOfState(location: state), in: event.id) { $0.eventName = name; $0.station.categoryPower = state == "TX" ? .low : .high }
        }
        XCTAssertNil(TeamSetup.difference(mine: station("TX", "WAS-250"), theirs: station("KS", "was-250"), in: event),
                     "an event's stations are anywhere")
        XCTAssertNotNil(TeamSetup.difference(mine: station("TX", "WAS-250"), theirs: station("TX", "OTHER"), in: event))
    }

    /// Sweepstakes' precedence comes from the category unless it is typed.
    func testAValueFromTheCategoryIsComparedAsItIsSent() throws {
        let contest = try XCTUnwrap(ContestCatalog.contest(id: "arrlsscw"))
        var low = ContestLog(partyID: contest.id)
        low.sentExchange = ["check": ["71"], "section": ["NTX"]]
        var high = low
        high.station.categoryPower = .high
        XCTAssertEqual(TeamSetup.difference(mine: TeamSetup(low), theirs: TeamSetup(high), in: contest)?
            .hasPrefix("sends B, not A; has Power HIGH, not LOW"), true)
    }

    /// N1MM says two categories. What it does not say is listed to be looked at.
    func testWhatAnN1MMStationSaysIsCompared() throws {
        let kansas = try XCTUnwrap(ContestCatalog.contest(id: "ksqp"))
        let mine = TeamSetup(ContestLog(partyID: "ksqp", myLocation: .inState(counties: ["GOV"])))
        XCTAssertNil(mine.difference(n1mmOperator: "SINGLE-OP", transmitters: "ONE", in: kansas))
        XCTAssertEqual(mine.difference(n1mmOperator: "MULTI-OP", transmitters: "UNLIMITED", in: kansas),
                       "has Operator MULTI-OP, not SINGLE-OP; has Transmitters UNLIMITED, not ONE"
                       + " — make them the same, here or in N1MM")
        XCTAssertNil(mine.difference(n1mmOperator: "", transmitters: "SWL", in: kansas), "no such value here")
        XCTAssertEqual(mine.unsaidByN1MM(in: kansas), "sends GOV; Assisted NON-ASSISTED; Power LOW; Station FIXED")
    }

    /// In N1MM's Texas State Parks setup there is no transmitter category and no
    /// `MULTI-OP`, and a new log has `SINGLE-OP-ASSISTED` and sends `ONE`.
    func testACategoryN1MMCannotBeSetToKeepsNobodyOut() throws {
        func compare(_ id: String, _ own: StationProfile.CategoryOperator, _ theirs: String, _ transmitters: String = "ONE")
            throws -> (difference: String?, byEye: Bool) {
            var log = ContestLog(partyID: id)
            log.station.categoryOperator = own
            log.station.categoryTransmitter = .unlimited
            let contest = try XCTUnwrap(ContestCatalog.contest(id: id)), setup = TeamSetup(log)
            return (setup.difference(n1mmOperator: theirs, transmitters: transmitters, in: contest),
                    setup.unsaidByN1MM(n1mmOperator: theirs, in: contest).contains("Operator MULTI-OP, where N1MM has \(theirs)"))
        }
        for theirs in ["MULTI-ONE", "MULTI-TWO", "MULTI-MULTI", "MULTI-LIMITED", "MULTI-UNLIMITED"] {
            XCTAssertNil(try compare("tspota", .multiOp, theirs).difference, theirs)
            XCTAssertEqual(try compare("tspota", .singleOp, theirs).difference,
                           "has Operator \(theirs), not SINGLE-OP — make them the same, here or in N1MM")
        }
        XCTAssertNil(try compare("tspota", .multiOp, "SINGLE-OP-ASSISTED").difference, "nobody has picked it")
        XCTAssertTrue(try compare("tspota", .multiOp, "SINGLE-OP-ASSISTED").byEye)
        XCTAssertFalse(try compare("tspota", .singleOp, "SINGLE-OP-ASSISTED").byEye)
        XCTAssertFalse(try compare("tspota", .multiOp, "MULTI-MULTI").byEye)
        XCTAssertEqual(try compare("tspota", .multiOp, "SINGLE-OP").difference,
                       "has Operator SINGLE-OP, not MULTI-OP — make them the same, here or in N1MM")
        XCTAssertEqual(try compare("wfd", .multiOp, "MULTI-OP").difference,
                       "has Transmitters ONE, not UNLIMITED — make them the same, here or in N1MM", "asked there")
    }

    /// The club's three (Tom, 2027-01-01), with N1MM as it comes.
    func testWhatToCompareByEyeInTheClubsContests() throws {
        func unsaid(_ id: String, _ setup: N1MMSetup = .init(), _ change: (inout ContestLog) -> Void) throws -> String {
            var log = ContestLog(partyID: id)
            change(&log)
            return TeamSetup(log).unsaidByN1MM(setup, in: try XCTUnwrap(ContestCatalog.contest(id: id)))
        }
        XCTAssertEqual(try unsaid("arrlfd") { $0.sentExchange = ["class": ["3A"], "section": ["NTX"]] },
                       "sends 3A; sends NTX; Assisted NON-ASSISTED; Power LOW; Station FIXED")
        XCTAssertEqual(try unsaid("wfd") { $0.sentExchange = ["class": ["3O"], "section": ["NTX"]] },
                       "sends 3O; sends NTX; Assisted NON-ASSISTED; Power LOW; Station FIXED")
        XCTAssertEqual(try unsaid("tspota") { $0.myPotaRefs = ["US-3051"] },
                       "Assisted NON-ASSISTED; Power LOW; Station FIXED; Park US-3051")
        let whole = N1MMSetup(sentExchange: "US3051", categories: ["power": "LOW"])
        XCTAssertEqual(try unsaid("tspota", whole) { $0.myPotaRefs = ["US-3051"] }, "Park US-3051")
    }

    /// And the rest, once it broadcasts it here.
    func testWhatAnN1MMStationBroadcastsIsCompared() throws {
        let kansas = try XCTUnwrap(ContestCatalog.contest(id: "ksqp"))
        let mine = TeamSetup(ContestLog(partyID: "ksqp", myLocation: .inState(counties: ["GOV"])))
        func said(_ sent: String?, _ categories: [String: String] = [:]) -> String? {
            mine.difference(n1mmOperator: "SINGLE-OP", transmitters: "ONE",
                            setup: N1MMSetup(sentExchange: sent, categories: categories), in: kansas)
        }
        XCTAssertNil(said("GOV"))
        XCTAssertNil(said("599 GOV", ["power": "LOW", "assisted": "NON-ASSISTED", "bands": "ALL", "overlay": "N/A", "station": "FIXED"]))
        XCTAssertEqual(said("GOV", ["station": "EXPEDITION", "overlay": "ROOKIE"]),
                       "has Station EXPEDITION, not FIXED; has Overlay ROOKIE, not None — make them the same, here or in N1MM")
        XCTAssertEqual(said("KIN", ["power": "HIGH"]),
                       "sends KIN, not GOV; has Power HIGH, not LOW — make them the same, here or in N1MM")
        XCTAssertEqual(said("TX")?.hasPrefix("sends TX, not GOV"), true)

        let fieldDay = try XCTUnwrap(ContestCatalog.contest(id: "arrlfd"))
        var log = ContestLog(partyID: "arrlfd")
        log.sentExchange = ["class": ["3A"], "section": ["NTX"]]
        XCTAssertNil(TeamSetup(log).difference(n1mmOperator: "", transmitters: "", setup: .init(sentExchange: "3A NTX"), in: fieldDay))
        XCTAssertEqual(TeamSetup(log).difference(n1mmOperator: "", transmitters: "", setup: .init(sentExchange: "2A NTX"), in: fieldDay)?
            .hasPrefix("sends 2A NTX, not 3A NTX"), true)
    }

    /// A place N1MM spells its own way keeps nobody out.
    func testAPlaceN1MMSpellsItsOwnWayIsTheSame() throws {
        func said(_ id: String, _ here: MyLocation, _ setup: N1MMSetup) throws -> String? {
            TeamSetup(ContestLog(partyID: id, myLocation: here))
                .difference(n1mmOperator: "", transmitters: "", setup: setup, in: try XCTUnwrap(ContestCatalog.contest(id: id)))
        }
        XCTAssertNil(try said("hqp", .inState(counties: ["LNI"]), .init(sentExchange: "LAN")))
        XCTAssertNotNil(try said("hqp", .inState(counties: ["LNI"]), .init(sentExchange: "HIL")))
        XCTAssertNil(try said("iaqp", .outOfState(location: "DC"), .init(sentExchange: "MD")))
        XCTAssertNil(try said("iaqp", .outOfState(location: "DC"), .init(place: "MD")))
        XCTAssertNil(try said("ksqp", .outOfState(location: "DX"), .init(sentExchange: "DL")))
        let layout = try XCTUnwrap(N1MMLayout.known["hqp"])
        XCTAssertEqual(layout.places?.theirs("LNI", call: "W5XYZ"), "LAN")
        var contact = N1MMContact()
        contact[.roverLocation] = "LAN"
        XCTAssertEqual(N1MMTranslation.ownPlace(of: contact, in: ContestLog(partyID: "hqp")), "LNI")

        let fieldDay = try XCTUnwrap(ContestCatalog.contest(id: "arrlfd"))
        var log = ContestLog(partyID: "arrlfd")
        log.sentExchange = ["class": ["3A"], "section": ["NTX"]]
        XCTAssertNil(TeamSetup(log).difference(n1mmOperator: "", transmitters: "", setup: .init(sentExchange: "3ANTX"), in: fieldDay))
    }

    /// From N1MM Logger+ 1.0.11437, recorded 2027-01-01, with the callsign, club
    /// and some fields taken out.
    func testN1MMsBroadcastIsRead() {
        func read(_ text: String) -> N1MMSetup.Message? { N1MMSetup.message(Data(text.utf8)) }
        let contact = """
            <?xml version="1.0" encoding="utf-8"?>
            <contactinfo>
            \t<app>N1MM</app>
            \t<contestname>QSOPARTY-KS</contestname>
            \t<mycall>W5XYZ</mycall>
            \t<call>KD2KW</call>
            \t<exchange1>TX</exchange1>
            \t<points>3</points>
            \t<RoverLocation>KIN</RoverLocation>
            \t<IsOriginal>True</IsOriginal>
            \t<StationName>RUN-1</StationName>
            \t<SentExchange>KIN</SentExchange>
            \t<CabrilloString>QSO:    7026 CW 2027-01-01 2212 W5XYZ           599 KIN    KD2KW           599 TX                 </CabrilloString>
            </contactinfo>
            """
        XCTAssertEqual(read(contact), .init(call: "W5XYZ", station: "RUN-1", setup: .init(sentExchange: "KIN")))
        let score = read("""
            <?xml version="1.0"?>
            <dynamicresults>
            \t<contest>KS-QSO-PARTY</contest>
            \t<call>W5XYZ</call>
            \t<ops>N0Z</ops>
            \t<class power="LOW" assisted = "ASSISTED" transmitter="ONE" ops="SINGLE-OP" bands="ALL" mode="MIXED" overlay="N/A" station="EXPEDITION" ></class>
            \t<score>6</score>
            </dynamicresults>
            """)
        XCTAssertEqual(score?.call, "W5XYZ")
        XCTAssertEqual(score?.setup.categories, [
            "power": "LOW", "assisted": "ASSISTED", "transmitter": "ONE", "ops": "SINGLE-OP", "bands": "ALL",
            "mode": "MIXED", "overlay": "N/A", "station": "EXPEDITION"])
        XCTAssertNil(read("<RadioInfo><mycall>W5XYZ</mycall></RadioInfo>"))
        XCTAssertNil(read(contact.replacing("<SentExchange>KIN", with: "<SentExchange>")), "an empty box says nothing")
    }

    // MARK: One file on two Macs

    func testAFileIsKnownByWhereItIsSynced() {
        let inICloud = "/Users/tom/Library/Mobile Documents/com~apple~CloudDocs/Logs/a.qplog"
        XCTAssertEqual(TeamFile.syncedPath(inICloud, isInICloud: true, isOnServer: false),
                       "Library/Mobile Documents/com~apple~CloudDocs/Logs/a.qplog")
        XCTAssertEqual(TeamFile.syncedPath("/Users/w0bh/Documents/a.qplog", isInICloud: true, isOnServer: false),
                       TeamFile.syncedPath("/Users/tom/Documents/a.qplog", isInICloud: true, isOnServer: false))
        XCTAssertNotNil(TeamFile.syncedPath("/Users/tom/Library/CloudStorage/Dropbox/a.qplog", isInICloud: false, isOnServer: false))
        XCTAssertNotNil(TeamFile.syncedPath("/Volumes/shack/a.qplog", isInICloud: false, isOnServer: true))
        XCTAssertNil(TeamFile.syncedPath("/Users/tom/Documents/a.qplog", isInICloud: false, isOnServer: false))
        XCTAssertNil(TeamFile(logID: "1", path: nil, since: 0))
        XCTAssertNotEqual(TeamFile(logID: "1", path: "a", since: 0), TeamFile(logID: "2", path: "a", since: 0))
    }

    // MARK: Serial numbers

    func testTwoIdleStationsTakeDifferentNumbers() {
        XCTAssertEqual(TeamSerials.number(logNext: 10, held: nil, isInUse: false, station: "A",
                                          others: [.init(number: 10, station: "B", isInUse: false)]), 10)
        XCTAssertEqual(TeamSerials.number(logNext: 10, held: nil, isInUse: false, station: "B",
                                          others: [.init(number: 10, station: "A", isInUse: false)]), 11)
    }

    func testANumberInUseIsKeptAndRespected() {
        XCTAssertEqual(TeamSerials.number(logNext: 12, held: 10, isInUse: true, station: "B",
                                          others: [.init(number: 10, station: "A", isInUse: false)]), 10)
        XCTAssertEqual(TeamSerials.number(logNext: 10, held: nil, isInUse: false, station: "A",
                                          others: [.init(number: 10, station: "B", isInUse: true)]), 11)
    }

    // MARK: The code older versions ask for

    /// 1.15 to 1.17 compare letters and digits only, and want six or more.
    func testAnOlderVersionCanTypeTheCodeEveryCopyUses() {
        XCTAssertEqual(TeamCode.display.filter { $0.isLetter || $0.isNumber }, TeamCode.everyone)
        XCTAssertEqual(TeamCode.everyone, TeamCode.everyone.uppercased())
        XCTAssertGreaterThanOrEqual(TeamCode.everyone.count, 6)
    }

    // MARK: The wire

    func testMessagesSurviveBeingCutAnywhere() throws {
        let messages: [TeamMessage] = [.hello(hello(from: start, to: start)), .goodbye,
                                       .digest(["x": TeamStamp(ms: 1, counter: 2, station: "A")])]
        let stream = try messages.reduce(into: Data()) { $0.append(TeamFramer.frame(try $1.encoded())) }
        for size in [1, 3, 7, stream.count] {
            var framer = TeamFramer(), read: [TeamMessage] = []
            for at in stride(from: 0, to: stream.count, by: size) {
                read += try framer.receive(stream[at..<min(at + size, stream.count)]).map(TeamMessage.decoded)
            }
            XCTAssertEqual(read, messages, "pieces of \(size)")
        }
    }

    func testSomethingElseOnThePortIsRefused() {
        var framer = TeamFramer()
        XCTAssertThrowsError(try framer.receive(Data("GET / HTTP/1.1\r\n".utf8)))
    }

    func testStampsReadBackAndOrder() {
        let stamp = TeamStamp(ms: 5, counter: 1, station: "A.B")
        XCTAssertEqual(TeamStamp(stamp.description), stamp)
        XCTAssertNil(TeamStamp("5.1"))
        XCTAssertLessThan(TeamStamp(ms: 5, counter: 9, station: "Z"), TeamStamp(ms: 6, station: "A"))
        XCTAssertLessThan(TeamStamp(ms: 5, counter: 1, station: "A"), TeamStamp(ms: 5, counter: 2, station: "A"))
    }

    // MARK: Contest Setup handed over

    func testASetupLeavesThePersonalPartsBehind() {
        var log = ContestLog(partyID: "ksqp", myLocation: .inState(counties: ["SED"]))
        log.station.callsign = "W5XYZ"
        log.station.name = "Pat"
        log.station.email = "pat@example.com"
        log.station.address = "1 Main St"
        log.station.categoryOperator = .multiOp
        let setup = TeamSetup(log)
        XCTAssertEqual([setup.station.name, setup.station.email, setup.station.address], ["", "", ""])
        var mine = StationProfile()
        mine.callsign = "W0BH"
        mine.name = "Bo"
        let joined = setup.station(keeping: mine)
        XCTAssertEqual(joined.callsign, "W5XYZ")
        XCTAssertEqual(joined.categoryOperator, .multiOp)
        XCTAssertEqual(joined.name, "Bo")
    }
}
