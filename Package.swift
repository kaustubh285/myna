// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Myna",
    platforms: [.macOS("26.0")],
    targets: [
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
