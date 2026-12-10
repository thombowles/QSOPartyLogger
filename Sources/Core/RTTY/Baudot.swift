import Foundation

/// The five-bit US-TTY (American Teletype) code that amateur RTTY sends.
///
/// Provenance and the full table: `docs/research/rtty_ustty_table.md`.
///
/// A code is a `UInt8` in 0...31 holding the five bits as written in that
/// table, leftmost bit most significant (letter A is `0x03`). Bit 0 is sent
/// first after the start bit.
enum Baudot {
    /// Shift to letters (11111) and shift to figures (11011).
    static let letters: UInt8 = 0x1F
    static let figures: UInt8 = 0x1B

    // Indexed by code. NUL stands for the null, the two shifts, and (figures
    // only) the bell: codes that print nothing.
    private static let letterTable = Array("\u{0}E\nA SIU\rDRJNFCKTZLWHYPQOBG\u{0}MXV\u{0}".unicodeScalars)
    private static let figureTable = Array("\u{0}3\n- \u{7}87\r$4',!:(5\")2#6019?&\u{0}./;\u{0}".unicodeScalars)

    private static let space: UInt8 = 0x04
    private static let nothing = Unicode.Scalar(0)

    private static let letterCodes: [Unicode.Scalar: UInt8] = codeMap(letterTable)
    private static let figureCodes: [Unicode.Scalar: UInt8] = codeMap(figureTable)

    private static func codeMap(_ table: [Unicode.Scalar]) -> [Unicode.Scalar: UInt8] {
        var map: [Unicode.Scalar: UInt8] = [:]
        for (code, scalar) in table.enumerated() where scalar != nothing && scalar != "\u{7}" {
            map[scalar] = UInt8(code)
        }
        return map
    }

    /// One character as the scalar it is looked up by, upper-cased; nil when
    /// it is not a single scalar (an accent, an emoji, a lone "\r\n" handled
    /// by the caller).
    private static func scalar(of character: Character) -> Unicode.Scalar? {
        let upper = String(character).uppercased()
        guard upper.unicodeScalars.count == 1 else { return nil }
        return upper.unicodeScalars.first
    }

    /// The codes to send for `text`, assuming the receiver starts in letters
    /// shift. Lower case is folded to upper. A shift is sent only when the
    /// next character needs the other one; with `unshiftOnSpace`, a space
    /// returns the receiver to letters, so the next figure re-sends FIGS —
    /// and after a line break too, which costs one code and is right for a
    /// receiver that unshifts there as well as for one that does not.
    /// Characters the code cannot carry are dropped (see `unsendable`).
    static func encode(_ text: String, unshiftOnSpace: Bool = true) -> [UInt8] {
        var out: [UInt8] = []
        var inFigures = false
        func send(_ s: Unicode.Scalar) {
            if s == " " {
                out.append(space)
                if unshiftOnSpace { inFigures = false }
            } else if s == "\r" {
                out.append(0x08)
                if unshiftOnSpace { inFigures = false }
            } else if s == "\n" {
                out.append(0x02)
                if unshiftOnSpace { inFigures = false }
            } else if let code = letterCodes[s] {
                if inFigures { out.append(letters); inFigures = false }
                out.append(code)
            } else if let code = figureCodes[s] {
                if !inFigures { out.append(figures); inFigures = true }
                out.append(code)
            }
        }
        for character in text {
            if character == "\r\n" { send("\r"); send("\n"); continue }
            if let s = scalar(of: character), isSendable(s) { send(s) }
        }
        return out
    }

    private static func isSendable(_ s: Unicode.Scalar) -> Bool {
        s == " " || s == "\r" || s == "\n" || letterCodes[s] != nil || figureCodes[s] != nil
    }

    /// The characters of `text` that `encode` will drop, in order.
    static func unsendable(in text: String) -> [Character] {
        text.filter { character in
            if character == "\r\n" { return false }
            guard let s = scalar(of: character) else { return true }
            return !isSendable(s)
        }.map { $0 }
    }

    /// What a run of letters prints as when the receiver is in the wrong
    /// shift: "TOO" arrives as "599". Nil if any character is not a letter
    /// with a printing figure (S is the bell, so it has none) or the word is
    /// empty.
    static func figuresTwin(of word: String) -> String? {
        twin(of: word, from: letterCodes, to: figureTable, accepting: { $0.properties.isAlphabetic })
    }

    /// The reverse: "599" arrives as "TOO". Nil if any character is not a
    /// figure whose code is a letter.
    static func lettersTwin(of word: String) -> String? {
        twin(of: word, from: figureCodes, to: letterTable, accepting: { $0 != " " })
    }

    private static func twin(of word: String, from source: [Unicode.Scalar: UInt8],
                             to target: [Unicode.Scalar], accepting: (Unicode.Scalar) -> Bool) -> String? {
        guard !word.isEmpty else { return nil }
        var out = String.UnicodeScalarView()
        for character in word {
            guard let s = scalar(of: character), accepting(s), let code = source[s] else { return nil }
            let t = target[Int(code)]
            guard t != nothing, t != "\u{7}", t != " ", t != "\r", t != "\n" else { return nil }
            out.append(t)
        }
        return String(out)
    }

    /// Turns received codes into characters, tracking the shift.
    struct Decoder {
        /// A space returns the receiver to letters shift — a space only, as
        /// the far senders assume: one that sends FIGS 0 5 CR LF 1 2 means
        /// "05", a new line, "12". (A new station is put back in letters by
        /// the receiver, when the carrier before it fell: `reset`.)
        var unshiftOnSpace = true
        private var inFigures = false

        /// The character for `code`, or nil for the shifts, the null and the
        /// bell. Bits above the fifth are ignored. Starts in letters shift.
        mutating func decode(_ code: UInt8) -> Character? {
            let code = code & 0x1F
            if code == Baudot.letters { inFigures = false; return nil }
            if code == Baudot.figures { inFigures = true; return nil }
            let table = inFigures ? Baudot.figureTable : Baudot.letterTable
            let s = table[Int(code)]
            if unshiftOnSpace && code == Baudot.space { inFigures = false }
            if s == Baudot.nothing || s == "\u{7}" { return nil }
            return Character(s)
        }

        mutating func reset() { inFigures = false }
    }
}
