import XCTest
@testable import QSOPartyLogger

/// Every bundled contest that is its own exchange spec — whichever are
/// installed — against the models the app draws it from: Contest Setup, the
/// entry row's form, the default messages, the rules notice and the Cabrillo
/// header. No contest is named here and no rule is pinned; each contest's own
/// test file does that. This is the guard that a contest file the engine can
/// score is also one the window can open.
final class BundledOwnExchangeContestTests: XCTestCase {

    private var contests: [ContestDefinition] {
        ContestCatalog.standalone().filter(ContestSetup.isOwnExchangeSpec)
    }

    private func station(_ call: String = "KE5CW") -> StationProfile {
        var s = StationProfile()
        s.callsign = call
        return s
    }

    /// A callsign lands on a side the contest declares — KE5CW, a Canadian
    /// and a German, so a contest with a W/VE side and a catch-all is asked
    /// about both.
    func testACallsignLandsOnADeclaredSide() throws {
        for contest in contests {
            for call in ["KE5CW", "VE3ABC", "DL1ABC"] {
                let log = ContestLog(partyID: contest.id)
                let setup = ContestSetup(contest: contest, standalone: true, log: log, station: station(call))
                XCTAssertTrue(setup.ownsExchange, contest.id)
                XCTAssertNotNil(contest.side(id: setup.sideID), "\(contest.id): \(call) is on no side")
            }
        }
    }

    /// Setup's rows for what the side sends: each labelled, each with its own
    /// identity, and a new log saves only when none of them is waiting.
    func testSetupAsksForWhatEachSideSendsAndEveryRowIsLabelled() throws {
        for contest in contests {
            for side in contest.sides {
                var log = ContestLog(partyID: contest.id)
                log.sideID = side.id
                log.setupCompleted = true
                let setup = ContestSetup(contest: contest, standalone: true, log: log, station: station())
                XCTAssertEqual(setup.sideID, side.id, contest.id)
                let rows = setup.sentRows(log: log, station: station())
                XCTAssertEqual(Set(rows.map(\.id)).count, rows.count, "\(contest.id)/\(side.id): two rows share an id")
                for row in rows {
                    XCTAssertFalse(row.label.isEmpty, "\(contest.id)/\(side.id): row \(row.id) has no label")
                }
                XCTAssertEqual(setup.canSave(log: log, station: station()), !rows.contains { $0.blocksSave },
                               "\(contest.id)/\(side.id)")
            }
        }
    }

    /// The entry row: every field labelled, the Space stops a subset of the
    /// fields in their own order, whichever side the worked station is on.
    func testTheEntryRowHasALabelledFieldPerElementAndSpaceStopsAmongThem() throws {
        for contest in contests {
            for side in contest.sides {
                let form = ContestEntryForm(contest: contest, sideID: side.id)
                XCTAssertTrue(form.hasExchange || contest.sides.count > 1, contest.id)
                let ids = form.fields.map(\.id) + (form.serial.map { [$0.id] } ?? [])
                for field in form.all {
                    XCTAssertFalse(field.label.isEmpty, "\(contest.id): \(field.id) has no label")
                    XCTAssertFalse(field.shortLabel.isEmpty, "\(contest.id): \(field.id) has no column heading")
                }
                for worked in contest.sides.map(\.id).map(Optional.some) + [nil] {
                    let stops = form.spaceStops(workedSide: worked)
                    XCTAssertTrue(stops.allSatisfy(ids.contains), "\(contest.id)/\(side.id): \(stops)")
                    XCTAssertEqual(Set(stops).count, stops.count, contest.id)
                }
            }
        }
    }

    /// The default F-key messages are built from what the side sends: the
    /// exchange message keys the exchange, and nothing is left empty that a
    /// run needs.
    func testDefaultMessagesKeyTheSidesExchange() throws {
        for contest in contests {
            for side in contest.sides {
                let form = ContestEntryForm(contest: contest, sideID: side.id)
                let messages = MessageSets.defaults(for: contest, sideID: side.id)
                XCTAssertTrue(messages.run[1].contains(form.sentTemplate),
                              "\(contest.id)/\(side.id): F2 is '\(messages.run[1])', the side sends '\(form.sentTemplate)'")
                XCTAssertFalse(messages.run[0].isEmpty, "\(contest.id)/\(side.id): no CQ")
            }
        }
    }

