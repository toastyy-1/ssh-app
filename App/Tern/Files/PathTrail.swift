import Foundation
import TernSFTP

/// Folder paths for the navigation stack. The stack of `/home/ana` is `/`, `/home`, `/home/ana`, so the back button
/// always goes to the parent folder.
nonisolated enum PathTrail {
    static let root = "/"

    /// The screens above the root folder.
    static func stack(for path: String) -> [String] {
        var result: [String] = []
        var current = path
        // `RemotePath` compares bytes. In Swift, "/" and a combining mark after it are one character that is not "/".
        while RemotePath.lastComponent(current) != root, !current.isEmpty, result.count < 1000 {
            result.append(current)
            current = RemotePath.parent(current)
        }
        return result.reversed()
    }

    /// The parent folders, nearest first.
    static func parents(of path: String) -> [String] {
        let all = [root] + stack(for: path)
        return Array(all.dropLast().reversed())
    }
}

/// Checks a name that the user types for a new or renamed item.
nonisolated enum RemoteName {
    static func problem(_ name: String) -> String? {
        if name.isEmpty { return "Enter a name." }
        if name == "." || name == ".." { return "This name is reserved." }
        if name.utf8.contains(UInt8(ascii: "/")) { return "A name cannot contain “/”." }
        if name.unicodeScalars.contains(where: { $0.value == 0 }) || name.utf8.count > 255 {
            return "This name is too long or has characters that are not valid."
        }
        return nil
    }
}

/// Adds a number before the extension until the name is free: `notes 2.txt`. This never replaces a file silently.
nonisolated enum NameCollision {
    static func freeName(for name: String, isTaken: (String) -> Bool) -> String {
        guard isTaken(name) else { return name }
        let file = name as NSString
        let ending = file.pathExtension
        // `.bashrc` has no extension: `NSString` gives an empty one, and the complete name stays together.
        let base = ending.isEmpty ? name : file.deletingPathExtension
        var number = 2
        while true {
            let candidate = "\(base) \(number)" + (ending.isEmpty ? "" : ".\(ending)")
            if !isTaken(candidate) { return candidate }
            number += 1
        }
    }
}
