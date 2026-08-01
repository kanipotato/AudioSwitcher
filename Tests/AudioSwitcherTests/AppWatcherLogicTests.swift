import XCTest
@testable import AudioSwitcherCore

final class AppWatcherLogicTests: XCTestCase {

    private let now = Date(timeIntervalSince1970: 1_700_000_000)

    private func makeState(
        rules: [AutoSwitchRule] = [],
        autoSwitchEnabled: Bool = true,
        snoozeUntil: Date? = nil
    ) -> RuleStoreState {
        RuleStoreState(rules: rules, autoSwitchEnabled: autoSwitchEnabled, snoozeUntil: snoozeUntil)
    }

    private let zoomRule = AutoSwitchRule(bundleID: "com.zoom.xos", deviceUID: "uid-headset", deviceName: "ヘッドセット")

    // MARK: - decide の全分岐

    func test_decide_bundleIDが取れない場合はdoNothing() {
        let decision = AppWatcherLogic.decide(
            bundleID: nil,
            state: makeState(rules: [zoomRule]),
            now: now,
            currentDeviceUID: "uid-speaker",
            connectedDeviceUIDs: ["uid-speaker", "uid-headset"]
        )
        XCTAssertEqual(decision, .doNothing)
    }

    func test_decide_自動切替がOFFならdoNothing() {
        let decision = AppWatcherLogic.decide(
            bundleID: "com.zoom.xos",
            state: makeState(rules: [zoomRule], autoSwitchEnabled: false),
            now: now,
            currentDeviceUID: "uid-speaker",
            connectedDeviceUIDs: ["uid-speaker", "uid-headset"]
        )
        XCTAssertEqual(decision, .doNothing)
    }

    func test_decide_スヌーズ中はdoNothing() {
        let decision = AppWatcherLogic.decide(
            bundleID: "com.zoom.xos",
            state: makeState(rules: [zoomRule], snoozeUntil: now.addingTimeInterval(60)),
            now: now,
            currentDeviceUID: "uid-speaker",
            connectedDeviceUIDs: ["uid-speaker", "uid-headset"]
        )
        XCTAssertEqual(decision, .doNothing)
    }

    func test_decide_対象アプリのルールが無いならdoNothing() {
        let decision = AppWatcherLogic.decide(
            bundleID: "com.spotify.client",
            state: makeState(rules: [zoomRule]),
            now: now,
            currentDeviceUID: "uid-speaker",
            connectedDeviceUIDs: ["uid-speaker", "uid-headset"]
        )
        XCTAssertEqual(decision, .doNothing)
    }

    func test_decide_ルールのデバイスが未接続ならdoNothing() {
        let decision = AppWatcherLogic.decide(
            bundleID: "com.zoom.xos",
            state: makeState(rules: [zoomRule]),
            now: now,
            currentDeviceUID: "uid-speaker",
            connectedDeviceUIDs: ["uid-speaker"] // uid-headset が繋がっていない
        )
        XCTAssertEqual(decision, .doNothing)
    }

    func test_decide_ルールのデバイスが既に現在のデバイスならdoNothing() {
        let decision = AppWatcherLogic.decide(
            bundleID: "com.zoom.xos",
            state: makeState(rules: [zoomRule]),
            now: now,
            currentDeviceUID: "uid-headset", // 既にヘッドセット
            connectedDeviceUIDs: ["uid-speaker", "uid-headset"]
        )
        XCTAssertEqual(decision, .doNothing)
    }

    func test_decide_条件を満たせばswitchToが返る() {
        let decision = AppWatcherLogic.decide(
            bundleID: "com.zoom.xos",
            state: makeState(rules: [zoomRule]),
            now: now,
            currentDeviceUID: "uid-speaker",
            connectedDeviceUIDs: ["uid-speaker", "uid-headset"]
        )
        XCTAssertEqual(decision, .switchTo(deviceUID: "uid-headset"))
    }

    // MARK: - DebounceLogic

    func test_debounce_間隔が空幅未満で連続するイベントは最後の1件だけ生き残る() {
        let events: [(time: TimeInterval, value: String)] = [
            (0.0, "Zoom"),
            (0.3, "Slack"),
            (0.5, "Spotify"),
        ]
        let result = DebounceLogic.survivingEvents(events: events, debounceInterval: 0.8)
        XCTAssertEqual(result, ["Spotify"])
    }

