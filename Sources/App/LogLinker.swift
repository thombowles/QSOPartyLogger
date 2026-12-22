import Foundation
import os

/// Keeps one on-air contact in step across the open logs.
///
/// With one log open in-state and others out-of-state, a contact logged in an
/// out-of-state log is copied — as its state — into every open in-state log
/// that can take it (`ContactCopy` decides), and the copy follows its
/// original: delete or undo the original and the copy goes; correct the call,
/// band, mode, time or report in either log and the other is corrected.
///
/// It listens to the row-change feed every document already reports
/// (`LogDocument.qsoObserver` — the same one RUMlogNG sending uses), so undo
/// and redo arrive through it with no code of their own. An original and its
/// copy are tied by a shared `QSO.groupID`; nothing else records the link, so
/// it survives closing and reopening both logs.
///
/// **Every change made here in another document passes `undoManager: nil`.**
/// ⌘Z in a tab undoes what was done in that tab and nothing the linker put
/// there; the originating tab's undo and redo carry the copy with them. The
/// receiving window is told to keep the change (`keep`) instead — saving does
/// not depend on undo.
///
/// Design: docs/superpowers/specs/2026-12-02-linked-contest-copies-design.md
@MainActor
final class LogLinker {
    static let shared = LogLinker()

    private struct Entry {
        weak var document: LogDocument?
        let keep: @MainActor () -> Void
        let notify: @MainActor (String?) -> Void
    }

    /// Another open log, resolved for the length of one change.
    private struct Peer {
        let document: LogDocument
        let party: PartyDefinition
        let keep: @MainActor () -> Void
        var label: String { LogDocument.contestShortLabel(partyID: document.log.partyID) }
    }

    private var entries: [Entry] = []
    /// Set around every mutation made here: those come back through the feed
    /// and must not be acted on again.
    private var applying = false
    /// Copies the linker itself took out because an edit to the original
    /// disqualified them, by receiving document. A later edit that qualifies
    /// again — the undo of that very edit — brings such a copy back. A copy
    /// the operator deleted is never in here, so it stays deleted.
    private var disqualified: [ObjectIdentifier: Set<UUID>] = [:]
    private let isEnabled: @MainActor () -> Bool
    private let log = Logger(subsystem: "org.b5n.QSOPartyLogger", category: "linker")

    /// `isEnabled` is read on every change — the shared linker reads the
    /// operator's setting — and only then: building a linker touches no
    /// settings, so nothing at launch reaches `AppSettings.shared`.
    init(isEnabled: @escaping @MainActor () -> Bool = { AppSettings.shared.copyContactsToInStateLogs }) {
        self.isEnabled = isEnabled
    }

    /// `keep` makes the window save what the linker just changed in
    /// `document`; `notify` shows one line in that window's notice strip.
    func register(
        _ document: LogDocument,
        keep: @escaping @MainActor () -> Void,
        notify: @escaping @MainActor (String?) -> Void
    ) {
        unregister(document)
        entries.append(Entry(document: document, keep: keep, notify: notify))
        log.notice("registered \(LogDocument.contestShortLabel(partyID: document.log.partyID), privacy: .public) — \(self.entries.count) open")
    }

    /// Every log open in a window — `AppUpdater` asks whether any is being
    /// operated.
    var openDocuments: [LogDocument] { entries.compactMap(\.document) }

    func unregister(_ document: LogDocument) {
        let before = entries.count
        entries.removeAll { $0.document == nil || $0.document === document }
        disqualified[ObjectIdentifier(document)] = nil
        if entries.count != before {
            log.notice("unregistered \(LogDocument.contestShortLabel(partyID: document.log.partyID), privacy: .public) — \(self.entries.count) open")
        }
    }

