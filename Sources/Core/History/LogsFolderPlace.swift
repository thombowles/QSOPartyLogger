import Foundation

/// What kind of place the logs folder is, in the operator's words. Any folder
/// will do; what differs is who else sees it and when it can go missing.
struct LogsFolderPlace: Equatable, Sendable {
    enum Kind: Equatable, Sendable {
        case iCloudDrive
        /// Dropbox, Google Drive, OneDrive and the like, by name.
        case synced(String)
        /// Another computer's disk.
        case server
        /// A disk plugged into this Mac, by name.
        case drive(String)
        case thisMac
        /// Chosen, and not there now: moved, deleted, or its disk is away.
        case missing
    }

    let kind: Kind
    /// "iCloud Drive ▸ Radio ▸ Logs".
    let trail: String

    /// `isInICloud`, `isOnServer`: what the file system says of the folder.
    init(path: String, isInICloud: Bool = false, isOnServer: Bool = false, exists: Bool = true) {
        var parts = path.split(separator: "/").map(String.init)
        let volume = parts.count > 1 && parts[0] == "Volumes" ? parts[1] : nil
        if volume != nil { parts.removeFirst() }
        if parts.count > 1, parts[0] == "Users" {
            parts.removeFirst(2)
            if parts.isEmpty { parts = ["Home"] }
        }
        var kind = Kind.thisMac
        if parts.starts(with: ["Library", "Mobile Documents"]) {
            // …/com~apple~CloudDocs is the folder Finder calls iCloud Drive.
            parts = ["iCloud Drive"] + parts.dropFirst(3)
            kind = .iCloudDrive
        } else if parts.starts(with: ["Library", "CloudStorage"]), parts.count > 2 {
            let name = Self.serviceName(parts[2])
            parts = [name] + parts.dropFirst(3)
            kind = .synced(name)
        } else if isInICloud {
            // Desktop and Documents, where iCloud Drive keeps those.
            parts.insert("iCloud Drive", at: 0)
            kind = .iCloudDrive
        } else if isOnServer {
            kind = .server
        } else if let volume {
            kind = .drive(volume)
        }
        self.kind = exists ? kind : .missing
        trail = parts.joined(separator: " ▸ ")
    }

    /// "GoogleDrive-name@example.com" and "OneDrive-Personal" as people say them.
    private static func serviceName(_ folder: String) -> String {
        let name = folder.split(separator: "-").first.map(String.init) ?? folder
        return ["GoogleDrive": "Google Drive", "ProtonDrive": "Proton Drive"][name] ?? name
    }

    /// Who else sees what is saved there.
    var explanation: String {
        switch kind {
        case .iCloudDrive: "iCloud Drive brings it to your other Macs."
        case .synced(let service): "\(service) brings it to your other computers."
        case .server: "On another computer. Logs can be saved there only while it is connected."
        case .drive(let name): "On the disk “\(name)”. Logs can be saved there only while it is plugged in."
        case .thisMac: "On this Mac only."
        case .missing: "This folder cannot be reached. It was moved or deleted, or its disk is not connected. "
            + "New logs are not being saved there."
        }
    }

    var symbol: String {
        switch kind {
        case .iCloudDrive: "icloud.fill"
        case .synced, .thisMac: "folder.fill"
        case .server: "externaldrive.connected.to.line.below.fill"
        case .drive: "externaldrive.fill"
        case .missing: "exclamationmark.triangle.fill"
        }
    }
}
