// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Quay",
    platforms: [.macOS(.v14)],
    targets: [
        .executableTarget(
            name: "Quay",
            path: "Sources/Quay",
            swiftSettings: [.swiftLanguageMode(.v5)],
            linkerSettings: [.linkedFramework("Carbon")]
        )
    ]
)