    /// Called from the document's `qsoObserver` with each row change.
    func handle(_ change: QSOChange, in document: LogDocument) {
        guard !applying else { return }
        entries.removeAll { $0.document == nil }
        guard let origin = entries.first(where: { $0.document === document }) else { return }
        // The strip of the tab the change was made in always ends up saying
        // what this change did — which, with copying off, no party, or no
        // other log open, is nothing. A line left over from an earlier
        // contact would claim a copy that was not made.
        var notice: String?
        defer { origin.notify(notice) }
        guard isEnabled(), let party = document.party else { return }
        let peers: [Peer] = entries.compactMap { entry in
            guard let other = entry.document, other !== document, let otherParty = other.party else { return nil }
            return Peer(document: other, party: otherParty, keep: entry.keep)
        }
        guard !peers.isEmpty else { return }

        applying = true
        defer { applying = false }
        notice = switch change {
        case .added(let rows): added(rows, in: document, party: party, peers: peers)
        case .removed(let rows): removed(rows, in: document, party: party, peers: peers)
        case .replaced(let replacements): replaced(replacements, in: document, party: party, peers: peers)
        }
    }

    // MARK: Logged

    private func added(
        _ rows: [QSO], in document: LogDocument, party: PartyDefinition, peers: [Peer]
    ) -> String? {
        let groups = distinctGroups(rows)
        var lines: [String] = []
        for peer in peers {
            var decisions: [ContactCopy.Decision] = []
            for group in groups {
                // Already there: a redo, or the undo of a partial delete.
                guard !peer.document.log.qsos.contains(where: { $0.groupID == group }) else { continue }
                let contact = document.log.qsos.filter { $0.groupID == group }
                let decision = ContactCopy.decide(
                    contact: contact, source: document.log, sourceParty: party,
                    target: peer.document.log, targetParty: peer.party
                )
                if case .copy(let copies, _) = decision {
                    peer.document.append(qsos: copies, undoManager: nil)
                    peer.keep()
                    log.notice("copied \(copies.count) row(s) into \(peer.label, privacy: .public)")
                }
                if decision != .notApplicable { decisions.append(decision) }
            }
            lines.append(contentsOf: Self.lines(for: decisions, label: peer.label))
        }
        return lines.isEmpty ? nil : lines.joined(separator: " · ")
    }

    /// One contact speaks for itself; several are counted.
    private static func lines(for decisions: [ContactCopy.Decision], label: String) -> [String] {
        guard decisions.count > 1 else {
            return decisions.compactMap { ContactCopy.noticeText($0, targetLabel: label) }
        }
        let copied = decisions.filter { if case .copy = $0 { true } else { false } }.count
        let skipped = decisions.count - copied
        var lines: [String] = []
        if copied > 0 { lines.append("Also logged \(copied) contact\(copied == 1 ? "" : "s") in \(label)") }
        if skipped > 0 { lines.append("\(skipped) not copied to \(label)") }
        return lines
    }

    // MARK: Deleted

    private func removed(
        _ rows: [QSO], in document: LogDocument, party: PartyDefinition, peers: [Peer]
    ) -> String? {
        // Deleting a copy leaves its original alone: only a source's
        // deletions travel, and only into hosts.
        guard ContactCopy.isSource(document.log, party: party) else { return nil }
        let gone = Set(distinctGroups(rows).filter { group in
            !document.log.qsos.contains { $0.groupID == group }
        })
        guard !gone.isEmpty else { return nil }
        for peer in peers { disqualified[ObjectIdentifier(peer.document)]?.subtract(gone) }
        for peer in peers where ContactCopy.isHost(peer.document.log, party: peer.party) {
            let ids = Set(peer.document.log.qsos.filter { gone.contains($0.groupID) }.map(\.id))
            guard !ids.isEmpty else { continue }
            peer.document.remove(ids: ids, undoManager: nil)
            peer.keep()
            log.notice("removed \(ids.count) row(s) from \(peer.label, privacy: .public)")
        }
        return nil
    }

    // MARK: Edited

