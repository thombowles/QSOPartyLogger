import Foundation

/// Text from a radio's own modem, gathered into the bursts the app's own
/// decoder makes (`RTTYMultiReceiver`), so everything that hangs from a burst
/// — the pane's lines, the call finder, the ghost, the exchange reader —
/// takes it unchanged (Article 11, "RTTY": "That text feeds the same pane as
/// the app's decoder").
///
/// A burst opens at the first character and is rewritten under one id as
/// more arrives; it completes once no text has come for
/// `RTTYMultiReceiver.hangTime`; one that has run
/// `RTTYMultiReceiver.maxBurstSeconds` is cut after its last space, or —
/// with no space in it by `maxBurstSeconds + hardCutSeconds` — after its last
/// character, as the decoder cuts. Every character's confidence is 1: the
/// radio hands over characters, not bits, and per-bit confidence does not
/// exist on this path, so nothing is dimmed (Article 11, "RTTY").
///
/// No clock but the times handed in; times are seconds from the first text
/// handed in, as the decoder's are from its first sample.
struct RTTYTextBurster {

    private struct Open {
        let id: UUID
        var characters: [RTTYCharacter]
        let startedAt: TimeInterval
        var lastAt: TimeInterval
    }

    private let hangTime: TimeInterval
    private let burstLimit: TimeInterval
    private let hardCut: TimeInterval
    private var origin: Date?
    private var open: Open?

    init(hangTime: TimeInterval = RTTYMultiReceiver.hangTime,
         maxBurstSeconds: TimeInterval = RTTYMultiReceiver.maxBurstSeconds,
         hardCutSeconds: TimeInterval = RTTYMultiReceiver.hardCutSeconds) {
        self.hangTime = hangTime
        self.burstLimit = maxBurstSeconds
        self.hardCut = hardCutSeconds
    }

    /// Take `text`, arrived at `date`. Returns each burst this changed, in
    /// its latest state, oldest first: a burst a long silence before `text`
    /// completed, a burst cut, and the burst now open. An empty piece is no
    /// text and changes nothing; nor is a piece that held only control
    /// characters (`lineText`).
    mutating func add(_ text: String, at date: Date) -> [RTTYBurst] {
        let text = Self.lineText(text)
        guard !text.isEmpty else { return [] }
        var changed = tick(at: date)
        let origin = self.origin ?? date
        self.origin = origin
        let t = date.timeIntervalSince(origin)
        var building = open ?? Open(id: UUID(), characters: [], startedAt: t, lastAt: t)
        building.characters += text.map { RTTYCharacter(character: $0, confidence: 1, time: t) }
        building.lastAt = t
        guard let cut = cutIndex(building, at: t) else {
            open = building
            changed.append(Self.burst(building, isComplete: false))
            return changed
        }
        let before = Array(building.characters[..<cut])
        let after = Array(building.characters[cut...])
        changed.append(RTTYBurst(id: building.id, startedAt: building.startedAt, characters: before,
                                 isComplete: true, alternates: []))
        if let first = after.first {
            let next = Open(id: UUID(), characters: after, startedAt: first.time, lastAt: t)
            open = next
            changed.append(Self.burst(next, isComplete: false))
        } else {
            open = nil
        }
        return changed
    }

    /// The silence so far: the open burst, completed, once no text has come
    /// for the hang time; otherwise nothing.
    mutating func tick(at date: Date) -> [RTTYBurst] {
        guard let building = open, let origin else { return [] }
        guard date.timeIntervalSince(origin) - building.lastAt >= hangTime else { return [] }
        open = nil
        return [Self.burst(building, isComplete: true)]
    }

    /// Where to cut a burst that has run the limit: after its last space
    /// that follows some text; with none, after everything once it has run
    /// the hard limit too; nil while it may keep growing.
    private func cutIndex(_ building: Open, at t: TimeInterval) -> Int? {
        let ran = t - building.startedAt
        guard ran >= burstLimit else { return nil }
        let characters = building.characters
        if let space = characters.lastIndex(where: { $0.character.isWhitespace }),
           characters[..<space].contains(where: { !$0.character.isWhitespace }) {
            return space + 1
        }
        return ran >= burstLimit + hardCut ? characters.count : nil
    }

    /// What of a radio's text goes into a line. A line break — CR, LF or the
    /// two together, which Swift holds as one `Character` — and a tab end
    /// the word before them as a space does; any other control character is
    /// dropped. A pane line never holds a literal control character.
    static func lineText(_ text: String) -> String {
        var out = ""
        for character in text {
            if character.isNewline || character == "\t" {
                out.append(" ")
            } else if !character.unicodeScalars.contains(where: { $0.properties.generalCategory == .control }) {
                out.append(character)
            }
        }
        return out
    }

    private static func burst(_ building: Open, isComplete: Bool) -> RTTYBurst {
        RTTYBurst(id: building.id, startedAt: building.startedAt, characters: building.characters,
                  isComplete: isComplete, alternates: [])
    }
}