    func test_debounce_間隔が空幅以上離れたイベントはそれぞれ独立して生き残る() {
        let events: [(time: TimeInterval, value: String)] = [
            (0.0, "Zoom"),
            (2.0, "Spotify"),
        ]
        let result = DebounceLogic.survivingEvents(events: events, debounceInterval: 0.8)
        XCTAssertEqual(result, ["Zoom", "Spotify"])
    }

    func test_debounce_バーストと独立イベントが混在するケース() {
        let events: [(time: TimeInterval, value: String)] = [
            (0.0, "Zoom"),
            (0.3, "Slack"),   // Zoomと同じバースト → 破棄
            (0.5, "Spotify"), // Slackと同じバースト → このバーストの生き残り
            (2.0, "Terminal"), // 独立
        ]
        let result = DebounceLogic.survivingEvents(events: events, debounceInterval: 0.8)
        XCTAssertEqual(result, ["Spotify", "Terminal"])
    }

    // MARK: - 結合テスト
    // ルール登録→アプリ起動通知→切替決定→手動切替でスヌーズ→スヌーズ中は再通知しても切り替わらない→解除後に復帰

    func test_結合_ルール登録から手動切替スヌーズと解除までの一連の流れ() {
        let t0 = Date(timeIntervalSince1970: 2_000_000_000)
        let connected: Set<String> = ["uid-speaker", "uid-headset"]

        // 1. ルール登録: Zoom起動時はヘッドセット
        var state = RuleStoreState.empty
        state = RuleStore.upsert(zoomRule, into: state).state

        // 2. Zoomがアクティブになった通知 → ヘッドセットへの切替が決定される
        let firstDecision = AppWatcherLogic.decide(
            bundleID: "com.zoom.xos",
            state: state,
            now: t0,
            currentDeviceUID: "uid-speaker",
            connectedDeviceUIDs: connected
        )
        XCTAssertEqual(firstDecision, .switchTo(deviceUID: "uid-headset"))

        // ルール適用が実行され、デフォルト出力がヘッドセットになったとみなす
        var currentDeviceUID = "uid-headset"

        // 3. ユーザーが手動でスピーカーに切り替え → スヌーズが20分入る
        let manualSwitchTime = t0.addingTimeInterval(10)
        currentDeviceUID = "uid-speaker"
        state = RuleStore.snoozed(state, until: manualSwitchTime.addingTimeInterval(snoozeDurationForTest))

        // 4. スヌーズ中に再度Zoomがアクティブになる通知が来ても切り替わらない
        let duringSnoozeTime = manualSwitchTime.addingTimeInterval(60) // 1分後、まだスヌーズ中
        let duringSnoozeDecision = AppWatcherLogic.decide(
            bundleID: "com.zoom.xos",
            state: state,
            now: duringSnoozeTime,
            currentDeviceUID: currentDeviceUID,
            connectedDeviceUIDs: connected
        )
        XCTAssertEqual(duringSnoozeDecision, .doNothing)
        XCTAssertTrue(RuleStore.isSnoozed(state, now: duringSnoozeTime))

        // 5. スヌーズ解除後（20分経過後）に同じ通知が来ると再びヘッドセットへ切り替わる
        let afterSnoozeTime = manualSwitchTime.addingTimeInterval(snoozeDurationForTest + 1)
        XCTAssertFalse(RuleStore.isSnoozed(state, now: afterSnoozeTime))
        let afterSnoozeDecision = AppWatcherLogic.decide(
            bundleID: "com.zoom.xos",
            state: state,
            now: afterSnoozeTime,
            currentDeviceUID: currentDeviceUID,
            connectedDeviceUIDs: connected
        )
        XCTAssertEqual(afterSnoozeDecision, .switchTo(deviceUID: "uid-headset"))
    }
}

/// AppWatcher.swift 側の snoozeDuration (20分) と同じ値。
/// AudioSwitcherCore はAppKitに依存しない独立モジュールなので実際の定数を直接参照できず、
/// テスト側でも同じ値を明示的に持たせている。
private let snoozeDurationForTest: TimeInterval = 20 * 60
