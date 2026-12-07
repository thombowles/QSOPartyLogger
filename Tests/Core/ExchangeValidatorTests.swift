import XCTest
@testable import QSOPartyLogger

final class ExchangeValidatorTests: XCTestCase {
    private func contest(_ id: String) throws -> ContestDefinition {
        try PartyLowering.lower(try XCTUnwrap(PartyCatalog.party(id: id)))
    }
    private func element(_ c: ContestDefinition, _ id: String) throws -> ExchangeElement {
        try XCTUnwrap(c.exchange.first { $0.id == id })
    }

    func testTokenElementAcceptsCountiesCountyLinesAndOutTokens() throws {
        let c = try contest("ksqp"), loc = try element(c, "location")
        XCTAssertEqual(try ExchangeValidator.validate("lin", element: loc, contest: c, side: "inside").get(), ["LIN"])
        XCTAssertEqual(try ExchangeValidator.validate("lin/and", element: loc, contest: c, side: "inside").get(), ["LIN", "AND"])
        XCTAssertEqual(try ExchangeValidator.validate("tx", element: loc, contest: c, side: "inside").get(), ["TX"])
        // Kansas is a home-stations-only party, so DX reaches a Kansas
        // entrant, never a Kansas entrant's out-of-state contact: the outside
        // side is paired to `inside`, and `ExchangeParser` rejects DX for
        // `role: .outOfState` there too (`acceptsOutStateTokens` is false).
        XCTAssertEqual(try ExchangeValidator.validate("dx", element: loc, contest: c, side: "inside").get(), ["DX"])
        XCTAssertThrowsError(try ExchangeValidator.validate("dx", element: loc, contest: c, side: "outside").get())
        XCTAssertThrowsError(try ExchangeValidator.validate("ks", element: loc, contest: c, side: "inside").get())    // home state token
        XCTAssertThrowsError(try ExchangeValidator.validate("lin/tx", element: loc, contest: c, side: "inside").get()) // mixed
        XCTAssertThrowsError(try ExchangeValidator.validate("", element: loc, contest: c, side: "inside").get())
        if case .failure(.invalid(let token, let suggestions, _)) = ExchangeValidator.validate("LNI", element: loc, contest: c, side: "inside") {
            XCTAssertEqual(token, "LNI")
            XCTAssertTrue(suggestions.contains("LIN"))
        } else { XCTFail("expected a suggestion") }
        // The empty message names what this element takes, in its sets' own
        // words — Kansas sends counties, and everyone else states.
        if case .failure(let f) = ExchangeValidator.validate("", element: loc, contest: c, side: "inside") {
            let text = try XCTUnwrap(f.errorDescription)
            XCTAssertTrue(text.contains("county"), text)
            XCTAssertTrue(text.contains("state"), text)
        } else { XCTFail("expected empty to fail") }
    }

    /// `ExchangeParser` counts the tokens as typed and dedupes afterwards: a
    /// county typed twice is one county, an out-of-state token typed twice is
    /// two values and so a mix. The validator does the same.
    func testDuplicateTokensMatchTheLegacyParser() throws {
        let c = try contest("ksqp"), loc = try element(c, "location")
        let p = try XCTUnwrap(PartyCatalog.party(id: "ksqp"))
        XCTAssertEqual(try ExchangeValidator.validate("LIN/LIN", element: loc, contest: c, side: "inside").get(), ["LIN"])
        XCTAssertThrowsError(try ExchangeValidator.validate("TX/TX", element: loc, contest: c, side: "inside").get())
        XCTAssertEqual(try ExchangeParser.parse("LIN/LIN", party: p, role: .inState).get().locations, ["LIN"])
        XCTAssertThrowsError(try ExchangeParser.parse("TX/TX", party: p, role: .inState).get())
        // NAQP's one side sends its NA-entity list *and* the states, so the
        // county line has to name the list that repeats: an entity twice is
        // that entity, a state twice is two values.
        let n = try contest("naqpcw"), nloc = try element(n, "location")
        let np = try XCTUnwrap(PartyCatalog.party(id: "naqpcw"))
        let entity = try XCTUnwrap(np.counties.first?.abbr)
        XCTAssertEqual(try ExchangeValidator.validate("\(entity)/\(entity)", element: nloc, contest: n, side: "all").get(), [entity])
        XCTAssertThrowsError(try ExchangeValidator.validate("TX/TX", element: nloc, contest: n, side: "all").get())
    }

