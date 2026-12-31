import Foundation

/// When the app may look for its own update, and what it says about one.
/// Pure, so the rule that matters — never while operating — is a test.
///
/// Design: docs/superpowers/specs/2026-12-22-in-place-updates-design.md
enum UpdatePolicy {
    /// One open log, as far as this rule cares.
    struct OpenLog: Equatable, Sendable {
        var windows: [PartyDefinition.ScheduleWindow]
        var lastContact: Date?
    }

    /// An update waiting on the operator. Neither state ever opens a window.
    enum Pending: Equatable, Sendable {
        /// Downloaded and checked; it replaces the app when it next quits.
        case installsOnQuit(version: String)
        /// Found, but it cannot be installed unasked — the Mac wants an
        /// administrator's password for this copy, say.
        case available(version: String)

        var notice: String {
            switch self {
            case .installsOnQuit(let version): "Version \(version) installs when you quit"
            case .available(let version): "Version \(version) is available — Check for Updates (⌥⌘U)"
            }
        }
    }

    static let checkInterval: TimeInterval = 24 * 60 * 60
    /// A POTA outing and a special event log have no contest window, so a
    /// contact this recent is what says the operator is at it.
    static let recentContact: TimeInterval = 2 * 60 * 60

    static func isOperating(radioConnected: Bool, logs: [OpenLog], now: Date) -> Bool {
        radioConnected || logs.contains { log in
            log.windows.contains { $0.start <= now && now < $0.end }
                || log.lastContact.map { abs(now.timeIntervalSince($0)) < recentContact } == true
        }
    }

    /// Each time the app opens, and once a day while it stays open; never
    /// while operating, and not again once an update is waiting. A last check
    /// in the future is a clock that was wrong then, not a reason to stop
    /// looking.
    static func shouldCheck(
        lastCheck: Date?, now: Date, isOperating: Bool, pending: Pending?, startupCheckDue: Bool = false
    ) -> Bool {
        guard !isOperating, pending == nil else { return false }
        if startupCheckDue { return true }
        guard let lastCheck, lastCheck <= now else { return true }
        return now.timeIntervalSince(lastCheck) >= checkInterval
    }
}