    private func replaced(
        _ replacements: [QSOChange.Replacement], in document: LogDocument, party: PartyDefinition, peers: [Peer]
    ) -> String? {
        // The last edited row of each contact speaks for it.
        var edited: [UUID: QSO] = [:]
        for replacement in replacements { edited[replacement.new.groupID] = replacement.new }
        var lines: [String] = []
        for peer in peers {
            var changed: [QSO] = []
            var removing: Set<UUID> = []
            for group in distinctGroups(replacements.map(\.new)) {
                guard let row = edited[group] else { continue }
                let theirs = peer.document.log.qsos.filter { $0.groupID == group }
                guard !theirs.isEmpty else {
                    // An edit never creates a copy — except the one this
                    // linker took out when an earlier edit disqualified it.
                    if let line = restore(group, in: document, party: party, peer: peer) { lines.append(line) }
                    continue
                }
                let facts = ContactCopy.sharedFacts(of: row)
                let decision = ContactCopy.decide(
                    contact: document.log.qsos.filter { $0.groupID == group },
                    source: document.log, sourceParty: party,
                    target: peer.document.log, targetParty: peer.party,
                    checkingDupes: false
                )
                switch decision {
                case .skip:
                    // The original no longer qualifies for this log.
                    removing.formUnion(theirs.map(\.id))
                    disqualified[ObjectIdentifier(peer.document), default: []].insert(group)
                    if let text = ContactCopy.noticeText(decision, targetLabel: peer.label, removed: true) {
                        lines.append(text)
                    }
                case .copy(_, let state):
                    for old in theirs {
                        var new = ContactCopy.applying(facts, to: old)
                        new.theirLoc = state
                        if new != old { changed.append(new) }
                    }
                case .notApplicable:
                    // The edit was made in the copy: the shared facts travel
                    // back to its original, nothing else. Two logs that merely
                    // share ids — one log and its File › Duplicate — are not a
                    // pair, and nothing is written between them.
                    guard ContactCopy.isPair(
                        source: peer.document.log, sourceParty: peer.party,
                        target: document.log, targetParty: party
                    ) else { continue }
                    for old in theirs {
                        let new = ContactCopy.applying(facts, to: old)
                        if new != old { changed.append(new) }
                    }
                }
            }
            if !removing.isEmpty {
                peer.document.remove(ids: removing, undoManager: nil)
                log.notice("removed \(removing.count) disqualified row(s) from \(peer.label, privacy: .public)")
            }
            if !changed.isEmpty {
                peer.document.update(qsos: changed, actionName: "Edit Contact", undoManager: nil)
                log.notice("updated \(changed.count) row(s) in \(peer.label, privacy: .public)")
            }
            if !removing.isEmpty || !changed.isEmpty { peer.keep() }
        }
        return lines.isEmpty ? nil : lines.joined(separator: " · ")
    }

    /// Put back a copy this linker removed for disqualification, if the
    /// contact qualifies again. Returns the strip's line when it did.
    private func restore(
        _ group: UUID, in document: LogDocument, party: PartyDefinition, peer: Peer
    ) -> String? {
        let key = ObjectIdentifier(peer.document)
        guard disqualified[key]?.contains(group) == true else { return nil }
        let decision = ContactCopy.decide(
            contact: document.log.qsos.filter { $0.groupID == group },
            source: document.log, sourceParty: party,
            target: peer.document.log, targetParty: peer.party
        )
        guard case .copy(let copies, _) = decision else { return nil }
        peer.document.append(qsos: copies, undoManager: nil)
        peer.keep()
        disqualified[key]?.remove(group)
        log.notice("restored \(copies.count) row(s) in \(peer.label, privacy: .public)")
        return ContactCopy.noticeText(decision, targetLabel: peer.label)
    }

    /// The contacts a set of rows belongs to, in the order first seen.
    private func distinctGroups(_ rows: [QSO]) -> [UUID] {
        var seen = Set<UUID>()
        return rows.map(\.groupID).filter { seen.insert($0).inserted }
    }
}
