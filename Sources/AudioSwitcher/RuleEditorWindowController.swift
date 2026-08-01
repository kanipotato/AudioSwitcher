import Cocoa
import AudioSwitcherCore

/// 登録済みの自動切替ルールを一覧表示し、削除できるだけの簡易ウィンドウ。
/// ルールの追加はメニューの「現在のアプリにルールを追加」から行う設計なので、
/// ここでは閲覧と削除だけを扱う。
final class RuleEditorWindowController: NSWindowController, NSTableViewDataSource, NSTableViewDelegate {

    private let tableView = NSTableView()
    private var rules: [AutoSwitchRule] = []
    private let defaults: UserDefaults

    init(defaults: UserDefaults = .standard) {
        self.defaults = defaults
        let window = NSWindow(
            contentRect: NSRect(x: 0, y: 0, width: 420, height: 260),
            styleMask: [.titled, .closable],
            backing: .buffered,
            defer: false
        )
        window.title = "自動切替ルール"
        window.center()
        super.init(window: window)
        setupUI()
        reload()
    }

    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    private func setupUI() {
        guard let contentView = window?.contentView else { return }

        let scrollView = NSScrollView(frame: NSRect(x: 12, y: 44, width: 396, height: 204))
        scrollView.autoresizingMask = [.width, .height]
        scrollView.hasVerticalScroller = true
        scrollView.borderType = .bezelBorder

        tableView.dataSource = self
        tableView.delegate = self
        tableView.usesAlternatingRowBackgroundColors = true

        let appColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("app"))
        appColumn.title = "アプリ"
        appColumn.width = 230
        let deviceColumn = NSTableColumn(identifier: NSUserInterfaceItemIdentifier("device"))
        deviceColumn.title = "デバイス"
        deviceColumn.width = 150
        tableView.addTableColumn(appColumn)
        tableView.addTableColumn(deviceColumn)
        tableView.headerView = NSTableHeaderView()

        scrollView.documentView = tableView
        contentView.addSubview(scrollView)

        let deleteButton = NSButton(
            title: "選択したルールを削除",
            target: self,
            action: #selector(deleteSelected)
        )
        deleteButton.frame = NSRect(x: 12, y: 10, width: 190, height: 28)
        contentView.addSubview(deleteButton)

        let closeButton = NSButton(
            title: "閉じる",
            target: self,
            action: #selector(closeWindow)
        )
        closeButton.frame = NSRect(x: 328, y: 10, width: 80, height: 28)
        contentView.addSubview(closeButton)
    }

    func reload() {
        rules = RuleStore.load(from: defaults).rules
        tableView.reloadData()
    }

    @objc private func deleteSelected() {
        let row = tableView.selectedRow
        guard row >= 0, row < rules.count else {
            NSSound.beep()
            return
        }
        let bundleID = rules[row].bundleID
        let state = RuleStore.load(from: defaults)
        let newState = RuleStore.remove(bundleID: bundleID, from: state)
        RuleStore.save(newState, to: defaults)
        reload()
    }

    @objc private func closeWindow() {
        window?.close()
    }

    // MARK: - NSTableViewDataSource / Delegate

    func numberOfRows(in tableView: NSTableView) -> Int {
        rules.count
    }

    func tableView(_ tableView: NSTableView, viewFor tableColumn: NSTableColumn?, row: Int) -> NSView? {
        guard row < rules.count else { return nil }
        let text = tableColumn?.identifier.rawValue == "app" ? rules[row].bundleID : rules[row].deviceName
        return NSTextField(labelWithString: text)
    }
}
