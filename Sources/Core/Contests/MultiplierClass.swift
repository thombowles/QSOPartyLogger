import Foundation

/// The counting scope of a multiplier — `PartyDefinition.CountScope`, whose
/// `component(band:modeClass:)` the engine and the sidebar already share.
typealias CountScope = PartyDefinition.CountScope

/// One class of multiplier a contest counts, how its value is found for a row,
/// and how often each side counts it. Well-known ids keep today's `MultClass`
/// raw values (`county state province dx section member`) so persisted
/// snapshots and sidebar preferences read unchanged; new ids are `zone`,
/// `ituZone`, `country`, `prefix`, `grid`.
struct MultiplierClass: Codable, Equatable, Sendable, Identifiable {
    enum Layout: String, Codable, Sendable { case tokens, groupedTokens, zoneGrid, workedOnly }

    let id: String
    let term: String
    let termPlural: String
    /// Tried in order; the first that yields a value wins.
    let resolvers: [Resolver]
    /// Side id → scope. A side absent here does not count the class.
    let counting: [String: CountScope]
    /// Side id → the most distinct values that count (WA in-state: 10 DX).
    let caps: [String: Int]?
    /// The token set the sidebar lists in full (nil = worked-only).
    /// A roster builder must also add the groups reachable through a
    /// `receivedToken` resolver with `mapTo: "group"` — a party's home state is
    /// not in its `states` set (an entrant never sends it) but is earned
    /// through a county.
    let roster: String?
    let layout: Layout
    /// Side id → how many worked values make a multiplier; nil, or a side
    /// absent, counts them one for one.
    let shares: [String: MultiplierShare]?
    /// The raw modes the class is counted in; nil = every mode. FT8 and FT4
    /// for grid squares.
    let onlyRawModes: [String]?
    /// The raw modes it is not counted in. VTQP: "An FT8 or FT4 contact
    /// cannot count for county multiplier credit."
    let exceptRawModes: [String]?

    init(id: String, term: String, termPlural: String? = nil, resolvers: [Resolver],
         counting: [String: CountScope], caps: [String: Int]? = nil, roster: String? = nil,
         layout: Layout = .tokens, shares: [String: MultiplierShare]? = nil,
         onlyRawModes: [String]? = nil, exceptRawModes: [String]? = nil) {
        self.id = id
        self.term = term
        self.termPlural = termPlural ?? term + "s"
        self.resolvers = resolvers
        self.counting = counting
        self.caps = caps
        self.roster = roster
        self.layout = layout
        self.shares = shares
        self.onlyRawModes = onlyRawModes
        self.exceptRawModes = exceptRawModes
    }

    private enum CodingKeys: String, CodingKey { case id, term, termPlural, resolvers, counting, caps, roster, layout, shares, onlyRawModes, exceptRawModes }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            id: try c.decode(String.self, forKey: .id),
            term: try c.decode(String.self, forKey: .term),
            termPlural: try c.decodeIfPresent(String.self, forKey: .termPlural),
            resolvers: try c.decode([Resolver].self, forKey: .resolvers),
            counting: try c.decode([String: CountScope].self, forKey: .counting),
            caps: try c.decodeIfPresent([String: Int].self, forKey: .caps),
            roster: try c.decodeIfPresent(String.self, forKey: .roster),
            layout: try c.decodeIfPresent(Layout.self, forKey: .layout) ?? .tokens,
            shares: try c.decodeIfPresent([String: MultiplierShare].self, forKey: .shares),
            onlyRawModes: try c.decodeIfPresent([String].self, forKey: .onlyRawModes),
            exceptRawModes: try c.decodeIfPresent([String].self, forKey: .exceptRawModes)
        )
    }

    func scope(for side: String) -> CountScope? { counting[side] }
    func cap(for side: String) -> Int? { caps?[side] }
    func counts(rawMode: String) -> Bool {
        let mode = rawMode.uppercased()
        return onlyRawModes?.contains(mode) ?? true && !(exceptRawModes?.contains(mode) ?? false)
    }
}

/// How a multiplier value is found for one logged row. Flat and data-driven:
/// only the fields the `kind` reads are meaningful.
struct Resolver: Codable, Equatable, Sendable {
    enum Kind: String, Codable, Sendable {
        /// The received `element` holds a token of `set`; value = the token,
        /// or its `mapTo` (`"group"` = the token's group — a county's state).
        case receivedToken
        /// The DXCC entity of the worked station (`from`), against `list`.
        case dxccEntity
        /// A zone found via `from`; value = the received `element`'s zone.
        /// Both fields are required — a zone resolver names its element.
        case cqZone, ituZone
        /// `WPXPrefix.of(call)`.
        case wpxPrefix
        /// The received `element` holds a Maidenhead grid; value = its first `precision` characters.
        case grid
        /// The worked call itself: when the received member `element` parses
        /// as a member number (FOBB), or — with no `element` — always (MST
        /// and CWT count "unique callsigns worked").
        case workedStation
    }
    enum From: String, Codable, Sendable { case callsign, receivedToken, receivedTokenOrCallsign, received }
    enum EntityList: String, Codable, Sendable {
        /// The ARRL DXCC roster's printed prefix ranges (`DXCCTable`).
        case arrl
        /// cty's records, the WAE-only ones counted as entities of their own
        /// (CQ WW: Sicily is not Italy).
        case arrlPlusWAE
        /// The DXCC list, found through cty: the same callsign resolution,
        /// with a WAE-only record credited as the DXCC entity it belongs to —
        /// Sicily is Italy, Shetland is Scotland. For a contest that counts
        /// "DXCC entities" (ARRL DX) and needs cty's reach over callsigns.
        case arrlViaCTY
    }

