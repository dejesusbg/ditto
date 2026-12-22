// swift-tools-version: 6.2
import PackageDescription

let package = Package(
    name: "Ditto",
    platforms: [.macOS("26.0")],
    targets: [
        // Everything except the UI: the toolbox, the model session, the guard, the loop, speech.
        .target(name: "DittoCore"),
        // `ditto-cli "what you'd say"`: the same loop from a terminal. (macOS already has a `ditto`.)
        .executableTarget(name: "ditto-cli", dependencies: ["DittoCore"]),
        // The menu-bar app: hold right ⌥, speak, let go.
        .executableTarget(name: "DittoApp", dependencies: ["DittoCore"]),
        .testTarget(name: "DittoCoreTests", dependencies: ["DittoCore"]),
    ]
)