    /// Suggestions come from the sets in the order the element sends them, so
    /// a county outranks a state — "L" is seven Kansas counties before it is
    /// Louisiana, exactly as `ExchangeParser.suggestions` had it.
    func testSuggestionsPreferCounties() throws {
        let c = try contest("ksqp"), loc = try element(c, "location")
        let p = try XCTUnwrap(PartyCatalog.party(id: "ksqp"))
        XCTAssertNoThrow(try ExchangeValidator.validate("LA", element: loc, contest: c, side: "inside").get(), "the state is accepted")
        guard case .failure(.invalid(_, let suggestions, _)) = ExchangeValidator.validate("L", element: loc, contest: c, side: "inside") else {
            return XCTFail("expected 'L' to be invalid with suggestions")
        }
        let counties = Set(p.counties.map(\.abbr))
        XCTAssertEqual(suggestions.count, 3)
        XCTAssertTrue(suggestions.allSatisfy(counties.contains), "expected counties first, got \(suggestions)")
        XCTAssertFalse(suggestions.contains("LA"))
        XCTAssertTrue(ExchangeParser.suggestions(for: "L", party: p, role: .inState).allSatisfy(counties.contains))
    }

    func testMarylandOutsideEntrantReceivesCountiesOnly() throws {
        let c = try contest("mdc"), loc = try element(c, "location")
        let county = try XCTUnwrap(PartyCatalog.party(id: "mdc")?.counties.first?.abbr)
        XCTAssertNoThrow(try ExchangeValidator.validate(county, element: loc, contest: c, side: "outside").get())
        XCTAssertThrowsError(try ExchangeValidator.validate("TX", element: loc, contest: c, side: "outside").get())
        XCTAssertNoThrow(try ExchangeValidator.validate("TX", element: loc, contest: c, side: "inside").get())
    }

    func testDXPrefixesAndAliases() throws {
        let c = try contest("fqp"), loc = try element(c, "location")
        XCTAssertEqual(try ExchangeValidator.validate("dl", element: loc, contest: c, side: "inside").get(), ["DL"])
        XCTAssertEqual(try ExchangeValidator.validate("r2", element: loc, contest: c, side: "inside").get(), ["R2"])
        XCTAssertThrowsError(try ExchangeValidator.validate("EM32", element: loc, contest: c, side: "inside").get())
        XCTAssertThrowsError(try ExchangeValidator.validate("FL", element: loc, contest: c, side: "inside").get())    // home state, not a prefix here
    }

