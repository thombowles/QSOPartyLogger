import Foundation

/// One transmission heard: the characters of the receiver setting that copied
/// it best, and what the other settings made of it.
struct RTTYBurst: Identifiable, Equatable, Sendable {
    let id: UUID
    /// Seconds of audio, from the receiver's first sample (or its last
    /// `reset`), to the first of `characters`.
    var startedAt: TimeInterval
    /// The chosen setting's characters.
    var characters: [RTTYCharacter]
    /// True once every setting's squelch has been shut for
    /// `RTTYMultiReceiver.hangTime`, or a setting has printed
    /// `RTTYMultiReceiver.maxBurstCharacters` into it; it changes no more.
    var isComplete: Bool
    var text: String { String(characters.map(\.character)) }
    /// The other settings' text for the same transmission, where it differs
    /// from `text` (and is not empty), in settings order, without repeats.
    var alternates: [String]
}

/// The same audio through several receiver settings at once
/// (`RTTYMultiReceiver.settings`): the standard one, one with fast trackers
/// for flutter, one for selective fading. Their output is gathered into
/// bursts — a burst runs from the first character any setting prints until
/// every squelch has been shut for `hangTime` — and each burst shows the
/// setting whose characters carry the most confidence, the standard one
/// unless another is clearly ahead.
///
/// Pure: samples in, bursts out. Deterministic and independent of how the
/// samples are chunked (the squelches are read on a fixed grid of the
/// samples' own count).
final class RTTYMultiReceiver {
    /// The settings run in parallel. The first is the one shown when no
    /// other is clearly better.
    static let settings: [RTTYReceiverSettings] = [.standard, .flutter, .selective]
    /// How long every squelch must stay shut before a burst is complete.
    static let hangTime: TimeInterval = 1
    /// A burst's score for a setting is the sum of its characters'
    /// confidences. Another setting is shown only when its score beats the
    /// standard's by this share of the standard's, plus `switchFloor` (half a
    /// clean character), so near-ties stay with the standard. Chosen on the
    /// fading bench (`docs/research/rtty_bench_2026-12.md`).
    static let switchMargin = 0.05
    static let switchFloor = 0.5

    /// A burst is complete once any setting has printed this many characters
    /// into it, and the next characters start a new one: a CQ loop or overs
    /// closer together than `hangTime` would otherwise keep one burst open
    /// for a whole session.
    static let maxBurstCharacters = 400

    let sampleRate: Double
    let tones: RTTYTones

    private let receivers: [RTTYReceiver]
    private let grid: Int             // samples between squelch reads
    private let hangSamples: Int64
    private var count: Int64 = 0
    private var lastOpen: Int64 = 0
    private var current: Building?

    // The spectrum's input: the last `ring.count` samples.
    private var ring: [Float]
    private var ringWrite = 0

    /// The burst being heard. Characters, texts and scores grow by what each
    /// slice adds; the `RTTYBurst` the caller sees is built once per
    /// `process` call that changed it.
    private struct Building {
        let id = UUID()
        var perSetting: [[RTTYCharacter]]
        var texts: [String]
        /// Each setting's sum of confidences.
        var scores: [Double]
        var chosen = 0
    }

    init(sampleRate: Double, tones: RTTYTones = .lowerSideband) {
        receivers = Self.settings.map { RTTYReceiver(sampleRate: sampleRate, tones: tones, settings: $0) }
        let rate = receivers[0].sampleRate
        self.sampleRate = rate
        self.tones = tones
        grid = max(1, Int((rate / 100).rounded()))
        hangSamples = Int64((Self.hangTime * rate).rounded())
        ring = [Float](repeating: 0, count: max(64, Int((0.2 * rate).rounded())))
    }

    /// The tuning error of the setting being shown, in Hz (positive when the
    /// signal is higher than the tones). Meaningful only while
    /// `isSquelchOpen`.
    var offsetHz: Double { receivers[shownSetting].offsetHz }

    /// The index in `settings` of the setting the current burst shows (the
    /// standard's, 0, when there is no burst).
    var shownSetting: Int { current?.chosen ?? 0 }

    /// Every setting's own tuning error, in `settings` order.
    var settingOffsetsHz: [Double] { receivers.map(\.offsetHz) }

    /// True while any setting's squelch is open.
    var isSquelchOpen: Bool { receivers.contains { $0.isSquelchOpen } }

    func reset() {
        for receiver in receivers { receiver.reset() }
        count = 0
        lastOpen = 0
        current = nil
        for i in ring.indices { ring[i] = 0 }
        ringWrite = 0
    }

