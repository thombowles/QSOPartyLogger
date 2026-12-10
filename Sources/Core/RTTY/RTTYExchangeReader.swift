import Foundation

/// What exchange the words heard after a station's call hold (design
/// 2026-12-09, "Exchange"): each word matched to the contest's received
/// elements, in the form's spec order, and read the way the entry row reads
/// a typed value (`ExchangeValidator`). Where an element is numeric and a
/// word fits nothing as heard, its letters are read as their figure-shift
/// twins — "TOO" is the 599 a station sent while the receiver was in
/// letters.
///
/// Pure.
enum RTTYExchangeReader {

    /// Words around an exchange that are never part of it.
    static let pleasantries: Set<String> = [
        "TU", "TNX", "TKS", "QSL", "R", "RR", "DE", "CQ", "TEST", "GL", "ES",
        "AGN", "QRZ", "QRZ?", "NR", "BK", "K", "KN", "SK", "UR", "FB", "PSE",
    ]

    /// The sign-off — and a number a station may send. Read as a value only
    /// while the exchange is under way: after a report has been read and
    /// before anything else has, a DX station's "599 73 73" is its number 73.
    /// Before a report, or once a state or number is in, it is a sign-off.
    static let signOff = "73"

    /// The elements whose values are figures, and so may arrive as letters.
    static let numericKinds: Set<ExchangeElement.Kind> = [.rst, .serial, .cqZone, .ituZone, .check, .power]

    /// Words heard after `call`, matched to the form's received elements.
    /// Keyed by element id — the key of the entry row's values and of
    /// `QSO.rcvd` — with each value as the row would store it. Each element
    /// takes the first word that fits it; a value heard again (the report
    /// sent twice) fills nothing else. `workedSide`, when known, limits the
    /// elements to those that side sends.
    static func read(words: [String], form: ContestEntryForm, workedSide: String? = nil) -> [String: String] {
        let fields = form.all.filter { $0.kind != .callEcho && form.applies($0, workedSide: workedSide) }
        var values: [String: String] = [:]
        for raw in words {
            let word = raw.trimmingCharacters(in: .whitespaces).uppercased()
            guard !word.isEmpty, !pleasantries.contains(word) else { continue }
            if word == signOff {
                let reportRead = fields.contains { $0.kind == .rst && values[$0.id] != nil }
                let restRead = fields.contains { $0.kind != .rst && values[$0.id] != nil }
                guard reportRead, !restRead else { continue }
            }
            let open = fields.filter { values[$0.id] == nil }
            // As heard first; then, for a numeric element, as its figures.
            let fit = first(open, word, form: form, values: values)
                ?? figures(of: word).flatMap { first(open.filter { numericKinds.contains($0.kind) }, $0, form: form, values: values) }
            if let fit { values[fit.id] = fit.value }
        }
        return values
    }

    /// The first of `fields` that `word` fits, and its value — unless that
    /// value has been read already.
    private static func first(_ fields: [ContestEntryForm.Field], _ word: String, form: ContestEntryForm,
                              values: [String: String]) -> (id: String, value: String)? {
        for field in fields {
            guard let value = value(of: word, for: field, form: form) else { continue }
            return values.values.contains(value) ? nil : (field.id, value)
        }
        return nil
    }

    /// `word` read as `field`'s value, or nil if it does not fit.
    private static func value(of word: String, for field: ContestEntryForm.Field, form: ContestEntryForm) -> String? {
        // RTTY sends figures, never CW's cut numbers: the validator folds N,
        // T and A into 9, 0 and 1 for a typed report, which would read "AN"
        // or "AA" off the air as one. Only figures are a report here; a
        // report sent in letters reaches this as its figures (`figures`).
        if field.kind == .rst, !word.allSatisfy(\.isNumber) { return nil }
        guard let element = form.contest.exchange.first(where: { $0.id == field.id }),
              case .success(let accepted) = ExchangeValidator.validate(word, element: element, contest: form.contest, side: form.side),
              accepted.count == 1 else { return nil }
        let value = accepted[0]
        // A report off the air is readability 1–5 and strength (and tone)
        // 1–9: "73" or "42" is not one.
        if field.kind == .rst {
            let digits = value.compactMap(\.wholeNumberValue)
            guard (1...5).contains(digits[0]), digits.dropFirst().allSatisfy({ $0 >= 1 }) else { return nil }
        }
        return value
    }

    /// `word` with every letter read as its figure-shift twin, if all of it
    /// then is figures and some of it was letters.
    private static func figures(of word: String) -> String? {
        var out = ""
        var changed = false
        for character in word {
            if character.isNumber {
                out.append(character)
            } else if let twin = Baudot.figuresTwin(of: String(character)), twin.allSatisfy(\.isNumber) {
                out += twin
                changed = true
            } else {
                return nil
            }
        }
        return changed ? out : nil
    }
}
