// swift-tools-version:6.2
// TERN PATCH: this manifest replaces the one of SwiftTerm. It has only the library, and no dependencies: upstream also
// builds command line tools and, for Linux, image decoders. Tern does not use them.
import PackageDescription

#if os(Linux)
let platformExcludes = ["Apple", "Mac", "iOS"]
#else
let platformExcludes = ["Apple/Metal/Shaders.metal"]
#endif

let package = Package(
    name: "SwiftTerm",
    platforms: [.iOS(.v26), .macOS(.v26)],
    products: [.library(name: "SwiftTerm", targets: ["SwiftTerm"])],
    targets: [
        .target(
            name: "SwiftTerm",
            exclude: platformExcludes,
            plugins: [.plugin(name: "SwiftTermBuildInfoPlugin")]
        ),
        .executableTarget(name: "SwiftTermBuildInfoGenerator"),
        .plugin(
            name: "SwiftTermBuildInfoPlugin",
            capability: .buildTool(),
            dependencies: ["SwiftTermBuildInfoGenerator"]
        ),
    ],
    swiftLanguageModes: [.v6]
)
