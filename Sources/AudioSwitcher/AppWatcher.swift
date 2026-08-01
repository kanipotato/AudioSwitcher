import Cocoa
import AudioSwitcherCore

/// 手動でデバイスを選んだ後、自動切替を一時停止する猶予（スヌーズ）時間。
/// 仮の値。後で調整する前提で定数化してある。
let snoozeDuration: TimeInterval = 20 * 60

/// アプリ切り替え通知を受けてからルールを適用するまでの待ち時間（デバウンス）。
/// Cmd+Tabでアプリを行き来しただけで切替が連発するのを防ぐ。
/// 仮の値。後で調整する前提で定数化してある。
let debounceInterval: TimeInterval = 0.8

/// NSWorkspaceのアプリ切り替え通知を監視し、デバウンスしたうえでAppWatcherLogicに判断を委ね、
/// 実際にデフォルト出力デバイスを切り替える配線部分。
/// 判断ロジック自体(AppWatcherLogic.decide)はAudioSwitcherCoreに切り出してあるので、
/// ここは「通知を受ける→待つ→ロジックに聞く→CoreAudioを叩く」という配線に専念する。
final class AppWatcher {
    private let defaults: UserDefaults
    private var observer: NSObjectProtocol?
    private var pendingWorkItem: DispatchWorkItem?

    /// 直近にアクティブになった（自分自身を除く）アプリのbundle identifier。
    /// 「現在のアプリにルールを追加」メニューの対象を決めるのに使う。
    private(set) var lastForegroundBundleID: String?

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
    }

    func start() {
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification,
            object: nil,
            queue: .main
        ) { [weak self] notification in
            self?.handleActivation(notification)
        }
    }

    func stop() {
        if let observer {
            NSWorkspace.shared.notificationCenter.removeObserver(observer)
        }
        observer = nil
        pendingWorkItem?.cancel()
        pendingWorkItem = nil
    }

    private func handleActivation(_ notification: Notification) {
        guard
            let app = notification.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
            let bundleID = app.bundleIdentifier,
            bundleID != Bundle.main.bundleIdentifier
        else { return }

        lastForegroundBundleID = bundleID

        // デバウンス: 待っている間に別のアプリがアクティブになったら、前の通知は破棄する
        pendingWorkItem?.cancel()
        let workItem = DispatchWorkItem { [weak self] in
            self?.applyRule(for: bundleID)
        }
        pendingWorkItem = workItem
        DispatchQueue.main.asyncAfter(deadline: .now() + debounceInterval, execute: workItem)
    }

    private func applyRule(for bundleID: String) {
        let state = RuleStore.load(from: defaults)
        let connectedDevices = AudioOutput.outputDevices()
        let connectedUIDs = Set(connectedDevices.map { $0.uid })
        let currentUID = AudioOutput.defaultOutputDeviceID().flatMap(AudioOutput.deviceUID(_:))

        let decision = AppWatcherLogic.decide(
            bundleID: bundleID,
            state: state,
            now: Date(),
            currentDeviceUID: currentUID,
            connectedDeviceUIDs: connectedUIDs
        )

        guard case .switchTo(let deviceUID) = decision,
              let targetID = AudioOutput.deviceID(forUID: deviceUID)
        else { return }

        AudioOutput.setDefaultOutputDevice(targetID)
    }

    /// 手動操作（メニューから直接デバイスを選んだ）を記録し、スヌーズを開始する。
    func recordManualSwitch(now: Date = Date()) {
        var state = RuleStore.load(from: defaults)
        state = RuleStore.snoozed(state, until: now.addingTimeInterval(snoozeDuration))
        RuleStore.save(state, to: defaults)
    }
}
