import Foundation
import TernCore

nonisolated extension KeyRecord.Kind {
    var title: String {
        switch self {
        case .secureEnclaveP256: "Secure Enclave"
        case .ed25519: "Ed25519"
        case .ecdsaP256: "ECDSA P-256"
        case .ecdsaP384: "ECDSA P-384"
        case .ecdsaP521: "ECDSA P-521"
        }
    }

    var symbol: String { self == .secureEnclaveP256 ? "lock.shield.fill" : "key.horizontal.fill" }
}

nonisolated extension KeyRecord {
    /// Nobody can copy the private key.
    var isInHardware: Bool { kind == .secureEnclaveP256 || hardware != nil }
    /// For example `YubiKey, Ed25519`.
    var title: String { [hardware?.productName, kind.title].compactMap(\.self).joined(separator: ", ") }
    var symbol: String { hardware == nil ? kind.symbol : "key.radiowaves.forward.fill" }
}

nonisolated enum KeyUse {
    static func hosts(using key: KeyRecord, in hosts: [Host]) -> [Host] {
        hosts.filter { $0.authentication == .key(key.id) }
            .sorted { $0.displayName.localizedStandardCompare($1.displayName) == .orderedAscending }
    }

    static func summary(count: Int) -> String {
        switch count {
        case 0: "Not used"
        case 1: "Used by 1 server"
        default: "Used by \(count) servers"
        }
    }

    /// `iPhone Key`, `iPhone Key 2`, ...
    static func suggestedName(existing: [String], base: String = "iPhone Key") -> String {
        var name = base
        var number = 2
        while existing.contains(name) {
            name = "\(base) \(number)"
            number += 1
        }
        return name
    }
}
