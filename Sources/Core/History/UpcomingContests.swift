import Foundation

/// One row of the dashboard's upcoming list.
struct UpcomingContest: Equatable, Sendable, Identifiable {
    enum DateSource: Equatable, Sendable {
        /// Sponsor-verified `PartyDefinition.schedule` — always wins.
        case partyDefinition
        /// The challenge's calendar (display data for contests this app has
        /// no definition for; the UI labels it).
        case challengeCalendar
    }

    let name: String
    let partyID: String?
    let windows: [PartyDefinition.ScheduleWindow]
    let nextWindow: PartyDefinition.ScheduleWindow
    let isLive: Bool
    let dateSource: DateSource
    let isApproved: Bool
    let enteredThisYear: Bool

    var id: String { name }
}

enum UpcomingContests {
    /// Remaining contests as of `now`, soonest next-window first. Installed
    /// parties (bundled or user) supply their own schedules, and so do the
    /// contests no party lowers into (`contests` — ARRL DX, Sweepstakes,
    /// Field Day), from the same sponsor-verified `schedule`; calendar rows
    /// cover the rest, deduplicated by party id *and* by contest name — so the
    /// calendar's known-wrong NJQP date can never shadow the sponsor's.
    static func upcoming(
        now: Date,
        parties: [PartyDefinition],
        contests: [ContestDefinition] = [],
        calendar: ChallengeCalendar?,
        records: [ContestRecord]
    ) -> [UpcomingContest] {
        var claimedNames = Set<String>()
        var claimedIDs = Set<String>()
        var out: [UpcomingContest] = []
        let enteredKeys = Set(records.map { "\($0.partyID)|\($0.year)" })

        for party in parties {
            // A weekly contest has no year of dates to list: its row carries
            // the sessions still to come this week, the next one first.
            let weekly = !party.weeklySessions.isEmpty && (party.schedule ?? []).isEmpty
            guard let schedule = party.scheduleWindows(around: now)?.filter({ !weekly || $0.end > now }),
                  !schedule.isEmpty else { continue }
            // A party with a definition owns its row outright: even when its
            // windows have all passed, the calendar must not resurrect it.
            // Claim by id as well as name — the challenge spells two approved
            // contests differently than their sponsors do (Maryland/DC,
            // Washington State Salmon Run), and both spellings are sourced,
            // so name alone let those list twice. Matching `isApproved` and
            // `ChallengeStanding`, the id is authoritative and the name is the
            // fallback for a user party the generated mapping never saw.
            claimedNames.insert(party.name.lowercased())
            claimedIDs.insert(party.id)
            let windows = schedule.sorted { $0.start < $1.start }
            guard let next = windows.first(where: { $0.end > now }) else { continue }
            let isApproved = calendar.map {
                $0.contest(partyID: party.id) != nil || $0.contest(named: party.name) != nil
            } ?? false
            out.append(UpcomingContest(
                name: party.name,
                partyID: party.id,
                windows: windows,
                nextWindow: next,
                isLive: next.start <= now,
                dateSource: .partyDefinition,
                isApproved: isApproved,
                enteredThisYear: enteredKeys.contains("\(party.id)|\(next.start.utcYear)")
            ))
        }

        // A contest that is its own exchange spec, with dates of its own. A
        // party of the same id has already taken the row; one with no dated
        // schedule (POTA, a special event) has none to show.
        for contest in contests where !claimedIDs.contains(contest.id) {
            guard let schedule = contest.schedule, !schedule.isEmpty else { continue }
            claimedNames.insert(contest.name.lowercased())
            claimedIDs.insert(contest.id)
            let windows = schedule.sorted { $0.start < $1.start }
            guard let next = windows.first(where: { $0.end > now }) else { continue }
            let isApproved = calendar.map {
                $0.contest(partyID: contest.id) != nil || $0.contest(named: contest.name) != nil
            } ?? false
            out.append(UpcomingContest(
                name: contest.name,
                partyID: contest.id,
                windows: windows,
                nextWindow: next,
                isLive: next.start <= now,
                dateSource: .partyDefinition,
                isApproved: isApproved,
                enteredThisYear: enteredKeys.contains("\(contest.id)|\(next.start.utcYear)")
            ))
        }

        for contest in calendar?.approvedContests ?? []
        where !claimedNames.contains(contest.name.lowercased())
            && !(contest.partyID.map(claimedIDs.contains) ?? false) {
            guard let next = contest.windows.first(where: { $0.end > now }) else { continue }
            out.append(UpcomingContest(
                name: contest.name,
                partyID: nil,
                windows: contest.windows,
                nextWindow: next,
                isLive: next.start <= now,
                dateSource: .challengeCalendar,
                isApproved: true,
                enteredThisYear: false
            ))
        }

        return out.sorted {
            if $0.nextWindow.start != $1.nextWindow.start {
                return $0.nextWindow.start < $1.nextWindow.start
            }
            return $0.name < $1.name
        }
    }
}
