// swift-tools-version: 6.0
import PackageDescription
import Foundation

let root = URL(fileURLWithPath: #filePath).deletingLastPathComponent().path
let package = Package(
    name: "LocalMonitor",
    platforms: [.macOS(.v15)],
    targets: [
        .target(
            name: "HostCollector",
            linkerSettings: [.linkedFramework("IOKit"), .linkedFramework("CoreFoundation")]
        ),
        .executableTarget(
            name: "LocalMonitor",
            dependencies: ["HostCollector"],
            linkerSettings: [.unsafeFlags([root + "/engine/target/release/liblocalmonitor_metrics.a"]), .linkedLibrary("sqlite3")]
        ),
        .executableTarget(
            name: "LocalMonitorProbe",
            dependencies: ["HostCollector"],
            linkerSettings: [.unsafeFlags([root + "/engine/target/release/liblocalmonitor_metrics.a"]), .linkedLibrary("sqlite3")]
        ),
        .testTarget(
            name: "LocalMonitorTests",
            dependencies: ["LocalMonitor"],
            resources: [.copy("Fixtures")]
        )
    ],
    cxxLanguageStandard: .cxx17
)
