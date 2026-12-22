import Foundation
import TernCore

/// What the app takes from `version.json`. All other fields are ignored.
///
/// A person who controls the web page controls this data, so each field has a strict form. The worst result of a
/// hostile file is a wrong text: iOS installs an update only if the Apple team and the signature are correct.
nonisolated struct UpdateInfo: Hashable, Sendable {
    let build: Int
    let version: String
    let minimumOS: String
    let notes: String

    enum ParseError: Error { case tooLarge, notValid }

    init(json: Data) throws(ParseError) {
        guard json.count <= UpdateChannel.responseLimit else { throw .tooLarge }
        guard let file = try? JSONDecoder().decode(File.self, from: json),
            file.build > 0, Self.isVersion(file.version), Self.isVersion(file.minimumOS)
        else { throw .notValid }
        build = file.build
        version = file.version
        minimumOS = file.minimumOS
        notes = UntrustedText.multiline(file.notes ?? "", limit: 2000)
    }

    /// Only a higher build number is an update. The app never offers an older build.
    func isNewer(than installedBuild: Int) -> Bool { build > installedBuild }

    func runs(on system: OperatingSystemVersion) -> Bool {
        let needed = minimumOS.split(separator: ".").compactMap { Int($0) } + [0, 0]
        return (system.majorVersion, system.minorVersion, system.patchVersion) >= (needed[0], needed[1], needed[2])
    }

    /// One to four groups of digits with dots between them, for example `1.2` or `0.10.3`.
    static func isVersion(_ text: String) -> Bool {
        let groups = text.utf8.split(separator: UInt8(ascii: "."), omittingEmptySubsequences: false)
        return (1...4).contains(groups.count)
            && groups.allSatisfy { group in
                (1...5).contains(group.count) && group.allSatisfy { (UInt8(ascii: "0")...UInt8(ascii: "9")).contains($0) }
            }
    }

    private struct File: Decodable {
        let build: Int
        let version: String
        let minimumOS: String
        let notes: String?
    }
}