    /// Feeds `samples` to every setting; returns each burst this call
    /// changed (new characters, another setting chosen, or completed), in its
    /// latest state, oldest first.
    func process(_ samples: [Float]) -> [RTTYBurst] {
        var changed: [RTTYBurst] = []
        var currentChanged = false
        func finish() {
            guard let building = current else { return }
            changed.append(snapshot(building, complete: true))
            current = nil
            currentChanged = false
        }
        var position = 0
        while position < samples.count {
            let toGrid = grid - Int(count % Int64(grid))
            let n = min(toGrid, samples.count - position)
            let piece = Array(samples[position..<(position + n)])
            remember(piece)
            let printed = receivers.map { $0.process(piece) }
            position += n
            count += Int64(n)
            if printed.contains(where: { !$0.isEmpty }) {
                if current == nil {
                    current = Building(perSetting: receivers.map { _ in [] }, texts: receivers.map { _ in "" },
                                       scores: receivers.map { _ in 0 })
                    lastOpen = count
                }
                for (i, characters) in printed.enumerated() where !characters.isEmpty {
                    current!.perSetting[i] += characters
                    current!.texts[i].append(contentsOf: characters.map(\.character))
                    current!.scores[i] += characters.reduce(0.0) { $0 + Double($1.confidence) }
                }
                current!.chosen = Self.choice(current!.scores)
                currentChanged = true
                if current!.perSetting.contains(where: { $0.count >= Self.maxBurstCharacters }) { finish() }
            }
            guard count % Int64(grid) == 0 else { continue }
            if isSquelchOpen {
                lastOpen = count
            } else if current != nil, count - lastOpen >= hangSamples {
                finish()
            }
        }
        if currentChanged, let building = current { changed.append(snapshot(building, complete: false)) }
        return changed
    }

    /// The setting to show for these scores: the best, if it beats the
    /// standard's by the margin; otherwise the standard.
    static func choice(_ scores: [Double]) -> Int {
        var chosen = 0
        for i in scores.indices.dropFirst() where scores[i] > scores[chosen] {
            chosen = i
        }
        if chosen != 0, scores[chosen] < scores[0] * (1 + switchMargin) + switchFloor { chosen = 0 }
        return chosen
    }

    private func snapshot(_ building: Building, complete: Bool) -> RTTYBurst {
        let chosen = building.chosen
        let shown = building.texts[chosen]
        var alternates: [String] = []
        for (i, text) in building.texts.enumerated() where i != chosen && !text.isEmpty {
            if text != shown, !alternates.contains(text) { alternates.append(text) }
        }
        let startedAt = building.perSetting[chosen].first?.time
            ?? building.perSetting.compactMap { $0.first?.time }.min() ?? 0
        return RTTYBurst(id: building.id, startedAt: startedAt, characters: building.perSetting[chosen],
                         isComplete: complete, alternates: alternates)
    }

    // MARK: Spectrum

    private func remember(_ piece: [Float]) {
        for x in piece {
            ring[ringWrite] = x.isFinite ? x : 0
            ringWrite = ringWrite + 1 == ring.count ? 0 : ringWrite + 1
        }
    }

    /// The width of one spectrum bin in Hz: `bins` across four times the
    /// shift, centred between the tones.
    static func spectrumBinWidth(bins: Int, tones: RTTYTones) -> Double {
        4 * abs(tones.space - tones.mark) / Double(max(1, bins))
    }

    /// The bin of `spectrum(bins:)` whose centre is nearest `hz`.
    static func spectrumBin(of hz: Double, bins: Int, tones: RTTYTones) -> Int {
        let centre = (tones.mark + tones.space) / 2
        let i = Int(((hz - centre) / spectrumBinWidth(bins: bins, tones: tones)).rounded()) + bins / 2
        return max(0, min(bins - 1, i))
    }

    /// The last 0.2 s of audio around the tones, for the tuning display:
    /// `bins` levels in dB (a unit sine at a bin's centre reads 0 dB), bin
    /// `i` centred at the tones' midpoint + (i − bins/2) × the bin width —
    /// four times the shift across, so the tones sit a quarter of the way in
    /// from each edge. A Hann window; the tones as heard, not as tracked.
    func spectrum(bins: Int) -> [Float] {
        guard bins > 0 else { return [] }
        let n = ring.count
        let width = Self.spectrumBinWidth(bins: bins, tones: tones)
        let centre = (tones.mark + tones.space) / 2
        var window = [Double](repeating: 0, count: n)
        var windowSum = 0.0
        for k in 0..<n {
            window[k] = 0.5 - 0.5 * cos(2 * Double.pi * Double(k) / Double(n))
            windowSum += window[k]
        }
        return (0..<bins).map { i in
            let hz = centre + Double(i - bins / 2) * width
            let turn = (re: cos(-2 * Double.pi * hz / sampleRate), im: sin(-2 * Double.pi * hz / sampleRate))
            var phasor = (re: 1.0, im: 0.0)
            var sum = (re: 0.0, im: 0.0)
            for k in 0..<n {
                let x = Double(ring[(ringWrite + k) % n]) * window[k]
                sum.re += x * phasor.re
                sum.im += x * phasor.im
                phasor = (phasor.re * turn.re - phasor.im * turn.im, phasor.re * turn.im + phasor.im * turn.re)
            }
            let amplitude = 2 * (sum.re * sum.re + sum.im * sum.im).squareRoot() / windowSum
            return Float(20 * log10(max(amplitude, 1e-8)))
        }
    }
}
