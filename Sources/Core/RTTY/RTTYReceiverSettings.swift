import Foundation

/// The tunable parameters of one `RTTYReceiver`. The design and its sources:
/// `docs/research/w7ay_rtty_demodulators.md`. The values in `standard` are
/// the builder's, chosen on the noise bench (`RTTYReceiverTests`).
struct RTTYReceiverSettings: Equatable, Sendable {
    /// The low-pass each tone channel gets at baseband.
    enum Filter: Equatable, Sendable {
        /// The 22 ms rectangle: the matched filter for one bit in white noise.
        case matched
        /// A raised-cosine (Nyquist) filter with roll-off `rolloff` (0…1),
        /// spanning two bits either side.
        case raisedCosine(rolloff: Double)
    }

    /// How the mark/space decision is made.
    enum Threshold: Equatable, Sendable {
        /// Mark minus space against zero, no correction. Kept so the bench
        /// can show what the correction gains.
        case fixed
        /// W7AY's linear automatic threshold correction.
        case linearATC
        /// W7AY's SNR-optimised automatic threshold correction, with clipping.
        case optimalATC
    }

    var filter: Filter = .matched
    var threshold: Threshold = .optimalATC
    /// How far the envelope and noise-floor estimates look ahead of the
    /// decision (W7AY: "a dozen bits"), and how far they look back, in bits.
    var envelopeLookAheadBits: Double = 12
    var envelopeLookBehindBits: Double = 24
    /// How far a character's own measured timing moves it from where the
    /// characters before it put it (0…1), when it falls close to that.
    var characterTimingGain: Double = 0.25
    /// Largest tuning error the receiver follows, either way, in Hz.
    var trackingRangeHz: Double = 60
    /// Fraction of each measured tuning error applied per good character.
    var trackingGain: Double = 0.3
    /// The squelch opens when the mark/space contrast over the envelope
    /// window — the share of the two channels' level that is one tone over
    /// the other — reaches `squelchOpen`, and closes below `squelchClose`
    /// (0…1; two channels of noise alone average about 0.3).
    var squelchOpen: Double = 0.5
    var squelchClose: Double = 0.38
    /// A transmission's carrier is there where a tone stands at least this
    /// fraction of the way from the noise floor up to the level its last
    /// character was copied at (0…1; 0.3 is 10 dB down, the depth of fade
    /// the threshold correction still copies through on the bench). A
    /// character whose stronger tone is not there does not print, and a
    /// character and a half with neither tone there ends the transmission:
    /// the next station is decided on its own tones and starts in letters.
    var carrierLevel: Double = 0.3

    static let standard = RTTYReceiverSettings()
    /// Fast trackers for flutter: the envelopes and noise floors follow a
    /// window of 4 bits ahead and 6 behind (about 0.2 s), so the threshold
    /// correction keeps up with fades a few tenths of a second long.
    static let flutter: RTTYReceiverSettings = {
        var s = RTTYReceiverSettings()
        s.envelopeLookAheadBits = 4
        s.envelopeLookBehindBits = 6
        s.squelchClose = 0.36
        return s
    }()

    /// For selective fading, where each tone fades on its own over a second
    /// or so: a window of 6 bits ahead and 10 behind (about 0.35 s).
    static let selective: RTTYReceiverSettings = {
        var s = RTTYReceiverSettings()
        s.envelopeLookAheadBits = 6
        s.envelopeLookBehindBits = 10
        s.squelchClose = 0.36
        return s
    }()
}
