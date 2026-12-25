import Foundation

/// One change to a shared log: a contact as it now stands, or its deletion.
struct TeamOperation: Codable, Equatable, Sendable {
    let id: UUID
    let stamp: TeamStamp
    /// Nil for a deletion.
    let row: QSO?
}

/// What a batch of a peer's operations changes in this log.
struct TeamMerge: Equatable, Sendable {
    var added: [QSO] = []
    var updated: [QSO] = []
    var removed: Set<UUID> = []

    var isEmpty: Bool { added.isEmpty && updated.isEmpty && removed.isEmpty }
}

/// A shared log's memory of who changed what last: a stamp per contact,
/// deleted ones included. The contacts themselves stay in `ContestLog.qsos`;
/// this is only what two copies of a log need to agree.
///
/// The later stamp wins, for an edit and a deletion alike, so any two logs
/// that have exchanged everything they hold are equal whatever order it
/// arrived in. Pure: no clock, no network.
///
/// Stored in the log file as the optional `team` block — absent from every log
/// that was never shared.
struct TeamLedger: Codable, Equatable, Sendable {
    /// Whether the operator has this log shared. The stamps are kept while it
    /// is off, so edits made meanwhile still count when it is turned on again.
    var isShared: Bool
    /// Which log this is, wherever its file goes (`TeamFile`): two operators'
    /// own logs of one contest may well have the same name in the same folder.
    private(set) var logID: String?
    private(set) var live: [UUID: TeamStamp]
    private(set) var deleted: [UUID: TeamStamp]
    /// The highest stamp seen, here or from a peer.
    private(set) var high: TeamStamp?
    /// Every stamp held, hashed and combined so that order cannot matter —
    /// kept as they change, because every status sent and received reads it.
    private var sum: UInt64 = 0

    init(isShared: Bool = false) {
        self.isShared = isShared
        live = [:]
        deleted = [:]
        high = nil
    }

    /// The one place a stamp is written.
    private mutating func set(_ id: UUID, _ stamp: TeamStamp, isDeleted: Bool) {
        if let old = live.removeValue(forKey: id) { sum ^= Self.hash(id, old, isDeleted: false) }
        if let old = deleted.removeValue(forKey: id) { sum ^= Self.hash(id, old, isDeleted: true) }
        if isDeleted { deleted[id] = stamp } else { live[id] = stamp }
        sum ^= Self.hash(id, stamp, isDeleted: isDeleted)
    }

    // MARK: Changes made here

    private mutating func tick(now: Date, station: String) -> TeamStamp {
        let ms = TeamStamp.milliseconds(now)
        let next: TeamStamp
        if let high, high.ms >= ms {
            next = TeamStamp(ms: high.ms, counter: high.counter + 1, station: station)
        } else {
            next = TeamStamp(ms: ms, station: station)
        }
        high = next
        return next
    }

    private mutating func observe(_ stamp: TeamStamp) {
        if high.map({ $0 < stamp }) ?? true { high = stamp }
    }

    /// Record a change this Mac made and return what to tell the others.
    mutating func record(_ change: QSOChange, now: Date, station: String) -> [TeamOperation] {
        switch change {
        case .added(let rows):
            return rows.map { put($0, now: now, station: station) }
        case .replaced(let pairs):
            return pairs.map { put($0.new, now: now, station: station) }
        case .removed(let rows):
            return rows.map { drop($0.id, now: now, station: station) }
        }
    }

    private mutating func put(_ row: QSO, now: Date, station: String) -> TeamOperation {
        let stamp = tick(now: now, station: station)
        set(row.id, stamp, isDeleted: false)
        return TeamOperation(id: row.id, stamp: stamp, row: row)
    }

    private mutating func drop(_ id: UUID, now: Date, station: String) -> TeamOperation {
        let stamp = tick(now: now, station: station)
        set(id, stamp, isDeleted: true)
        return TeamOperation(id: id, stamp: stamp, row: nil)
    }

    /// Settle which log this is, the first time it is shared. A log with
    /// contacts is known by its first, so that a file open on two Macs before
    /// either shared it is still seen to be one.
    mutating func identify(rows: [QSO]) {
        guard logID == nil else { return }
        let first = rows.min { ($0.timestampUTC, $0.id.uuidString) < ($1.timestampUTC, $1.id.uuidString) }
        logID = (first?.id ?? UUID()).uuidString
    }

    /// Bring the stamps into line with the contacts the log actually holds —
    /// when it is first shared, and each time it is shared again.
    ///
    /// A contact with no stamp gets its own time as one, not the present: a
    /// copy of the log that has edited it since must win. One this ledger
    /// thinks is live but the log lacks was deleted, and the reverse restored.
    mutating func reconcile(rows: [QSO], now: Date, station: String) {
        let present = Set(rows.map(\.id))
        for id in live.keys where !present.contains(id) {
            _ = drop(id, now: now, station: station)
        }
        for row in rows where live[row.id] == nil {
            if deleted[row.id] != nil {
                _ = put(row, now: now, station: station)
            } else {
                let stamp = TeamStamp(ms: TeamStamp.milliseconds(row.timestampUTC), station: station)
                set(row.id, stamp, isDeleted: false)
                observe(stamp)
            }
        }
    }

