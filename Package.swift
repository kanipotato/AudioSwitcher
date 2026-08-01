// swift-tools-version:5.9
import PackageDescription

let package = Package(
    name: "AudioSwitcher",
    platforms: [.macOS(.v13)],
    targets: [
        // ルール保存・判定ロジックなど、AppKit/CoreAudioに依存しない純粋なロジック。
        // テスト対象をここに集約することで、swift test がGUIやオーディオデバイスに
        // 依存せず高速・安定に走るようにしている。
        .target(
            name: "AudioSwitcherCore",
            path: "Sources/AudioSwitcherCore"
        ),
        // 既存main.swiftの中身（AudioOutput / AppDelegate）はほぼそのまま。
        // AppKit・CoreAudioに依存する配線部分（AppWatcher, RuleEditorWindowController）もここに置く。
        .executableTarget(
            name: "AudioSwitcher",
            dependencies: ["AudioSwitcherCore"],
            path: "Sources/AudioSwitcher"
        ),
        .testTarget(
            name: "AudioSwitcherTests",
            dependencies: ["AudioSwitcherCore"],
            path: "Tests/AudioSwitcherTests"
        )
    ]
)