    func testOtherKinds() throws {
        let c = try contest("cqp")
        let serial = try element(c, "serial")
        XCTAssertEqual(try ExchangeValidator.validate("007", element: serial, contest: c, side: "inside").get(), ["7"])
        XCTAssertThrowsError(try ExchangeValidator.validate("7a", element: serial, contest: c, side: "inside").get())
        XCTAssertThrowsError(try ExchangeValidator.validate("0", element: serial, contest: c, side: "inside").get())  // QSO numbers start at 1
        let rst = ExchangeElement(id: "rst", kind: .rst, sentBy: ["all": .init()])
        XCTAssertEqual(try ExchangeValidator.validate("5nn", element: rst, contest: c, side: "inside").get(), ["599"])
        XCTAssertEqual(try ExchangeValidator.validate("5nt", element: rst, contest: c, side: "inside").get(), ["590"])
        XCTAssertEqual(try ExchangeValidator.validate("57a", element: rst, contest: c, side: "inside").get(), ["571"])
        XCTAssertEqual(try ExchangeValidator.validate("59", element: rst, contest: c, side: "inside").get(), ["59"])
        XCTAssertThrowsError(try ExchangeValidator.validate("5", element: rst, contest: c, side: "inside").get())
        let zone = ExchangeElement(id: "zone", kind: .cqZone, sentBy: ["all": .init()])
        XCTAssertEqual(try ExchangeValidator.validate("05", element: zone, contest: c, side: "inside").get(), ["5"])
        XCTAssertThrowsError(try ExchangeValidator.validate("41", element: zone, contest: c, side: "inside").get())
        XCTAssertThrowsError(try ExchangeValidator.validate("+5", element: zone, contest: c, side: "inside").get())
        let prec = ExchangeElement(id: "precedence", kind: .precedence, sentBy: [:], letters: ["Q", "A", "B", "U", "M", "S"])
        XCTAssertEqual(try ExchangeValidator.validate("a", element: prec, contest: c, side: "inside").get(), ["A"])
        XCTAssertThrowsError(try ExchangeValidator.validate("X", element: prec, contest: c, side: "inside").get())
        let check = ExchangeElement(id: "check", kind: .check, sentBy: [:])
        XCTAssertEqual(try ExchangeValidator.validate("65", element: check, contest: c, side: "inside").get(), ["65"])
        XCTAssertThrowsError(try ExchangeValidator.validate("655", element: check, contest: c, side: "inside").get())
        let cls = ExchangeElement(id: "class", kind: .classToken, sentBy: [:], letters: ["A", "B", "C", "D", "E", "F"], minNumber: 1)
        XCTAssertEqual(try ExchangeValidator.validate("3a", element: cls, contest: c, side: "inside").get(), ["3A"])
        XCTAssertThrowsError(try ExchangeValidator.validate("0A", element: cls, contest: c, side: "inside").get())
        XCTAssertThrowsError(try ExchangeValidator.validate("3G", element: cls, contest: c, side: "inside").get())
        let power = ExchangeElement(id: "power", kind: .power, sentBy: [:])
        for ok in ["100", "KW", "K", "500W", "1KW"] { XCTAssertNoThrow(try ExchangeValidator.validate(ok, element: power, contest: c, side: "inside").get(), ok) }
        XCTAssertThrowsError(try ExchangeValidator.validate("LOTS", element: power, contest: c, side: "inside").get())
        let grid = ExchangeElement(id: "grid", kind: .grid, sentBy: [:])
        XCTAssertEqual(try ExchangeValidator.validate("em13le", element: grid, contest: c, side: "inside").get(), ["EM13LE"])
        XCTAssertThrowsError(try ExchangeValidator.validate("EM1", element: grid, contest: c, side: "inside").get())
        let report = ExchangeElement(id: "report", kind: .report, sentBy: [:])
        XCTAssertEqual(try ExchangeValidator.validate("-12", element: report, contest: c, side: "inside").get(), ["-12"])
        let name = ExchangeElement(id: "name", kind: .name, sentBy: [:])
        XCTAssertEqual(try ExchangeValidator.validate("bill", element: name, contest: c, side: "inside").get(), ["BILL"])
        XCTAssertEqual(try ExchangeValidator.validate("mary-ann", element: name, contest: c, side: "inside").get(), ["MARY-ANN"])
        XCTAssertEqual(try ExchangeValidator.validate("o'neil", element: name, contest: c, side: "inside").get(), ["O'NEIL"])
        XCTAssertThrowsError(try ExchangeValidator.validate("B1LL", element: name, contest: c, side: "inside").get())
        let echo = ExchangeElement(id: "call", kind: .callEcho, sentBy: [:])
        XCTAssertEqual(try ExchangeValidator.validate("ke5cw", element: echo, contest: c, side: "inside").get(), ["KE5CW"])
        XCTAssertThrowsError(try ExchangeValidator.validate("", element: echo, contest: c, side: "inside").get())
        let member = ExchangeElement(id: "member", kind: .memberOrPower, sentBy: [:])
        XCTAssertEqual(try ExchangeValidator.validate("5 w", element: member, contest: c, side: "inside").get(), ["5W"])
        XCTAssertEqual(try ExchangeValidator.validate("013", element: member, contest: c, side: "inside").get(), ["013"])
        XCTAssertThrowsError(try ExchangeValidator.validate("five", element: member, contest: c, side: "inside").get())
    }