    // MARK: Changes from a peer

    /// Take a peer's operations. Only those later than what is held here
    /// change anything; the rest are already known.
    mutating func merge(_ operations: [TeamOperation]) -> TeamMerge {
        var rows: [UUID: QSO] = [:]
        var added: [UUID] = []
        var updated: [UUID] = []
        var removed: Set<UUID> = []
        // Whether the log held the contact before this batch.
        var wasLive: [UUID: Bool] = [:]
        for operation in operations {
            // A row under another contact's id would corrupt both.
            if let row = operation.row, row.id != operation.id { continue }
            let id = operation.id
            if let known = live[id] ?? deleted[id], known >= operation.stamp { continue }
            observe(operation.stamp)
            let before = wasLive[id] ?? (live[id] != nil)
            wasLive[id] = before
            if let row = operation.row {
                set(id, operation.stamp, isDeleted: false)
                removed.remove(id)
                if rows.updateValue(row, forKey: id) == nil {
                    if before { updated.append(id) } else { added.append(id) }
                }
            } else {
                set(id, operation.stamp, isDeleted: true)
                rows[id] = nil
                added.removeAll { $0 == id }
                updated.removeAll { $0 == id }
                if before { removed.insert(id) }
            }
        }
        return TeamMerge(added: added.compactMap { rows[$0] },
                         updated: updated.compactMap { rows[$0] },
                         removed: removed)
    }

    // MARK: Catching up

    /// Every stamp held, deletions included — what a peer needs in order to
    /// work out what this log is missing.
    var digest: [String: TeamStamp] {
        var out: [String: TeamStamp] = [:]
        out.reserveCapacity(live.count + deleted.count)
        for (id, stamp) in live { out[id.uuidString] = stamp }
        for (id, stamp) in deleted { out[id.uuidString] = stamp }
        return out
    }

    /// What this log holds that the owner of `digest` lacks, or has an older
    /// version of — oldest change first.
    func operations(missingFrom digest: [String: TeamStamp], rows: [QSO]) -> [TeamOperation] {
        func isNews(_ id: UUID, _ stamp: TeamStamp) -> Bool {
            digest[id.uuidString].map { $0 < stamp } ?? true
        }
        var out: [TeamOperation] = []
        for row in rows {
            guard let stamp = live[row.id], isNews(row.id, stamp) else { continue }
            out.append(TeamOperation(id: row.id, stamp: stamp, row: row))
        }
        for (id, stamp) in deleted where isNews(id, stamp) {
            out.append(TeamOperation(id: id, stamp: stamp, row: nil))
        }
        return out.sorted { $0.stamp < $1.stamp }
    }

    /// One short value two logs share exactly when they hold the same
    /// contacts at the same versions.
    var fingerprint: String {
        "\(live.count)/\(deleted.count)/\(String(sum, radix: 16))"
    }

    /// FNV-1a, 64 bits: `Hasher` is seeded per process, so two Macs would
    /// never agree.
    private static func hash(_ id: UUID, _ stamp: TeamStamp, isDeleted: Bool) -> UInt64 {
        var h: UInt64 = 0xcbf2_9ce4_8422_2325
        for byte in "\(id.uuidString)\(isDeleted ? "-" : "+")\(stamp)".utf8 {
            h ^= UInt64(byte)
            h &*= 0x0000_0100_0000_01b3
        }
        return h
    }

    // MARK: Codable — ids as keys, so the file stays readable

    private enum CodingKeys: String, CodingKey { case isShared, logID, live, deleted, high }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        isShared = try c.decodeIfPresent(Bool.self, forKey: .isShared) ?? false
        logID = try c.decodeIfPresent(String.self, forKey: .logID)
        live = Self.byID(try c.decodeIfPresent([String: TeamStamp].self, forKey: .live) ?? [:])
        deleted = Self.byID(try c.decodeIfPresent([String: TeamStamp].self, forKey: .deleted) ?? [:])
        high = try c.decodeIfPresent(TeamStamp.self, forKey: .high)
        for (id, stamp) in live { sum ^= Self.hash(id, stamp, isDeleted: false) }
        for (id, stamp) in deleted { sum ^= Self.hash(id, stamp, isDeleted: true) }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(isShared, forKey: .isShared)
        try c.encodeIfPresent(logID, forKey: .logID)
        try c.encode(Self.byName(live), forKey: .live)
        if !deleted.isEmpty { try c.encode(Self.byName(deleted), forKey: .deleted) }
        try c.encodeIfPresent(high, forKey: .high)
    }

    private static func byID(_ map: [String: TeamStamp]) -> [UUID: TeamStamp] {
        Dictionary(map.compactMap { key, value in UUID(uuidString: key).map { ($0, value) } }, uniquingKeysWith: max)
    }

    private static func byName(_ map: [UUID: TeamStamp]) -> [String: TeamStamp] {
        Dictionary(uniqueKeysWithValues: map.map { ($0.key.uuidString, $0.value) })
    }
}
