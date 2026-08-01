import Foundation

/// アプリ切り替え通知1件に対して、AppWatcherが下す判断。
public enum AppWatcherDecision: Equatable {
    case doNothing
    case switchTo(deviceUID: String)
}

/// NSWorkspaceの通知を受けて「今このタイミングでデバイスを切り替えるべきか」を決める純粋関数群。
/// AppKit/CoreAudioには一切依存しない（時刻・接続デバイス集合・現在デバイスは全て引数で受け取る）ので、
/// AppWatcher本体（通知購読・デバウンスなどの配線）から切り離してテストできる。
public enum AppWatcherLogic {

    /// - Parameters:
    ///   - bundleID: アクティブになったアプリのbundle identifier
    ///   - state: 現在のルール・自動切替ON/OFF・スヌーズ状態
    ///   - now: 判定時刻（テストで時刻を注入するため引数化）
    ///   - currentDeviceUID: 現在のデフォルト出力デバイスのUID
    ///   - connectedDeviceUIDs: 現在接続されている出力デバイスのUID集合
    public static func decide(
        bundleID: String?,
        state: RuleStoreState,
        now: Date,
        currentDeviceUID: String?,
        connectedDeviceUIDs: Set<String>
    ) -> AppWatcherDecision {
        guard let bundleID else { return .doNothing }
        guard state.autoSwitchEnabled else { return .doNothing }
        guard !RuleStore.isSnoozed(state, now: now) else { return .doNothing }
        guard let rule = state.rules.first(where: { $0.bundleID == bundleID }) else { return .doNothing }
        guard connectedDeviceUIDs.contains(rule.deviceUID) else { return .doNothing }
        guard rule.deviceUID != currentDeviceUID else { return .doNothing }
        return .switchTo(deviceUID: rule.deviceUID)
    }
}