    /// The oracle: on every bundled party, for both roles, the validator
    /// accepts exactly what `ExchangeParser` accepts and returns the same
    /// locations. Success/failure only — the two report errors differently.
    func testAgreesWithExchangeParserOnEveryParty() throws {
        // A party with no location in its exchange (MST) has no location
        // element for either to validate.
        for p in PartyCatalog.loadBundled() where p.exchangeIncludesLocation {
            let c = try PartyLowering.lower(p)
            let loc = try element(c, "location")
            var corpus = p.counties.map(\.abbr) + p.validOutStateTokens.sorted()
            corpus += ["ZZZ", "EM32", "SAF", "DL", "JA", "PA", "ON", "OK", "SD", "TN", "R1", "DX", "TX/OK", "TX/TX", ""]
            // A member number, which only a party that takes one in its
            // location slot accepts (CWT) — and a zero, which nobody does.
            corpus += ["2381", "7", "0", "123456", "2381/TX"]
            // A token typed twice, which the parser counts before it dedupes:
            // one county twice is that county, one state twice is a mix.
            if let dup = p.counties.first.map({ "\($0.abbr)/\($0.abbr)" }) { corpus.append(dup) }
            if p.counties.count >= 2 { corpus += ["\(p.counties[0].abbr)/\(p.counties[1].abbr)", "\(p.counties[0].abbr)/TX"] }
            if p.counties.count >= 5 { corpus.append(p.counties.prefix(5).map(\.abbr).joined(separator: "/")) }
            for (role, side) in [(ExchangeParser.Role.inState, p.hasHomeRegion ? "inside" : "all"),
                                 (ExchangeParser.Role.outOfState, p.hasHomeRegion ? "outside" : "all")] {
                for raw in corpus {
                    // The legacy parser's DX branch ignores the role —
                    // `acceptsDXPrefix` is `party.dxStyle == .prefix` and
                    // nothing else — so an outside entrant of a
                    // home-stations-only party could log a DX token the rules
                    // give it no credit for: a bare prefix (MDC's DL, JA) or
                    // one of the party's own declared aliases (FQP's R1, whose
                    // maritime-mobile ITU regions the sponsor gives to Florida
                    // entrants only). The validator follows the pairing
                    // instead (spec §1.2). The skip is that branch's own
                    // predicate, `isDXPrefix`, so it covers exactly those
                    // probes and no other token in the corpus.
                    if role == .outOfState, p.outStateWorksHomeStationsOnly, p.isDXPrefix(raw) { continue }
                    let legacy = ExchangeParser.parse(raw, party: p, role: role)
                    let new = ExchangeValidator.validate(raw, element: loc, contest: c, side: side)
                    switch (legacy, new) {
                    case (.success(let l), .success(let n)):
                        XCTAssertEqual(l.locations, n, "\(p.id) \(role) '\(raw)'")
                    case (.failure, .failure):
                        break
                    default:
                        XCTFail("\(p.id) \(role) '\(raw)': legacy \(legacy) vs new \(new)")
                    }
                }
            }
        }
    }

    // MARK: Ownership — the one classification validation and scoring share

    func testOwningSetIsTheFirstAcceptingSetInSendOrder() throws {
        let ks = try PartyLowering.lower(XCTUnwrap(PartyCatalog.party(id: "ksqp")))
        let loc = try XCTUnwrap(ks.exchange.first { $0.id == "location" })
        XCTAssertEqual(ExchangeValidator.owningSet(of: "MRN", element: loc, contest: ks, side: "inside"), "counties")
        XCTAssertEqual(ExchangeValidator.owningSet(of: "tx", element: loc, contest: ks, side: "inside"), "states")
        XCTAssertEqual(ExchangeValidator.owningSet(of: "ON", element: loc, contest: ks, side: "inside"), "provinces")
        XCTAssertEqual(ExchangeValidator.owningSet(of: "DX", element: loc, contest: ks, side: "inside"), "dxToken")
        XCTAssertNil(ExchangeValidator.owningSet(of: "KS", element: loc, contest: ks, side: "inside"), "the excluded home state token belongs to no set")
        XCTAssertNil(ExchangeValidator.owningSet(of: "DL", element: loc, contest: ks, side: "inside"), "Kansas takes the DX token, not prefixes")
        // An outside entrant may only receive counties (pairing) — nothing else has an owner.
        XCTAssertEqual(ExchangeValidator.owningSet(of: "MRN", element: loc, contest: ks, side: "outside"), "counties")
        XCTAssertNil(ExchangeValidator.owningSet(of: "TX", element: loc, contest: ks, side: "outside"))
    }

