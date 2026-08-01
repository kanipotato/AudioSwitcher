import Cocoa
import CoreAudio
import AudioSwitcherCore

// MARK: - CoreAudio ラッパー

struct AudioDevice {
    let id: AudioDeviceID
    let name: String
    let uid: String
}

enum AudioOutput {

    /// 出力ストリームを持つデバイスだけを列挙する
    static func outputDevices() -> [AudioDevice] {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDevices,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size
        ) == noErr else { return [] }

        let count = Int(size) / MemoryLayout<AudioDeviceID>.size
        var ids = [AudioDeviceID](repeating: 0, count: count)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &ids
        ) == noErr else { return [] }

        // サイズ取得後にデバイスが減った場合、末尾に無効なID(0)が残るため
        // 実際に返却されたサイズまで切り詰める
        ids = Array(ids.prefix(Int(size) / MemoryLayout<AudioDeviceID>.size))

        return ids.compactMap { id in
            guard hasOutputStreams(id), let name = deviceName(id), let uid = deviceUID(id) else { return nil }
            return AudioDevice(id: id, name: name, uid: uid)
        }
    }

    /// 出力スコープにストリームがあるか（= スピーカー系デバイスか）
    private static func hasOutputStreams(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyStreams,
            mScope: kAudioObjectPropertyScopeOutput,
            mElement: kAudioObjectPropertyElementMain
        )
        var size: UInt32 = 0
        guard AudioObjectGetPropertyDataSize(id, &address, 0, nil, &size) == noErr else {
            return false
        }
        return size > 0
    }

    private static func deviceName(_ id: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceNameCFString,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var name: CFString?
        var size = UInt32(MemoryLayout<CFString?>.size)
        let err = withUnsafeMutablePointer(to: &name) { ptr in
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, ptr)
        }
        guard err == noErr, let name else { return nil }
        return name as String
    }

    /// デバイスの永続識別子（UID）。AudioDeviceIDと違い再起動やホットプラグをまたいで安定なので、
    /// 自動切替ルールの保存にはこちらを使う。
    static func deviceUID(_ id: AudioDeviceID) -> String? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioDevicePropertyDeviceUID,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var uid: CFString?
        var size = UInt32(MemoryLayout<CFString?>.size)
        let err = withUnsafeMutablePointer(to: &uid) { ptr in
            AudioObjectGetPropertyData(id, &address, 0, nil, &size, ptr)
        }
        guard err == noErr, let uid else { return nil }
        return uid as String
    }

    /// UIDから現在のAudioDeviceIDを逆引きする。ルール適用時（保存されたUID→今のID）に使う。
    /// 該当デバイスが未接続の場合はnil。
    static func deviceID(forUID uid: String) -> AudioDeviceID? {
        outputDevices().first(where: { $0.uid == uid })?.id
    }

    static func defaultOutputDeviceID() -> AudioDeviceID? {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        guard AudioObjectGetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil, &size, &id
        ) == noErr else { return nil }
        return id
    }

    @discardableResult
    static func setDefaultOutputDevice(_ id: AudioDeviceID) -> Bool {
        var address = AudioObjectPropertyAddress(
            mSelector: kAudioHardwarePropertyDefaultOutputDevice,
            mScope: kAudioObjectPropertyScopeGlobal,
            mElement: kAudioObjectPropertyElementMain
        )
        var id = id
        return AudioObjectSetPropertyData(
            AudioObjectID(kAudioObjectSystemObject), &address, 0, nil,
            UInt32(MemoryLayout<AudioDeviceID>.size), &id
        ) == noErr
    }
}

// MARK: - メニューバー常駐アプリ

final class AppDelegate: NSObject, NSApplicationDelegate, NSMenuDelegate {

    private var statusItem: NSStatusItem!
    private let appWatcher = AppWatcher()
    private var ruleEditorWindowController: RuleEditorWindowController?

    func applicationDidFinishLaunching(_ notification: Notification) {
        statusItem = NSStatusBar.system.statusItem(withLength: NSStatusItem.squareLength)
        if let button = statusItem.button {
            button.image = NSImage(
                systemSymbolName: "headphones",
                accessibilityDescription: "Audio Output Switcher"
            )
        }
        let menu = NSMenu()
        // メニューを開くたびに menuNeedsUpdate で再構築する（ホットプラグ対応）
        menu.delegate = self
        statusItem.menu = menu

        appWatcher.start()
    }

    func applicationWillTerminate(_ notification: Notification) {
        appWatcher.stop()
    }

    func menuNeedsUpdate(_ menu: NSMenu) {
        menu.removeAllItems()

        let currentID = AudioOutput.defaultOutputDeviceID()
        let devices = AudioOutput.outputDevices()

        if devices.isEmpty {
            menu.addItem(withTitle: "出力デバイスが見つかりません", action: nil, keyEquivalent: "")
        }
        for device in devices {
            let item = NSMenuItem(
                title: device.name,
                action: #selector(selectDevice(_:)),
                keyEquivalent: ""
            )
            item.target = self
            item.representedObject = NSNumber(value: device.id)
            item.state = (device.id == currentID) ? .on : .off
            menu.addItem(item)
        }

        menu.addItem(.separator())
        addAutoSwitchItems(to: menu, devices: devices)

        menu.addItem(.separator())
        let quit = NSMenuItem(
            title: "AudioSwitcher を終了",
            action: #selector(NSApplication.terminate(_:)),
            keyEquivalent: "q"
        )
        quit.target = NSApp
        menu.addItem(quit)
    }

