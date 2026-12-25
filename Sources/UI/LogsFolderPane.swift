import SwiftUI

/// The toolbar's Logs Folder button and its popover (⇧⌘O): where logs are
/// kept, who else sees them there, and where the log in this window is.
struct LogsFolderButton: View {
    /// The file of the log in this window; nil while it has none.
    let logURL: () -> URL?
    /// Another folder was chosen: what else lives there follows.
    let folderChanged: () -> Void
    /// Move this window's log into the folder.
    let moveLogHere: () -> Void

    @State private var isShown = false
    /// Read when the window opens, the pane opens or the folder changes, not
    /// as the toolbar draws: it asks the file system.
    @State private var place: LogsFolderPlace?

    var body: some View {
        Button { isShown.toggle() } label: {
            Label("Logs Folder", systemImage: place?.symbol ?? "folder.badge.plus")
                .foregroundStyle(place?.kind == .missing || place == nil ? .orange : .primary)
        }
        .keyboardShortcut("o", modifiers: [.command, .shift])
        .help(place.map { "Logs folder — \($0.trail) (⇧⌘O)" } ?? "Choose a folder for your logs (⇧⌘O)")
        .shortcutHint("⇧⌘O")
        .onAppear { place = CloudMirror.place() }
        .popover(isPresented: $isShown) {
            LogsFolderPane(place: $place, logURL: logURL, folderChanged: folderChanged, moveLogHere: {
                isShown = false
                moveLogHere()
            })
        }
    }
}

private struct LogsFolderPane: View {
    @Binding var place: LogsFolderPlace?
    let logURL: () -> URL?
    let folderChanged: () -> Void
    let moveLogHere: () -> Void
    @State private var copiesOthers = CloudMirror.isEnabled

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Logs Folder").font(.headline)
            if let place { chosen(place) } else { introduction }
            HStack {
                if let place, place.kind != .missing {
                    Button("Show in Finder") { CloudMirror.openFolderInFinder() }
                }
                Spacer()
                Button(place == nil ? "Choose Folder…" : "Change Folder…", action: choose)
                    .keyboardShortcut(.defaultAction)
            }
        }
        .padding(14)
        .frame(width: 380)
        .onAppear { place = CloudMirror.place() }
    }

    private var introduction: some View {
        note("Choose where your logs are kept, and every new log saves itself there from the first contact. "
             + "Any folder will do. One in iCloud Drive or Dropbox is on your other Macs too.")
    }

    @ViewBuilder
    private func chosen(_ place: LogsFolderPlace) -> some View {
        Label {
            VStack(alignment: .leading, spacing: 3) {
                Text(place.trail)
                    .textSelection(.enabled)
                    .fixedSize(horizontal: false, vertical: true)
                note(place.explanation, isWarning: place.kind == .missing)
            }
        } icon: {
            Image(systemName: place.symbol)
                .foregroundStyle(place.kind == .missing ? .orange : .accentColor)
        }
        if place.kind != .missing {
            note("New logs are saved here by themselves. Your recordings and F-key messages are kept here too, "
                 + "and the dashboard reads your contest history from it.")
            Divider()
            thisLog
            Toggle("Also copy logs I keep somewhere else into this folder", isOn: $copiesOthers)
                .onChange(of: copiesOthers) { CloudMirror.isEnabled = copiesOthers }
                .help("Each save of a log outside the folder writes a copy into it")
        }
    }

    @ViewBuilder
    private var thisLog: some View {
        if let url = logURL() {
            if CloudMirror.folderContains(url) {
                Label("This log is in the folder", systemImage: "checkmark.circle")
            } else {
                HStack(alignment: .firstTextBaseline) {
                    Text("This log is in \(LogsFolderPlace(path: url.deletingLastPathComponent().path(percentEncoded: false)).trail)")
                        .fixedSize(horizontal: false, vertical: true)
                    Spacer()
                    Button("Move It Here", action: moveLogHere)
                }
            }
        } else {
            Text("This log has no file yet")
        }
    }

    private func choose() {
        guard CloudMirror.chooseFolder() else { return }
        place = CloudMirror.place()
        copiesOthers = CloudMirror.isEnabled
        folderChanged()
    }

    private func note(_ text: String, isWarning: Bool = false) -> some View {
        Text(text)
            .font(.caption)
            .foregroundStyle(isWarning ? AnyShapeStyle(.orange) : AnyShapeStyle(.secondary))
            .fixedSize(horizontal: false, vertical: true)
    }
}
