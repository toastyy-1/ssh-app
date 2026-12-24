// swift-tools-version:6.2
import PackageDescription

let strict: [SwiftSetting] = [
    .enableUpcomingFeature("ExistentialAny"),
    .enableUpcomingFeature("MemberImportVisibility"),
]

let package = Package(
    name: "TernKit",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [
        .library(name: "TernKit", targets: ["TernCore", "TernKeys", "TernSSH", "TernSFTP", "TernTerm", "TernCard"])
    ],
    dependencies: [
        .package(path: "../../Vendor/swift-nio-ssh"),
        .package(path: "../../Vendor/SwiftTerm"),
        .package(url: "https://github.com/apple/swift-nio.git", exact: "2.106.1"),
        .package(url: "https://github.com/apple/swift-crypto.git", exact: "5.4.0"),
    ],
    targets: [
        // Models and pure logic. Imports only Foundation.
        .target(name: "TernCore", swiftSettings: strict),
        // OpenBSD bcrypt_pbkdf, unchanged. Used only to open encrypted OpenSSH key files.
        .target(name: "CBcryptPBKDF"),
        .target(
            name: "TernKeys",
            dependencies: [
                "TernCore", "CBcryptPBKDF",
                .product(name: "NIOSSH", package: "swift-nio-ssh"),
                .product(name: "Crypto", package: "swift-crypto"),
                .product(name: "_CryptoExtras", package: "swift-crypto", condition: .when(platforms: [.linux])),
            ],
            swiftSettings: strict
        ),
        .target(
            name: "TernSSH",
            dependencies: [
                "TernCore", "TernKeys",
                .product(name: "NIOSSH", package: "swift-nio-ssh"),
                .product(name: "NIOCore", package: "swift-nio"),
                .product(name: "NIOPosix", package: "swift-nio"),
                .product(name: "Crypto", package: "swift-crypto"),
            ],
            swiftSettings: strict
        ),
        // OpenPGP smart cards: YubiKey, Ledger. The app brings the connection to the card.
        .target(
            name: "TernCard",
            dependencies: ["TernCore", "TernKeys", .product(name: "Crypto", package: "swift-crypto")],
            swiftSettings: strict
        ),
        .target(name: "TernSFTP", dependencies: ["TernCore"], swiftSettings: strict),
        // Re-exports SwiftTerm, so that the app has one package to link and one place that pins the version.
        .target(name: "TernTerm", dependencies: [.product(name: "SwiftTerm", package: "SwiftTerm")]),
        .testTarget(name: "TernCoreTests", dependencies: ["TernCore"], swiftSettings: strict),
        .testTarget(name: "TernTermTests", dependencies: ["TernTerm"], swiftSettings: strict),
        .testTarget(name: "TernKeysTests", dependencies: ["TernKeys"], swiftSettings: strict),
        .testTarget(
            name: "TernSSHTests",
            dependencies: ["TernSSH", "TernKeys", "TernSFTP"],
            swiftSettings: strict
        ),
        .testTarget(
            name: "TernCardTests",
            dependencies: ["TernCard", "TernCore", "TernKeys", .product(name: "Crypto", package: "swift-crypto")],
            swiftSettings: strict
        ),
        .testTarget(name: "TernSFTPTests", dependencies: ["TernSFTP"], swiftSettings: strict),
    ],
    swiftLanguageModes: [.v6]
)
