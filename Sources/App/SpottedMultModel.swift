import Foundation
import Observation

/// The window's list of needed multipliers on the air: looks once a second,
/// works only when the spots, the filters, the log or what is known of the
/// stations changed, and publishes only when the board did. The sidebar reads
/// `board` in its own body, so a new spot redraws the sidebar and not the
/// window.
@MainActor
@Observable
final class SpottedMultModel {

    struct Inputs {
        var spots: [Spot]
        var options: SpotFilter.Options
        var log: ContestLog
        /// `LogDocument.generation`: what says the log changed.
        var generation: Int
        var party: PartyDefinition?
        var contest: ContestDefinition?
        /// The log's own keys (`LiveScore.multiplierKeys`).
        var multiplierKeys: Set<ScoreEngine.MultKey>
    }

    /// Where the operator is now.
    struct Position {
        var band: Band
        var mode: ModeClass
        var kHz: Double?
    }

    private(set) var board = SpottedMultBoard.empty

    // Wiring and derived data: none of it may redraw a view (the
    // `BandMapModel` rule, 2026-07-25).
    @ObservationIgnored var inputs: () -> Inputs? = { nil }
    @ObservationIgnored var position: () -> Position? = { nil }
    @ObservationIgnored var onTune: (Spot) -> Void = { _ in }
    /// Set where the flow's and the band map's are.
    @ObservationIgnored var archiveIndex = StationMemory.Index.empty { didSet { finder = nil } }
    @ObservationIgnored var callHistory: CallHistoryFile.Parsed? { didSet { finder = nil } }

    private struct Stamp: Equatable {
        var spots: [Spot]
        var options: SpotFilter.Options
        var generation: Int
        var partyID: String
    }
    @ObservationIgnored private var stamp: Stamp?
    @ObservationIgnored private var finder: SpottedMultFinder?
    @ObservationIgnored private var found: [SpottedMult] = []
    @ObservationIgnored private var cycle = SpottedMultCycle()
    @ObservationIgnored private var loop: Task<Void, Never>?

    func start() {
        loop?.cancel()
        loop = Task { [weak self] in
            while !Task.isCancelled {
                self?.refresh()
                try? await Task.sleep(for: .seconds(1))
            }
        }
    }

    /// Lets go of the window too: the closures hold it.
    func stop() {
        loop?.cancel()
        loop = nil
        inputs = { nil }
        position = { nil }
        onTune = { _ in }
    }

    func refresh() {
        guard let now = inputs() else { return }
        let fresh = Stamp(spots: now.spots, options: now.options, generation: now.generation, partyID: now.log.partyID)
        guard finder == nil || fresh != stamp else { return }
        if finder == nil || stamp?.partyID != fresh.partyID {
            finder = SpottedMultFinder(log: now.log, party: now.party, contest: now.contest,
                                       archive: archiveIndex, callHistory: callHistory)
        } else if stamp?.generation != fresh.generation {
            finder?.update(log: now.log)
        }
        stamp = fresh
        found = finder?.find(in: now.spots, options: now.options, current: now.multiplierKeys) ?? []
        let board = SpottedMultBoard(found)
        if board != self.board { self.board = board }
    }

    // MARK: Tuning

    /// A click on a multiplier: the best station for it, or the next one when
    /// the radio is still on the last.
    func tune(to mult: SpottedMultBoard.Mult) {
        refresh()
        guard let here = position() else { return }
        let ranked = SpottedMult.ranked(found.filter { $0.mult == mult }, band: here.band, mode: here.mode)
        guard let pick = cycle.pick(mult, from: ranked, atKHz: here.kHz) else { return }
        onTune(pick.spot)
    }

    /// One station picked from a multiplier's menu.
    func tune(to station: SpottedMultBoard.Station) {
        guard let spot = inputs()?.spots.first(where: { $0.id == station.id }) else { return }
        onTune(spot)
    }

    /// ⌘G / ⇧⌘G: the next needed multiplier up or down in frequency, on any
    /// band, round again from the end.
    func step(_ direction: SpotStore.Direction) {
        refresh()
        guard let here = position() else { return }
        var seen = Set<String>()
        let spots = found.map(\.spot).filter { seen.insert($0.id).inserted }.sorted { $0.freqKHz < $1.freqKHz }
        guard let spot = SpotStore.next(in: spots, afterKHz: here.kHz ?? Double(here.band.defaultFreqKHz),
                                        direction: direction) else { return }
        onTune(spot)
    }
}
