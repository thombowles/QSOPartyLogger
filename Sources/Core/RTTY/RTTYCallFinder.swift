import Foundation

/// A callsign heard in a burst of decoded RTTY.
struct RTTYHeardCall: Equatable, Sendable {
    var call: String
    /// Whether a list knows it — super-check-partial, the contest's call
    /// history, the log, cluster spots.
    var isListed: Bool
    var heardAt: Date
}

/// Which callsigns a burst of decoded text holds (design 2026-12-09,
/// "Calls"). A call is recognised when it passes the first two tests; the
/// others raise or repair it:
///
/// 1. *Shape*: built like a callsign, and its prefix resolves to an entity.
/// 2. *Context*: sent twice in one transmission, next to a CQ word, or
///    followed by something shaped like the exchange.
/// 3. *Repeats*: two differing copies in one transmission are settled
///    character by character, preferring the copy a list knows.
/// 4. *Lists*: a listed call passes on its shape alone, and a listed call
///    of four or more characters is also found inside garbage. A list never
///    rejects a call that passed tests 1 and 2.
///
/// Pure, and a function of the burst it is given: a burst's text is
/// rewritten while it is open, and is asked again as it grows. Each copy of
/// the transmission — the burst's text and every alternate — is read on its
/// own, and what they find is joined.
struct RTTYCallFinder {
    private let myCall: String
    private let entity: @Sendable (String) -> Bool
    private let isListed: @Sendable (String) -> Bool
    private let listedCalls: @Sendable (String) -> [String]
    private let cqWords: Set<String>

    /// - Parameters:
    ///   - entity: whether a call's prefix resolves to an entity in the
    ///     country file.
    ///   - isListed: whether a list knows the call.
    ///   - listedCalls: the listed calls of four or more characters inside
    ///     a string.
    ///   - cqWords: the words a call next to is taken as a call — the
    ///     contest's CQ word added to the defaults.
    init(myCall: String, entity: @escaping @Sendable (String) -> Bool,
         isListed: @escaping @Sendable (String) -> Bool,
         listedCalls: @escaping @Sendable (String) -> [String],
         cqWords: Set<String> = ["CQ", "DE", "TEST"]) {
        self.myCall = myCall.trimmingCharacters(in: .whitespaces).uppercased()
        self.entity = entity
        self.isListed = isListed
        self.listedCalls = listedCalls
        self.cqWords = Set(cqWords.map { $0.uppercased() })
    }

    /// The calls heard in `burst`, in the order first heard, each once.
    func calls(in burst: RTTYBurst, at date: Date) -> [RTTYHeardCall] {
        var found: [String] = []
        for copy in [burst.text] + burst.alternates {
            for call in calls(inCopy: copy) where !found.contains(call) {
                found.append(call)
            }
        }
        return found.map { RTTYHeardCall(call: $0, isListed: isListed($0), heardAt: date) }
    }

    // MARK: One copy of a transmission

    private func calls(inCopy text: String) -> [String] {
        let words = text.uppercased().split(whereSeparator: { $0.isWhitespace }).map(String.init)
        let shaped = words.map { isShapedCall($0) && entity($0) }
        var found: [String] = []
        var settled = Set<Int>()
        for i in words.indices where shaped[i] && !settled.contains(i) {
            // Test 3: the copies of this word sent in the same transmission
            // — the same length, at most one character apart.
            let copies = words.indices.filter { j in
                j >= i && shaped[j] && !settled.contains(j) && Self.differByAtMostOne(words[i], words[j])
            }
            settled.formUnion(copies)
            let call = settle(copies.map { words[$0] })
            // Test 2, or a list's word for it (test 4).
            let inContext = copies.count > 1 || copies.contains { isInContext($0, words) }
            guard inContext || isListed(call), !isOwnCall(call), !found.contains(call) else { continue }
            found.append(call)
        }
        // Test 4: a listed call inside garbage. A word built like a call is
        // not garbage — a listed call inside it (K5ZD in KK5ZD) is another
        // station.
        for (i, word) in words.enumerated() where !shaped[i] && !found.contains(word) {
            for call in listedCalls(word) where call.count >= 4 && !isOwnCall(call) && !found.contains(call) {
                found.append(call)
            }
        }
        return found
    }