    @objc private func selectDevice(_ sender: NSMenuItem) {
        guard let number = sender.representedObject as? NSNumber else { return }
        let id = AudioDeviceID(number.uint32Value)
        if !AudioOutput.setDefaultOutputDevice(id) {
            NSSound.beep()
        } else {
            // 手動でメニューから選んだ瞬間だけを「手動操作」として記録し、自動切替を一時停止する
            appWatcher.recordManualSwitch()
        }
    }

    // MARK: - 自動切替ルール関連のメニュー

    private func addAutoSwitchItems(to menu: NSMenu, devices: [AudioDevice]) {
        let state = RuleStore.load(from: .standard)

        let autoSwitchItem: NSMenuItem
        if RuleStore.isSnoozed(state, now: Date()) {
            autoSwitchItem = NSMenuItem(
                title: "自動切替（20分停止中・クリックで再開）",
                action: #selector(toggleAutoSwitchOrClearSnooze),
                keyEquivalent: ""
            )
        } else {
            autoSwitchItem = NSMenuItem(
                title: state.autoSwitchEnabled ? "自動切替: ON" : "自動切替: OFF",
                action: #selector(toggleAutoSwitchOrClearSnooze),
                keyEquivalent: ""
            )
            autoSwitchItem.state = state.autoSwitchEnabled ? .on : .off
        }
        autoSwitchItem.target = self
        menu.addItem(autoSwitchItem)

        let addRuleItem = NSMenuItem(title: "現在のアプリにルールを追加", action: nil, keyEquivalent: "")
        if let bundleID = appWatcher.lastForegroundBundleID, !devices.isEmpty {
            let submenu = NSMenu()
            for device in devices {
                let deviceItem = NSMenuItem(
                    title: device.name,
                    action: #selector(addRuleForCurrentApp(_:)),
                    keyEquivalent: ""
                )
                deviceItem.target = self
                deviceItem.representedObject = AddRulePayload(
                    bundleID: bundleID, deviceUID: device.uid, deviceName: device.name
                )
                submenu.addItem(deviceItem)
            }
            addRuleItem.title = "現在のアプリ(\(appDisplayName(for: bundleID)))にルールを追加"
            addRuleItem.submenu = submenu
        } else {
            addRuleItem.title = "現在のアプリにルールを追加（対象アプリなし）"
        }
        menu.addItem(addRuleItem)

        let editRulesItem = NSMenuItem(
            title: "ルールを編集...",
            action: #selector(openRuleEditor),
            keyEquivalent: ""
        )
        editRulesItem.target = self
        menu.addItem(editRulesItem)
    }

    @objc private func toggleAutoSwitchOrClearSnooze() {
        var state = RuleStore.load(from: .standard)
        if RuleStore.isSnoozed(state, now: Date()) {
            state = RuleStore.snoozeCleared(state)
        } else {
            state.autoSwitchEnabled.toggle()
        }
        RuleStore.save(state, to: .standard)
    }

    @objc private func addRuleForCurrentApp(_ sender: NSMenuItem) {
        guard let payload = sender.representedObject as? AddRulePayload else { return }
        let state = RuleStore.load(from: .standard)
        let rule = AutoSwitchRule(
            bundleID: payload.bundleID, deviceUID: payload.deviceUID, deviceName: payload.deviceName
        )
        let result = RuleStore.upsert(rule, into: state)
        if result.didAdd {
            RuleStore.save(result.state, to: .standard)
        } else {
            // ルール数の上限(50件)に達している
            NSSound.beep()
        }
    }

    @objc private func openRuleEditor() {
        if ruleEditorWindowController == nil {
            ruleEditorWindowController = RuleEditorWindowController()
        }
        ruleEditorWindowController?.reload()
        ruleEditorWindowController?.window?.makeKeyAndOrderFront(nil)
        NSApp.activate(ignoringOtherApps: true)
    }

    private func appDisplayName(for bundleID: String) -> String {
        if let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID),
           let bundle = Bundle(url: url),
           let name = bundle.infoDictionary?["CFBundleName"] as? String {
            return name
        }
        return bundleID
    }
}

/// 「現在のアプリにルールを追加」サブメニューの各デバイス項目にぶら下げる、
/// 追加対象(アプリ・デバイス)をまとめて運ぶための小さなペイロード。
/// NSMenuItem.representedObject はAnyObjectである必要があるためNSObjectを継承する。
final class AddRulePayload: NSObject {
    let bundleID: String
    let deviceUID: String
    let deviceName: String

    init(bundleID: String, deviceUID: String, deviceName: String) {
        self.bundleID = bundleID
        self.deviceUID = deviceUID
        self.deviceName = deviceName
    }
}

let app = NSApplication.shared
let delegate = AppDelegate()
app.delegate = delegate
// Dockに出さない常駐アプリ（Info.plist の LSUIElement とあわせて accessory 指定）
app.setActivationPolicy(.accessory)
app.run()
