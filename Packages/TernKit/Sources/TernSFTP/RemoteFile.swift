import Foundation
import TernCore

/// A file, folder or link on the server, as it was at the time of the request.
public struct RemoteFile: Hashable, Sendable, Identifiable {
    public enum Kind: Hashable, Sendable { case file, directory, link, other }

    /// The raw name from the server. Clean it with `UntrustedText` before you show it.
    ///
    /// If the name is not valid UTF-8, the text contains U+FFFD, and each operation on this file fails with a clear
    /// error.
    public var name: String
    /// The absolute path.
    public var path: String
    public var kind: Kind
    public var size: UInt64?
    public var modifiedAt: Date?
    /// The lower 12 bits of the Unix mode.
    public var permissions: UInt16?
    public var ownerID: UInt32?
    public var groupID: UInt32?

    public init(
        name: String, path: String, kind: Kind, size: UInt64? = nil, modifiedAt: Date? = nil,
        permissions: UInt16? = nil, ownerID: UInt32? = nil, groupID: UInt32? = nil
    ) {
        self.name = name
        self.path = path
        self.kind = kind
        self.size = size
        self.modifiedAt = modifiedAt
        self.permissions = permissions
        self.ownerID = ownerID
        self.groupID = groupID
    }

    /// The path, except in one rare case.
    ///
    /// A Linux folder can hold two files whose names are different bytes but equal Swift strings, for example `é` as
    /// one or as two code points. If both had the same id, a list could open the wrong file. So a path that is not in
    /// the usual normal form (NFC) gets an addition.
    public var id: String {
        if path.utf8.allSatisfy({ $0 < 0x80 })
            || path.precomposedStringWithCanonicalMapping.utf8.elementsEqual(path.utf8)
        {
            return path
        }
        return path + "\0" + path.utf8.map { String($0, radix: 16) }.joined(separator: " ")
    }

    public static func == (left: RemoteFile, right: RemoteFile) -> Bool {
        left.id == right.id && left.kind == right.kind && left.size == right.size
            && left.modifiedAt == right.modifiedAt && left.permissions == right.permissions
            && left.ownerID == right.ownerID && left.groupID == right.groupID
    }

    public func hash(into hasher: inout Hasher) {
        hasher.combine(id)
    }
}

extension RemoteFile {
    init(path: [UInt8], attributes: Attributes, longName: [UInt8] = []) {
        self.init(
            name: RemotePath.text(RemotePath.lastComponent(path)), path: RemotePath.text(path),
            kind: attributes.kind(longName: longName), size: attributes.size,
            modifiedAt: attributes.modifiedAt.map { Date(timeIntervalSince1970: TimeInterval($0)) },
            permissions: attributes.permissions.map { UInt16($0 & 0o7777) },
            ownerID: attributes.owner?.user, groupID: attributes.owner?.group
        )
    }
}

public enum SFTPError: Error, Equatable, Sendable {
    case notFound, permissionDenied, unsupported, notADirectory, tooLarge, connectionClosed, cancelled
    /// A text for the user. If it comes from the server, it is already clean.
    case failure(String)
    /// The server broke the protocol. The connection is closed.
    case protocolError(String)
    /// A problem with a file on this device.
    case localFile(String)
}
