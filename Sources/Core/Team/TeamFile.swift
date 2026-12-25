import CryptoKit
import Foundation

/// The file a shared log is kept in, for a teammate to recognise as its own.
///
/// iCloud Drive makes it easy to open one file on two Macs. Each then writes
/// the whole log over the other's, and macOS stops the operator with "could
/// not be autosaved. The file has been changed by another application" (Tom's
/// first two-Mac trial, 2026-12-24). The link keeps the two logs in step, so
/// the file must not be shared as well: one of the two takes its own.
struct TeamFile: Codable, Equatable, Sendable {
    /// The log and where it is synced, hashed: a teammate need not learn how
    /// this operator names folders.
    var id: String
    /// When this Mac began sharing it, milliseconds since 1970.
    var since: Int64

    /// Nil for a file only this Mac can have open.
    init?(logID: String?, path: String?, since: Int64) {
        guard let logID, let path else { return nil }
        id = SHA256.hash(data: Data("\(logID)|\(path)".utf8)).prefix(8).map { String(format: "%02x", $0) }.joined()
        self.since = since
    }

    /// Where a file is, as every Mac it is synced to would say it; nil for one
    /// that is not synced. Home folders differ in name from Mac to Mac.
    static func syncedPath(_ path: String, isInICloud: Bool, isOnServer: Bool) -> String? {
        let parts = path.split(separator: "/", omittingEmptySubsequences: true)
        if isOnServer { return parts.joined(separator: "/") }
        guard parts.count > 2, parts[0] == "Users" else { return nil }
        let inHome = parts.dropFirst(2)
        guard isInICloud || inHome.starts(with: ["Library", "CloudStorage"]) else { return nil }
        return inHome.joined(separator: "/")
    }

    /// Whether this Mac is the one to take a file of its own: the one that
    /// came later, so the station already operating is left alone. Both sides
    /// work it out from the same two values, so exactly one does.
    static func yields(mine: TeamHello, to theirs: TeamHello) -> Bool {
        guard let a = mine.file, let b = theirs.file, a.id == b.id else { return false }
        return (a.since, mine.stationID) > (b.since, theirs.stationID)
    }
}