    /// Article 3: every caveat's detail is the notes' own prose, and the
    /// notice Setup draws carries each caveat exactly once.
    func testEveryCaveatIsTheNotesOwnProseAndReachesTheNotice() throws {
        for contest in contests {
            let notes = try XCTUnwrap(contest.notes, "\(contest.id) has no provenance")
            XCTAssertTrue(notes.contains("verified"), "\(contest.id): notes do not state how far the rules are verified")
            for caveat in contest.caveats {
                if let detail = caveat.detail {
                    XCTAssertTrue(notes.contains(detail), "\(contest.id): '\(caveat.summary)' is not in the notes")
                }
            }
            let notice = ContestNotice(contest: contest)
            XCTAssertEqual(notice.groups.flatMap(\.lines).sorted(), contest.caveats.map(\.summary).sorted(), contest.id)
        }
    }

    /// A dated contest: every window ends after it starts.
    /// What may be offered for a station: never a number, a report, a call
    /// sent back or a precedence — none of them is the station's to keep —
    /// and a call history column only into an element that says it may be
    /// offered from one, in a file named the way the listing names it.
    func testOnlyWhatAStationKeepsIsEverOffered() throws {
        for contest in contests {
            for element in contest.exchange where !element.prefill.isEmpty {
                XCTAssertFalse([.serial, .rst, .callEcho, .precedence, .report].contains(element.kind),
                               "\(contest.id): \(element.id) changes from contact to contact and must not be offered")
            }
            guard let source = contest.sources.callHistory else { continue }
            XCTAssertEqual(source.kind, .n1mm, contest.id)
            XCTAssertFalse(source.filePrefix.isEmpty, contest.id)
            XCTAssertNotNil(source.token, "\(contest.id): a file is installed only if it declares the contest")
            let fields = try XCTUnwrap(source.fields, "\(contest.id): a typed-field contest reads a file through its column map")
            XCTAssertFalse(fields.isEmpty, contest.id)
            for (id, columns) in fields {
                let element = try XCTUnwrap(contest.exchange.first { $0.id == id }, "\(contest.id): \(id)")
                XCTAssertTrue(element.prefill.contains(.callHistory),
                              "\(contest.id): \(id) has a column but does not say it may be offered from the file")
                XCTAssertFalse(columns.isEmpty, "\(contest.id): \(id)")
            }
        }
    }

    func testEveryWindowEndsAfterItStarts() throws {
        for contest in contests {
            let windows = try XCTUnwrap(contest.schedule, "\(contest.id) has no schedule")
            XCTAssertFalse(windows.isEmpty, contest.id)
            for window in windows { XCTAssertLessThan(window.start, window.end, contest.id) }
        }
    }

    /// An empty log still writes a whole Cabrillo file under the contest's
    /// own name.
    func testAnEmptyLogWritesACabrilloFileUnderTheContestsName() throws {
        for contest in contests {
            var log = ContestLog(partyID: contest.id)
            log.station = station()
            log.sideID = ContestEntryForm.defaultSide(contest: contest, callsign: "KE5CW") ?? contest.sides[0].id
            let score = ScoreEngine.score(log: log, contest: contest)
            let file = CabrilloExporter.export(log: log, contest: contest, score: score)
            XCTAssertTrue(file.hasPrefix("START-OF-LOG: 3.0\n"), contest.id)
            XCTAssertTrue(file.contains("\nCONTEST: \(contest.cabrillo.contest)\n"), contest.id)
            XCTAssertTrue(file.contains("\nEND-OF-LOG:"), contest.id)
            XCTAssertEqual(score.total, 0, contest.id)
        }
    }
}
