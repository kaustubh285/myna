// swift-tools-version: 6.0
import PackageDescription

let package = Package(
    name: "Myna",
    platforms: [.macOS("26.0"), .iOS("26.0")],
    products: [.library(name: "DictationCore", targets: ["DictationCore"])],
    targets: [
        // Milestone 2: all dictation logic. No AppKit, so it also builds for iOS.
        .target(name: "DictationCore", path: "Sources/DictationCore"),
        // The menu bar app: a thin shell over the modules below.
        .executableTarget(
            name: "Myna",
            dependencies: ["DictationCore", "AppleSpeechEngine", "AudioCapture", "MacIntegration"],
            path: "Sources/MynaApp"
        ),
        // Microphone capture and format conversion. No Speech dependency.
        .target(name: "AudioCapture", path: "Sources/AudioCapture"),
        // On-device transcription through SpeechAnalyzer.
        .target(
            name: "AppleSpeechEngine",
            dependencies: ["DictationCore", "AudioCapture"],
            path: "Sources/AppleSpeechEngine"
        ),
        // Global hotkey, focus tracking, paste and permissions. macOS only.
        .target(
            name: "MacIntegration",
            dependencies: ["DictationCore", "AudioCapture"],
            path: "Sources/MacIntegration"
        ),
        .testTarget(
            name: "MacIntegrationTests",
            dependencies: ["MacIntegration", "DictationCore"],
            path: "Tests/MacIntegrationTests"
        ),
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
