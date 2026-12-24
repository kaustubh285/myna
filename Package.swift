// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Myna",
    platforms: [.macOS("26.0"), .iOS("26.0")],
    products: [.library(name: "DictationCore", targets: ["DictationCore"])],
    targets: [
        // Milestone 2: all dictation logic. No AppKit, so it also builds for iOS.
        .target(name: "DictationCore", path: "Sources/DictationCore"),
        .testTarget(
            name: "DictationCoreTests",
            dependencies: ["DictationCore"],
            path: "Tests/DictationCoreTests"
        ),
        // Milestone 1: throwaway spike to compare the two Apple transcribers.
        .executableTarget(
            name: "SpeechSpike",
            path: "Sources/SpeechSpike",
            exclude: ["Info.plist"],
            linkerSettings: [
                // Embed Info.plist so macOS shows the mic and speech prompts for a CLI tool.
                .unsafeFlags([
                    "-Xlinker", "-sectcreate",
                    "-Xlinker", "__TEXT",
                    "-Xlinker", "__info_plist",
                    "-Xlinker", "Sources/SpeechSpike/Info.plist",
                ])
            ]
        ),
    ]
)
