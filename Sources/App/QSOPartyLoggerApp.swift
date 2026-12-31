import SwiftUI

@main
struct QSOPartyLoggerApp: App {
    /// Here rather than from a log window, so the app looks for its update
    /// when it opens on the dashboard or the Open panel too. Reads the bundle
    /// only, and does nothing in a build with no feed — the test host is one.
    init() {
        Task { @MainActor in AppUpdater.shared.start() }
    }

    var body: some Scene {
        DocumentGroup(newDocument: { LogDocument() }) { configuration in
            // A file changed under an open window — by iCloud from another
            // Mac, or by Revert — arrives as a new document in the same
            // window. The entry row, the key monitor and everything else
            // `MainView` builds would stay with the old one, and a contact
            // logged then would go into a log nobody sees or saves. So the
            // window starts again with the document it has.
            MainView(document: configuration.document)
                .id(ObjectIdentifier(configuration.document))
        }
        .defaultSize(width: 1280, height: 800)
        // The saved frame, before the window is shown — so it opens where it
        // was rather than opening centred and jumping there. Reads the store
        // directly: nothing here may build `AppSettings.shared` (below).
        .defaultWindowPlacement { _, _ in
            LogWindowPlacement.windowPlacement(MainActor.assumeIsolated { LogWindowPlacement.saved() })
        }
        .commands {
            // The one thing that may open an update window, because the
            // operator chose it. Greyed in a build with no feed. Reads the
            // bundle only — never `AppSettings.shared` (below).
            CommandGroup(after: .appInfo) {
                Button("Check for Updates…") { AppUpdater.shared.checkNow() }
                    .keyboardShortcut("u", modifiers: [.command, .option])
                    .disabled(!AppUpdater.shared.isAvailable)
            }
            // Help › Keyboard Shortcut Hints (⌘/): every button wears its key,
            // and the log window lists the keys that have no button. From the
            // log window itself the key monitor answers ⌘/ first; this item is
            // what answers it from a sheet or the dashboard, and where a new
            // operator finds it at all.
            //
            // A Button, not a Toggle with a checkmark: SwiftUI reads a menu
            // Toggle's binding while it builds the main menu at launch, and the
            // test bundle is hosted inside this executable — that read built
            // `AppSettings.shared` on the operator's real preference domain
            // before `TestBundleSetup` could redirect it, and a full test run
            // wrote into the live prefs (2026-08-15). Nothing here may touch
            // `AppSettings.shared` until the operator clicks.
            CommandGroup(after: .help) {
                Button("Keyboard Shortcut Hints") {
                    AppSettings.shared.showShortcutHints.toggle()
                }
                .keyboardShortcut("/", modifiers: .command)
                // Linked copies between open logs, off or on (⌥⌘L). A Button
                // for the same reason as the one above: a Toggle's checkmark
                // would read the setting while the menu is built at launch.
                // The log window's notice strip says which way it went.
                Button("Copy Contacts to In-State Logs") {
                    AppSettings.shared.copyContactsToInStateLogs.toggle()
                }
                .keyboardShortcut("l", modifiers: [.command, .option])
                // The decode list's Setup, without the mouse: the list (⇧⌘F)
                // never takes the keyboard, so its gear cannot be reached by
                // Tab. Shows the list first if none is up. Nothing here builds
                // the link or reads a setting until it is chosen.
                Button("WSJT-X Link Setup…") {
                    DecodeListOwnership.shared.requestSetup()
                }
                // Stopping the link from the keyboard (Article 7), the same
                // way: nothing is built or read until it is chosen, and with
                // nothing linked it does nothing. It hides the list too
                // (ruling R14), so ⇧⌘F afterwards shows it and connects.
                Button("Disconnect WSJT-X") {
                    DecodeListOwnership.shared.disconnect()
                }
            }
        }

        // Season history + State QSO Party Challenge progress (⌘⇧D; also in
        // the Window menu). Independent of any open contest document.
        Window("Contest Dashboard", id: "dashboard") {
            DashboardView()
        }
        .keyboardShortcut("d", modifiers: [.command, .shift])
        .defaultSize(width: 1120, height: 860)
    }
}
