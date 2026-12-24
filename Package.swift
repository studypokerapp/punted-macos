// swift-tools-version:6.0
import PackageDescription

// Optimised even in debug builds: hand evaluation is far too slow otherwise.
let fast: [SwiftSetting] = [.unsafeFlags(["-O"], .when(configuration: .debug))]

let package = Package(
    name: "Punted",
    platforms: [.macOS(.v14)],
    products: [
        .library(name: "PuntedCore", targets: ["PuntedCore"]),
        .library(name: "PuntedStore", targets: ["PuntedStore"]),
    ],
    targets: [
        .target(name: "PuntedCore", swiftSettings: fast),
        .target(name: "PuntedStore", dependencies: ["PuntedCore"], linkerSettings: [.linkedLibrary("sqlite3")]),
        .executableTarget(name: "punted-dump", dependencies: ["PuntedCore", "PuntedStore"]),
        .testTarget(name: "PuntedTests", dependencies: ["PuntedCore", "PuntedStore"], resources: [.copy("Fixtures")]),
    ]
)
