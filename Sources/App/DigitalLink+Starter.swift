import Foundation

/// Starting a WSJT-X with a slice's rig name (design 2026-12-29, both started
/// by Connect).
///
/// This app cannot do it alone: macOS ignores the arguments a sandboxed app
/// passes to a program it opens (`NSWorkspace.h`). What a sandboxed app may do
/// is run a script the operator has put in its Application Scripts folder,
/// which it can read and never write (`NSUserScriptTask.h`). So the operator
/// puts one there, once, with a command Setup hands them, and the app runs it.
extension DigitalLink {

    nonisolated static let starterName = "start-wsjtx"

    /// The script, whole. It takes a slice's rig name and nothing else, so
    /// what runs outside the sandbox can only ever start WSJT-X. No line may
    /// hold a single quote: `starterInstallCommand` wraps each in them.
    nonisolated static let starterScript: [String] = [
        "#!/bin/sh",
        "# Put here from WSJT-X Link Setup in KE5CW Contest Logger.",
        "# Starts a WSJT-X named for a slice, SliceB to SliceH, and does nothing else.",
        "case \"$1\" in",
        "  Slice[BCDEFGH]) exec /usr/bin/open -n -g -b \(bundleIdentifier) --args \"--rig-name=$1\" ;;",
        "esac",
        "exit 64",
    ]

    /// This app's Application Scripts folder: its own, by bundle identifier.
    nonisolated static var starterFolder: URL? {
        try? FileManager.default.url(for: .applicationScriptsDirectory, in: .userDomainMask,
                                     appropriateFor: nil, create: false)
    }

    /// The Terminal command that puts the script in place, for the operator to
    /// run once. Running it again replaces the script.
    nonisolated static func starterInstallCommand(folder: String) -> String {
        let folderWord = shellQuoted(folder)
        let file = shellQuoted(folder + "/" + starterName)
        let lines = starterScript.map(shellQuoted).joined(separator: " ")
        return "mkdir -p \(folderWord) && printf '%s\\n' \(lines) > \(file) && chmod 700 \(file) "
            + "&& echo 'Done. You can close this window.'"
    }

    /// Whether the script is there and is this version's, word for word.
    nonisolated static func starterIsInstalled(in folder: URL?) -> Bool {
        guard let file = folder?.appendingPathComponent(starterName),
              let text = try? String(contentsOf: file, encoding: .utf8) else { return false }
        return text == starterScript.joined(separator: "\n") + "\n"
    }

    nonisolated static func shellQuoted(_ text: String) -> String {
        "'" + text.replacingOccurrences(of: "'", with: "'\\''") + "'"
    }

    /// Runs the script for one rig name. What it starts is seen the way any
    /// WSJT-X is, by counting and by its reports; only a failure comes back.
    func runStarter(_ rigName: String) {
        guard let file = Self.starterFolder?.appendingPathComponent(Self.starterName) else {
            namedLaunchFailed(rigName, reason: "this app's scripts folder was not found")
            return
        }
        let session = self.session
        do {
            let task = try NSUserUnixTask(url: file)
            task.execute(withArguments: [rigName]) { [weak self] error in
                guard let error else { return }
                let text = error.localizedDescription
                Task { @MainActor [weak self] in
                    guard let self, session != nil, self.session == session else { return }
                    self.namedLaunchFailed(rigName, reason: text)
                }
            }
        } catch {
            namedLaunchFailed(rigName, reason: error.localizedDescription)
        }
    }
}
