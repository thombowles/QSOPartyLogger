import Foundation

/// Whether two logs may become one. Symmetric: both stations reach the same
/// answer from the same two hellos.
enum TeamCompatibility {
    /// Two logs of one contest whose contacts lie further apart than this are
    /// two years' logs, not one team's.
    static let maximumGap: TimeInterval = 14 * 86_400

    /// Why they may not, in the operator's words; nil when they may.
    static func refusal(mine: TeamHello, theirs: TeamHello) -> String? {
        if mine.version != theirs.version {
            return theirs.version > mine.version
                ? "runs a newer version of the app (\(theirs.appVersion)) — update this Mac"
                : "runs an older version of the app (\(theirs.appVersion)) — update that Mac"
        }
        if mine.contestID != theirs.contestID {
            return "is in \(theirs.contestName), not \(mine.contestName)"
        }
        let ours = fold(mine.callsign), other = fold(theirs.callsign)
        if ours.isEmpty { return "is waiting: this log has no callsign yet — set it in Contest Setup" }
        if other.isEmpty { return "has no callsign in its log yet" }
        if ours != other { return "is logging as \(other), not \(ours)" }
        if let mineFirst = mine.firstContact, let mineLast = mine.lastContact,
           let theirFirst = theirs.firstContact, let theirLast = theirs.lastContact {
            let gap = max(theirFirst.timeIntervalSince(mineLast), mineFirst.timeIntervalSince(theirLast))
            if gap > maximumGap {
                return "holds contacts from another time (\(day(theirFirst)) to \(day(theirLast))) — a different log"
            }
        }
        if let setup = mine.setup, let other = theirs.setup {
            return TeamSetup.difference(mine: setup, theirs: other, in: ContestCatalog.contest(id: mine.contestID))
        }
        return nil
    }

    private static func fold(_ call: String) -> String {
        call.trimmingCharacters(in: .whitespaces).uppercased()
    }

    private static func day(_ date: Date) -> String {
        let f = DateFormatter()
        f.dateFormat = "yyyy-MM-dd"
        f.timeZone = TimeZone(identifier: "UTC")
        f.locale = Locale(identifier: "en_US_POSIX")
        return f.string(from: date)
    }
}

/// Whether a log that was shared when it was last open shares itself again.
/// An old one opened for a look must not pour itself into a team's empty log.
enum TeamResume {
    static let maximumAge: TimeInterval = 3 * 86_400

    static func isAutomatic(lastContact: Date?, now: Date) -> Bool {
        guard let lastContact else { return true }
        return now.timeIntervalSince(lastContact) <= maximumAge
    }
}

/// Serial numbers taken so that no two stations send the same one.
///
/// Each station holds one number and says so. An idle station's number floats
/// to the lowest free one; once a call is in the entry row it stays put,
/// because it may have been sent.
enum TeamSerials {
    struct Held: Equatable, Sendable {
        var number: Int
        var station: String
        var isInUse: Bool
    }

    /// The number this station should hold.
    /// - Parameters:
    ///   - logNext: one past the highest number in the shared log.
    ///   - held: what this station holds now; nil after logging with it.
    ///   - isInUse: a contact is under way here.
    static func number(logNext: Int, held: Int?, isInUse: Bool, station: String, others: [Held]) -> Int {
        if isInUse, let held { return held }
        // Between two idle stations the lower id takes the lower number, so
        // both reach the same answer without asking.
        let taken = Set(others.filter { $0.isInUse || $0.station < station }.map(\.number))
        var number = logNext
        while taken.contains(number) { number += 1 }
        return number
    }
}

/// The code that versions 1.15 to 1.17 asked for. Since then any Mac in the same
/// contest under the same station callsign may join (Tom, 2027-01-01), and every
/// copy uses this one, so that an older copy given it can still join. The source
/// is public: it keeps nobody out and hides nothing.
enum TeamCode {
    /// As those versions compared it, without the dash.
    static let everyone = "KE5CWLOG"
    /// As it is typed there.
    static let display = "KE5C-WLOG"
}