    func testOwningSetKnowsPrefixesAliasesAndDXAliases() throws {
        let wa = try PartyLowering.lower(XCTUnwrap(PartyCatalog.party(id: "warun")))
        let loc = try XCTUnwrap(wa.exchange.first { $0.id == "location" })
        XCTAssertEqual(ExchangeValidator.owningSet(of: "DL", element: loc, contest: wa, side: "inside"), "dxccPrefix")
        XCTAssertEqual(ExchangeValidator.owningSet(of: "PA", element: loc, contest: wa, side: "inside"), "states", "a state code stays a state here; the callsign override lives in the engine")
        XCTAssertNil(ExchangeValidator.owningSet(of: "ZZZ", element: loc, contest: wa, side: "inside"))
        let al = try PartyLowering.lower(XCTUnwrap(PartyCatalog.party(id: "alqp")))
        let alLoc = try XCTUnwrap(al.exchange.first { $0.id == "location" })
        XCTAssertEqual(ExchangeValidator.owningSet(of: "DC", element: alLoc, contest: al, side: "inside"), "states", "an alias key belongs to the set that aliases it")
        let fl = try PartyLowering.lower(XCTUnwrap(PartyCatalog.party(id: "fqp")))
        let flLoc = try XCTUnwrap(fl.exchange.first { $0.id == "location" })
        XCTAssertEqual(ExchangeValidator.owningSet(of: "R2", element: flLoc, contest: fl, side: "inside"), "dxAliases")
    }

    /// The sets an element accepts are resolved once per (element, side) —
    /// entries in send order over the workable sides, the accepted union
    /// pooled — and every classification reads that one value, so the
    /// per-row overload and the one-off overload cannot disagree.
    func testResolvedSetsAreBuiltOnceInSendOrderWithTheAcceptedUnion() throws {
        let ks = try contest("ksqp"), loc = try element(ks, "location")
        let inside = ExchangeValidator.resolvedSets(for: loc, contest: ks, side: "inside")
        XCTAssertEqual(inside.entries.map(\.id), ["counties", "states", "provinces", "dxToken"])
        XCTAssertTrue(inside.entries.allSatisfy { $0.set != nil }, "every enumerated set resolves to a TokenSet")
        XCTAssertTrue(inside.accepted.isSuperset(of: ["MRN", "TX", "ON", "DX"]))
        XCTAssertFalse(inside.accepted.contains("KS"), "the excluded home state is nobody's token")
        // The outside entrant is paired to `inside`: counties only.
        let outside = ExchangeValidator.resolvedSets(for: loc, contest: ks, side: "outside")
        XCTAssertEqual(outside.entries.map(\.id), ["counties"])
        XCTAssertFalse(outside.accepted.contains("TX"))
        // The dynamic prefix set is an entry with no TokenSet, and it never
        // claims a spelling an enumerated set accepts.
        let wa = try contest("warun"), waLoc = try element(wa, "location")
        let waInside = ExchangeValidator.resolvedSets(for: waLoc, contest: wa, side: "inside")
        XCTAssertEqual(waInside.entries.last?.id, "dxccPrefix")
        XCTAssertNil(waInside.entries.last?.set)
        XCTAssertFalse(waInside.accepted.contains("DL"))
        for (token, sets, element, contest, side) in [("mrn", inside, loc, ks, "inside"), ("TX", outside, loc, ks, "outside"),
                                                      ("DL", waInside, waLoc, wa, "inside"), ("PA", waInside, waLoc, wa, "inside")] {
            XCTAssertEqual(ExchangeValidator.owningSet(of: token, in: sets),
                           ExchangeValidator.owningSet(of: token, element: element, contest: contest, side: side), token)
        }
        XCTAssertEqual(ExchangeValidator.owningSet(of: "DL", in: waInside), "dxccPrefix")
        XCTAssertNil(ExchangeValidator.owningSet(of: "TX", in: outside))
    }
}
