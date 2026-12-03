import Foundation

/// Which call is this? — for a log operated under an event callsign.
///
/// A special event log has two: the callsign on the air (W1AW/5), which the
/// log's `station.callsign` has always been and still is, and the operator
/// behind it (KE5CW), kept in the station's `operators` field — the one
/// Cabrillo's `OPERATORS:` already reads. Everything that must not confuse
/// the two asks here, so no view and no exporter decides for itself: the
/// ADIF `OPERATOR`, the cluster login, the spot poster, the profile Contest
/// Setup remembers, and whether the operator's own logbook hears about it.
///
/// A contest opts in with `eventStation`; for every other contest each
/// answer is what it was before this existed. Spec:
/// docs/superpowers/specs/2026-12-03-special-event-station-design.md.
enum EventStation {

    // MARK: The operator

    /// The operator's call: the first call in `operators` — split on spaces
    /// and commas, the `@` host station passed over — or the callsign when
    /// that field names nobody. One operator per log; a list's first entry
    /// is who the ADIF credits.
    static func operatorCall(_ station: StationProfile) -> String {
        (namedOperator(station) ?? station.callsign.trimmingCharacters(in: .whitespaces)).uppercased()
    }

    /// The first call the `operators` field actually names, if it names one.
    /// `@` marks the host station (Cabrillo's `OPERATORS: K5ZD @K1TTT`), and
    /// a host is a station, not a person: an entry that starts with the
    /// mark is passed over wherever it sits, and one run together with it
    /// (`KE5CW@W5XYZ`) is the call before the mark.
    private static func namedOperator(_ station: StationProfile) -> String? {
        station.operators
            .split(whereSeparator: { $0 == " " || $0 == "," || $0 == "\t" })
            .map { String($0.prefix { $0 != "@" }) }
            .first { !$0.isEmpty }
    }

    /// Whether an event log has what makes it one: a callsign on the air
    /// and an operator behind it. Contest Setup's Save waits for both —
    /// without the operator the ADIF would credit the event call as the
    /// person.
    static func hasBothCalls(_ station: StationProfile) -> Bool {
        !station.callsign.trimmingCharacters(in: .whitespaces).isEmpty
            && namedOperator(station) != nil
    }

    /// The call a person signs in and spots as: the operator's in an event
    /// log, the station callsign everywhere else.
    static func loginCall(log: ContestLog, contest: ContestDefinition?) -> String {
        guard contest?.eventStation == true else {
            return log.station.callsign.trimmingCharacters(in: .whitespaces).uppercased()
        }
        return operatorCall(log.station)
    }

    // MARK: Crossing into and out of an event log in Contest Setup

    /// Choosing an event contest for a log that opened as yourself: your
    /// call becomes the operator and the callsign is cleared for the
    /// event's. So is a callsign that is the named operator's own — many
    /// profiles list the operator in Operators as well. A log whose
    /// callsign is somebody else's than its operator's is left alone: it
    /// may already be the event's.
    static func entering(_ station: StationProfile) -> StationProfile {
        var copy = station
        if station.operators.trimmingCharacters(in: .whitespaces).isEmpty {
            copy.operators = station.callsign
            copy.callsign = ""
        } else if namedOperator(station)?.uppercased()
                    == station.callsign.trimmingCharacters(in: .whitespaces).uppercased() {
            copy.callsign = ""
        }
        return copy
    }

    /// Choosing some other contest after all. `before` is the station as
    /// it stood when Setup crossed into the event log: its two calls come
    /// back exactly — looking and going back changes nothing, whatever was
    /// in Operators — and anything else typed meanwhile is kept.
    ///
    /// With no `before` (the log was an event log when Setup opened) the
    /// operator comes back as the callsign, so the log is not left holding
    /// an event call — or no call — under a party; with no operator named
    /// there is nothing to restore, and what was typed stays.
    static func leaving(_ station: StationProfile, restoring before: StationProfile? = nil) -> StationProfile {
        var copy = station
        if let before {
            copy.callsign = before.callsign
            copy.operators = before.operators
            return copy
        }
        guard !station.operators.trimmingCharacters(in: .whitespaces).isEmpty else { return station }
        copy.callsign = operatorCall(station)
        copy.operators = ""
        return copy
    }

    // MARK: What Setup may remember

    /// The profile to remember after saving an event log's Setup: this
    /// station's facts — grid, county, zones, address — under the identity
    /// remembered before, so the next log opens as the operator and never
    /// as the event. With nothing remembered yet, the operator is the
    /// callsign.
    static func profileToRemember(_ station: StationProfile, previous: StationProfile?) -> StationProfile {
        var copy = station
        if let previous {
            copy.callsign = previous.callsign
            copy.operators = previous.operators
        } else {
            copy.callsign = operatorCall(station)
            copy.operators = ""
        }
        return copy
    }

    // MARK: The operator's own logbook

    /// Whether this log's contacts go to the operator's logbook. An event
    /// log's belong to the event's callsign — its coordinator uploads them —
    /// so they stay out unless the log's own switch says otherwise. Every
    /// other log: yes, as always (the app-wide setting still governs).
    static func broadcasts(log: ContestLog, contest: ContestDefinition?) -> Bool {
        guard contest?.eventStation == true else { return true }
        return log.sendsToLogbook
    }

    // MARK: Cluster tag and file names

    /// The first word of a cluster spot's remarks from this log: the event's
    /// name for an event log — nothing when it has none, since the contest's
    /// own identifier tells a cluster reader nothing — and the contest's
    /// identifier for any other contest.
    static func clusterTag(log: ContestLog, contest: ContestDefinition) -> String? {
        guard contest.eventStation else { return contest.cabrillo.contest }
        let name = log.eventName.trimmingCharacters(in: .whitespaces)
        return name.isEmpty ? nil : name
    }

    /// `text` with nothing a file name cannot hold: a portable call's or an
    /// event name's `/` becomes `-`, the rule saved log names already follow.
    static func fileNameSafe(_ text: String) -> String {
        text.replacingOccurrences(of: "/", with: "-")
    }
}
