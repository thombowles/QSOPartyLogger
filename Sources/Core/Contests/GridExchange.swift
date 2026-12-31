import Foundation

/// The modes in which a grid square takes the location's place. MSQP: "ALL
/// FT4/8 stations send signal report and Grid Square", where every other mode
/// sends a county, a state or a country — so one contest has two exchanges,
/// and the mode says which.
struct GridExchange: Codable, Equatable, Sendable {
    let rawModes: [String]
    /// The home region's grid squares as the sponsor lists them, four
    /// characters each. A contact with one is a contact with a home station.
    /// Empty where the sponsor lists none: a grid then says nothing about
    /// which side of the state line a station is on.
    let homeGrids: [String]

    init(rawModes: [String], homeGrids: [String] = []) {
        self.rawModes = rawModes.map { $0.uppercased() }
        self.homeGrids = homeGrids.map { $0.uppercased() }
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(rawModes: try c.decode([String].self, forKey: .rawModes),
                  homeGrids: try c.decodeIfPresent([String].self, forKey: .homeGrids) ?? [])
    }

    func covers(_ rawMode: String) -> Bool { rawModes.contains(rawMode.uppercased()) }
    func isHome(_ square: String) -> Bool { homeGrids.contains(square) }

    /// The four-character square of a grid typed or received at any length;
    /// nil for anything that is not one.
    static func square(_ text: String) -> String? {
        let grid = Array(text.trimmingCharacters(in: .whitespaces).uppercased())
        guard grid.count >= 4, grid.count % 2 == 0,
              grid.prefix(2).allSatisfy({ ("A"..."R").contains($0) }),
              grid[2...3].allSatisfy({ ("0"..."9").contains($0) }) else { return nil }
        return String(grid.prefix(4))
    }

    /// What a row in one of these modes received, as the engine reads it: its
    /// square under `grid`, whether the row typed it as the location or
    /// WSJT-X filled it in, and the location only where that is a place. Nil
    /// for a row in any other mode.
    func reading(_ rcvd: [String: String], rawMode: String) -> [String: String]? {
        guard covers(rawMode) else { return nil }
        var out = rcvd
        let typed = rcvd[ExchangeElementID.location].flatMap(Self.square)
        if typed != nil { out[ExchangeElementID.location] = nil }
        out[ExchangeElementID.grid] = typed ?? rcvd[ExchangeElementID.grid].flatMap(Self.square)
        return out
    }
}

/// How a side's worked values of one class become multipliers, where the
/// sponsor does not count them one for one. VTQP: "totaling up the number of
/// grid squares worked, dividing by 3, and rounding down"; MSQP divides by 4
/// and rounds up.
struct MultiplierShare: Codable, Equatable, Sendable {
    let per: Int
    let roundsUp: Bool

    init(per: Int, roundsUp: Bool = false) {
        self.per = per
        self.roundsUp = roundsUp
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.init(per: try c.decode(Int.self, forKey: .per), roundsUp: try c.decodeIfPresent(Bool.self, forKey: .roundsUp) ?? false)
    }

    func multipliers(for worked: Int) -> Int {
        guard per > 1 else { return worked }
        return (worked + (roundsUp ? per - 1 : 0)) / per
    }
}
