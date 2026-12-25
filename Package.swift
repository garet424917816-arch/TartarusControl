// swift-tools-version: 6.0
import PackageDescription

// SwiftPM builds the binary; Tools/build-app.sh packs and signs the .app bundle.
let package = Package(
    name: "TartarusControl",
    platforms: [.macOS(.v15)],
    targets: [
        .executableTarget(
            name: "TartarusControl",
            path: ".",
            exclude: [
                "Tools", "Resources", "docs", "build",
                "README.md", "LICENSE", "NOTICE.md",
                "Models/device-map.json",
            ],
            sources: ["Core", "Models", "UI"]
        )
    ]
)