    /// Several copies of one call settled into one: a copy a list knows if
    /// there is one (the commonest such), else each character by majority,
    /// the first copy's on a tie — kept only if it is still a call.
    private func settle(_ copies: [String]) -> String {
        guard copies.count > 1 else { return copies[0] }
        let listed = copies.filter(isListed)
        if !listed.isEmpty { return Self.commonest(listed) }
        let columns = copies.map(Array.init)
        let voted = String(columns[0].indices.map { k in Self.commonest(columns.map { $0[k] }) })
        return isShapedCall(voted) && entity(voted) ? voted : copies[0]
    }

    /// The value seen most often in `values` (not empty); the earliest of
    /// those on a tie.
    private static func commonest<T: Equatable>(_ values: [T]) -> T {
        var best = values[0], bestCount = 0
        for v in values {
            let n = values.filter { $0 == v }.count
            if n > bestCount { best = v; bestCount = n }
        }
        return best
    }

    /// Next to a CQ word, or followed by something shaped like the exchange.
    private func isInContext(_ i: Int, _ words: [String]) -> Bool {
        if i > 0, cqWords.contains(words[i - 1]) { return true }
        guard i + 1 < words.count else { return false }
        return cqWords.contains(words[i + 1]) || Self.isExchangeShaped(words[i + 1])
    }

    private func isOwnCall(_ call: String) -> Bool {
        !myCall.isEmpty && (call == myCall || call.split(separator: "/").contains { $0 == myCall })
    }

    // MARK: Shape

    /// A base call — a one- or two-character prefix (letters, or a letter
    /// and a digit either way round) or a figure and two letters (`3DA0RU`),
    /// one or two digits, one to four letters — with a portable part of one
    /// to four letters or figures before it, after it, or both
    /// (`VE3/W1AW/P`). The figure-and-two-letters prefix is never a report
    /// with cut figures (`[1-5]NN`), so `5NN5NN` and `5NN1TX` are not calls;
    /// a real 5N call (`5N9XYZ`) is one through the two-character prefix.
    private func isShapedCall(_ word: String) -> Bool {
        let parts = word.split(separator: "/", omittingEmptySubsequences: false)
        guard parts.count <= 3, let base = parts.firstIndex(where: Self.isBaseCall) else { return false }
        return parts.indices.allSatisfy { k in
            k == base || (1...4).contains(parts[k].count)
                && parts[k].allSatisfy { $0.isASCII && ($0.isUppercase || $0.isNumber) }
        }
    }

    // Compiled once: the finder runs on the main actor for every word of
    // every update, up to four times a second.
    private static let baseCallPattern = pattern(#"^([A-Z]{1,2}|[A-Z][0-9]|[0-9][A-Z]|(?![1-5]NN)[0-9][A-Z]{2})[0-9]{1,2}[A-Z]{1,4}$"#)
    private static let exchangePattern = pattern(#"^([0-9]{1,4}|[1-5][0-9N]{2})$"#)

    private static func pattern(_ source: String) -> NSRegularExpression {
        // The two literals above are valid; a typo in one fails every test.
        try! NSRegularExpression(pattern: source)
    }

    private static func matches(_ pattern: NSRegularExpression, _ text: some StringProtocol) -> Bool {
        let s = String(text)
        return pattern.firstMatch(in: s, range: NSRange(s.startIndex..., in: s)) != nil
    }

    private static func isBaseCall(_ part: Substring) -> Bool {
        matches(baseCallPattern, part)
    }

    /// A report or a number: digits, or a report with cut figures (`5NN`).
    private static func isExchangeShaped(_ word: String) -> Bool {
        matches(exchangePattern, word)
    }

    private static func differByAtMostOne(_ a: String, _ b: String) -> Bool {
        guard a.count == b.count else { return false }
        return zip(a, b).filter { $0 != $1 }.count <= 1
    }
}