    let kind: Kind
    let element: String?
    let set: String?
    let mapTo: String?
    let from: From?
    let list: EntityList?
    let exclude: [Int]
    /// `dxccEntity`: count each entity separately (false = one literal `DX`).
    let countEntities: Bool
    let precision: Int?
    /// Sides this resolver serves; nil = every side.
    let sides: [String]?
    /// Callsign suffixes for which the resolver yields nothing (CQ WW: `/MM`
    /// counts only for a zone).
    let unlessSuffix: [String]?
    /// The reverse: suffixes the worked call must carry (a maritime mobile's
    /// ITU region, which on any other call is a serial number).
    let onlySuffix: [String]?
    /// The worked calls it is kept to: a sponsor's list of club stations.
    let calls: [String]?
    /// `dxccEntity` with `from: receivedTokenOrCallsign` only: the ids of the
    /// enumerated sets whose token this resolver takes over when the worked
    /// callsign decides the token is a DXCC prefix — a state or province code
    /// that is also a prefix (`PA` is Pennsylvania and the Netherlands, `ON`
    /// Ontario and Belgium, `SK` Saskatchewan and Sweden). The engine moves
    /// the token's ownership to `dxccPrefix` when its owner is one of these
    /// sets, the callsign is not US/Canadian, and `DXCCTable` resolves the
    /// callsign to the very entity the token names — N1MM's split: the
    /// exchange says which location was sent, the callsign which entity sent
    /// it. `PartyLowering` emits `["states", "provinces"]` on every side that
    /// counts DXCC entities separately, which is exactly today's
    /// `dxCountsEntities` gate; nil = the token's owner is never questioned.
    /// The override moves the row's owner to `dxccPrefix` **before any
    /// class's resolvers run**, so the state or province class's
    /// `receivedToken` resolver does not also fire — a colliding token is
    /// never credited twice. It applies wherever this resolver's `sides`
    /// applies, whether or not that side counts the class (today's
    /// `dxCountsEntities` is independent of the side's class list).
    let callsignOverrides: [String]?

    init(kind: Kind, element: String? = nil, set: String? = nil, mapTo: String? = nil,
         from: From? = nil, list: EntityList? = nil, exclude: [Int] = [], countEntities: Bool = true,
         precision: Int? = nil, sides: [String]? = nil, unlessSuffix: [String]? = nil,
         onlySuffix: [String]? = nil, calls: [String]? = nil,
         callsignOverrides: [String]? = nil) {
        self.kind = kind
        self.element = element
        self.set = set
        self.mapTo = mapTo
        self.from = from
        self.list = list
        self.exclude = exclude
        self.countEntities = countEntities
        self.precision = precision
        self.sides = sides
        self.unlessSuffix = unlessSuffix
        self.onlySuffix = onlySuffix
        self.calls = calls
        self.callsignOverrides = callsignOverrides
    }

    private enum CodingKeys: String, CodingKey {
        case kind, element, set, mapTo, from, list, exclude, countEntities, precision, sides, unlessSuffix
        case callsignOverrides, onlySuffix, calls
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(
            kind: try c.decode(Kind.self, forKey: .kind),
            element: try c.decodeIfPresent(String.self, forKey: .element),
            set: try c.decodeIfPresent(String.self, forKey: .set),
            mapTo: try c.decodeIfPresent(String.self, forKey: .mapTo),
            from: try c.decodeIfPresent(From.self, forKey: .from),
            list: try c.decodeIfPresent(EntityList.self, forKey: .list),
            exclude: try c.decodeIfPresent([Int].self, forKey: .exclude) ?? [],
            countEntities: try c.decodeIfPresent(Bool.self, forKey: .countEntities) ?? true,
            precision: try c.decodeIfPresent(Int.self, forKey: .precision),
            sides: try c.decodeIfPresent([String].self, forKey: .sides),
            unlessSuffix: try c.decodeIfPresent([String].self, forKey: .unlessSuffix),
            onlySuffix: try c.decodeIfPresent([String].self, forKey: .onlySuffix),
            calls: try c.decodeIfPresent([String].self, forKey: .calls),
            callsignOverrides: try c.decodeIfPresent([String].self, forKey: .callsignOverrides)
        )
    }

    /// Whether this resolver is consulted for a row: the entrant's side is
    /// served, and the worked call carries none of the excluded suffixes.
    func applies(side: String, call: String) -> Bool {
        if let sides, !sides.contains(side) { return false }
        if let unlessSuffix, call.hasSuffix(in: unlessSuffix) { return false }
        if let onlySuffix, !call.hasSuffix(in: onlySuffix) { return false }
        if let calls, !calls.contains(where: { $0.uppercased() == call.uppercased() }) { return false }
        return true
    }
}
