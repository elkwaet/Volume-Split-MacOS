// swift-tools-version:6.0
import PackageDescription

let package = Package(
    name: "VolumeSplit",
    platforms: [.macOS("14.2")],
    products: [
        .executable(name: "VolumeSplit", targets: ["VolumeSplit"])
    ],
    targets: [
        // Logic that does not depend on the UI, kept separate so it can be unit tested.
        .target(name: "VolumeSplitCore"),
        // The menu bar application itself.
        .executableTarget(name: "VolumeSplit", dependencies: ["VolumeSplitCore"]),
        .testTarget(name: "VolumeSplitCoreTests", dependencies: ["VolumeSplitCore"]),
    ],
    swiftLanguageModes: [.v5]
)
