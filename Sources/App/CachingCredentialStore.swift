import Foundation
import os

/// A per-run cache over the keychain, and the reason a mid-contest keychain
/// prompt cannot recur (KSQP operator report, 2026-08-31): each credential
/// is read from the backing store at most once per run — misses and denials
/// included — so HamQTH's hourly session renewals and QRZ's idle re-logins
/// reuse the in-memory copy and never touch the keychain again.
///
/// A read changes nothing in the keychain. Until 1.14.1 the first read also
/// rewrote the item to make the running copy its owner, which threw out every
/// other copy's *Always Allow*: a trial build and the release took the item
/// from each other, and each asked again, once per saved password, whenever
/// the other had run (operator report, 2026-12-25). What keeps a new version
/// from asking is a signature that lasts from one build to the next:
/// Developer ID for a release, `Tools/sign-trial.sh` for a trial.
/// `CallbookClient.prewarmCredentials` still places any ask at window-open
/// rather than mid-pileup.
final class CachingCredentialStore: CredentialStore, @unchecked Sendable {
    /// One cache for the app: the settings pane's writes and the lookup
    /// client's reads must see each other, or a freshly saved password
    /// would sit behind a stale miss until relaunch.
    static let shared = CachingCredentialStore(backend: KeychainStore())

    private let backend: CredentialStore

    /// Cached answers, misses included — `.some(nil)` is "asked, nothing
    /// there (or access denied)", which must not ask again this run.
    private let state = OSAllocatedUnfairLock<[String: String?]>(initialState: [:])

    init(backend: CredentialStore) {
        self.backend = backend
    }

    func password(service: String, account: String) -> String? {
        let key = "\(service)|\(account)"
        if let cached = state.withLock({ $0[key] }) { return cached }
        // Deliberately outside the lock: this read can block on the user's
        // answer to a keychain prompt.
        let read = backend.password(service: service, account: account)
        state.withLock { $0[key] = .some(read) }
        return read
    }

    func set(_ password: String, service: String, account: String) {
        backend.set(password, service: service, account: account)
        state.withLock { $0["\(service)|\(account)"] = .some(password) }
    }

    func delete(service: String, account: String) {
        backend.delete(service: service, account: account)
        state.withLock { $0["\(service)|\(account)"] = .some(nil) }
    }

    func invalidate(service: String, account: String) {
        state.withLock { $0.removeValue(forKey: "\(service)|\(account)") }
    }
}
