import XCTest
@testable import AudioSwitcherCore

final class RuleStoreTests: XCTestCase {

    private var defaults: UserDefaults!
    private let suiteName = "RuleStoreTests"

    override func setUp() {
        super.setUp()
        defaults = UserDefaults(suiteName: suiteName)
        defaults.removePersistentDomain(forName: suiteName)
    }

    override func tearDown() {
        defaults.removePersistentDomain(forName: suiteName)
        defaults = nil
        super.tearDown()
    }

    private func makeRule(_ bundleID: String, uid: String = "uid-1", name: String = "スピーカー") -> AutoSwitchRule {
        AutoSwitchRule(bundleID: bundleID, deviceUID: uid, deviceName: name)
    }

    // MARK: - load

    func test_load_返り値_空のUserDefaultsからは空状態が返る() {
        let state = RuleStore.load(from: defaults)
        XCTAssertEqual(state, .empty)
    }

    func test_load_返り値_壊れたJSONからは空状態が返り例外は投げない() {
        defaults.set("これはJSONじゃない".data(using: .utf8), forKey: "AudioSwitcher.RuleStoreState")
        let state = RuleStore.load(from: defaults)
        XCTAssertEqual(state, .empty)
    }

    func test_saveしたものをloadすると同じ内容が返る() {
        let rule = makeRule("com.zoom.xos")
        let state = RuleStoreState(rules: [rule], autoSwitchEnabled: false, snoozeUntil: Date(timeIntervalSince1970: 1000))
        RuleStore.save(state, to: defaults)
        let loaded = RuleStore.load(from: defaults)
        XCTAssertEqual(loaded, state)
    }

    // MARK: - upsert

    func test_upsert_新規bundleIDは追加されdidAddはtrue() {
        let result = RuleStore.upsert(makeRule("com.zoom.xos"), into: .empty)
        XCTAssertTrue(result.didAdd)
        XCTAssertEqual(result.state.rules.count, 1)
        XCTAssertEqual(result.state.rules.first?.bundleID, "com.zoom.xos")
    }

    func test_upsert_同じbundleIDは上書きされ件数は増えない() {
        let first = RuleStore.upsert(makeRule("com.zoom.xos", uid: "uid-old", name: "旧デバイス"), into: .empty)
        let result = RuleStore.upsert(makeRule("com.zoom.xos", uid: "uid-new", name: "新デバイス"), into: first.state)

        XCTAssertTrue(result.didAdd)
        XCTAssertEqual(result.state.rules.count, 1)
        XCTAssertEqual(result.state.rules.first?.deviceUID, "uid-new")
        XCTAssertEqual(result.state.rules.first?.deviceName, "新デバイス")
    }

    func test_upsert_上限50件を超える新規追加は失敗し状態は変化しない() {
        var state = RuleStoreState.empty
        for i in 0..<RuleStore.maxRuleCount {
            state = RuleStore.upsert(makeRule("com.example.app\(i)"), into: state).state
        }
        XCTAssertEqual(state.rules.count, RuleStore.maxRuleCount)

        let result = RuleStore.upsert(makeRule("com.example.overflow"), into: state)

        XCTAssertFalse(result.didAdd)
        XCTAssertEqual(result.state, state)
        XCTAssertEqual(result.state.rules.count, RuleStore.maxRuleCount)
    }

    func test_upsert_上限に達していても既存bundleIDの上書きは成功する() {
        var state = RuleStoreState.empty
        for i in 0..<RuleStore.maxRuleCount {
            state = RuleStore.upsert(makeRule("com.example.app\(i)"), into: state).state
        }

        let result = RuleStore.upsert(makeRule("com.example.app0", uid: "uid-updated"), into: state)

        XCTAssertTrue(result.didAdd)
        XCTAssertEqual(result.state.rules.count, RuleStore.maxRuleCount)
        XCTAssertEqual(result.state.rules.first(where: { $0.bundleID == "com.example.app0" })?.deviceUID, "uid-updated")
    }

    // MARK: - remove

    func test_remove_存在するbundleIDのルールが削除される() {
        let added = RuleStore.upsert(makeRule("com.zoom.xos"), into: .empty).state
        let result = RuleStore.remove(bundleID: "com.zoom.xos", from: added)
        XCTAssertTrue(result.rules.isEmpty)
    }

    func test_remove_存在しないbundleIDを指定しても何も起きない() {
        let added = RuleStore.upsert(makeRule("com.zoom.xos"), into: .empty).state
        let result = RuleStore.remove(bundleID: "com.notexist.app", from: added)
        XCTAssertEqual(result, added)
    }

    // MARK: - isSnoozed

    func test_isSnoozed_snoozeUntilがnilならfalse() {
        let state = RuleStoreState(rules: [], autoSwitchEnabled: true, snoozeUntil: nil)
        XCTAssertFalse(RuleStore.isSnoozed(state, now: Date()))
    }

    func test_isSnoozed_境界_snoozeUntilの直前はtrue() {
        let until = Date(timeIntervalSince1970: 1_000_000)
        let state = RuleStoreState(rules: [], autoSwitchEnabled: true, snoozeUntil: until)
        let justBefore = until.addingTimeInterval(-0.001)
        XCTAssertTrue(RuleStore.isSnoozed(state, now: justBefore))
    }

    func test_isSnoozed_境界_snoozeUntilちょうどはfalse() {
        let until = Date(timeIntervalSince1970: 1_000_000)
        let state = RuleStoreState(rules: [], autoSwitchEnabled: true, snoozeUntil: until)
        XCTAssertFalse(RuleStore.isSnoozed(state, now: until))
    }

    func test_isSnoozed_境界_snoozeUntilの直後はfalse() {
        let until = Date(timeIntervalSince1970: 1_000_000)
        let state = RuleStoreState(rules: [], autoSwitchEnabled: true, snoozeUntil: until)
        let justAfter = until.addingTimeInterval(0.001)
        XCTAssertFalse(RuleStore.isSnoozed(state, now: justAfter))
    }

    // MARK: - snoozed / snoozeCleared

    func test_snoozed_snoozeUntilが指定した日時になる() {
        let until = Date(timeIntervalSince1970: 5000)
        let result = RuleStore.snoozed(.empty, until: until)
        XCTAssertEqual(result.snoozeUntil, until)
    }

    func test_snoozeCleared_snoozeUntilがnilになる() {
        let snoozed = RuleStore.snoozed(.empty, until: Date())
        let cleared = RuleStore.snoozeCleared(snoozed)
        XCTAssertNil(cleared.snoozeUntil)
    }
}
