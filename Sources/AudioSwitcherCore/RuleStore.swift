import Foundation

/// 「このアプリがアクティブになったらこのデバイスに切り替える」というルール1件分。
/// デバイスは AudioDeviceID ではなく UID で保持する。AudioDeviceID はCoreAudioが実行時に
/// 割り当てる一時的な値で、再起動やデバイスの抜き差しで変わってしまうため、
/// 再起動をまたいで保存する値としては使えない。
public struct AutoSwitchRule: Codable, Equatable {
    public let bundleID: String
    public let deviceUID: String
    /// 表示用。UIDのデバイスが現在未接続でも、メニューやルール編集画面に名前を出すために保持する。
    public let deviceName: String

    public init(bundleID: String, deviceUID: String, deviceName: String) {
        self.bundleID = bundleID
        self.deviceUID = deviceUID
        self.deviceName = deviceName
    }
}

/// ルール一式と、自動切替のON/OFF・スヌーズ状態をまとめて保存する。
public struct RuleStoreState: Codable, Equatable {
    public var rules: [AutoSwitchRule]
    public var autoSwitchEnabled: Bool
    /// 手動でデバイスを選んだ直後、この日時までは自動切替を一時停止する。
    public var snoozeUntil: Date?

    public init(rules: [AutoSwitchRule], autoSwitchEnabled: Bool, snoozeUntil: Date?) {
        self.rules = rules
        self.autoSwitchEnabled = autoSwitchEnabled
        self.snoozeUntil = snoozeUntil
    }

    public static let empty = RuleStoreState(rules: [], autoSwitchEnabled: true, snoozeUntil: nil)
}

public enum RuleStore {

    /// ルール数の上限。無限に増やせるとメニューが破綻するため制限する。
    public static let maxRuleCount = 50

    private static let defaultsKey = "AudioSwitcher.RuleStoreState"

    /// 壊れている・存在しない場合は空状態を返す。例外は投げない。
    public static func load(from defaults: UserDefaults) -> RuleStoreState {
        guard let data = defaults.data(forKey: defaultsKey) else { return .empty }
        guard let state = try? JSONDecoder().decode(RuleStoreState.self, from: data) else { return .empty }
        return state
    }

    public static func save(_ state: RuleStoreState, to defaults: UserDefaults) {
        guard let data = try? JSONEncoder().encode(state) else { return }
        defaults.set(data, forKey: defaultsKey)
    }

    /// 同じbundleIDのルールが既にあれば上書き（この場合は上限チェックをしない）。
    /// 新規追加でルール数が上限を超える場合は追加せず、didAdd: false を返す。
    public static func upsert(
        _ rule: AutoSwitchRule,
        into state: RuleStoreState
    ) -> (state: RuleStoreState, didAdd: Bool) {
        var newState = state
        if let index = newState.rules.firstIndex(where: { $0.bundleID == rule.bundleID }) {
            newState.rules[index] = rule
            return (newState, true)
        }
        guard newState.rules.count < maxRuleCount else {
            return (state, false)
        }
        newState.rules.append(rule)
        return (newState, true)
    }

    public static func remove(bundleID: String, from state: RuleStoreState) -> RuleStoreState {
        var newState = state
        newState.rules.removeAll { $0.bundleID == bundleID }
        return newState
    }

    /// now < snoozeUntil の間だけスヌーズ中とみなす。snoozeUntilちょうどはスヌーズ終了済み扱い。
    public static func isSnoozed(_ state: RuleStoreState, now: Date) -> Bool {
        guard let until = state.snoozeUntil else { return false }
        return now < until
    }

    public static func snoozed(_ state: RuleStoreState, until: Date) -> RuleStoreState {
        var newState = state
        newState.snoozeUntil = until
        return newState
    }

    public static func snoozeCleared(_ state: RuleStoreState) -> RuleStoreState {
        var newState = state
        newState.snoozeUntil = nil
        return newState
    }
}
