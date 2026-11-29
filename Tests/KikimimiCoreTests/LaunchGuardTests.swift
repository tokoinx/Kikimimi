import XCTest
@testable import KikimimiCore

/// 起動の印 (LaunchGuard) と、前の起動が終わりまで行かなかった時の窓の選び (SafeLaunchPrompt)。
/// どれも一時のフォルダで試す (利用者の本物のライブラリには触らない)
final class LaunchGuardTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kikimimi-launch-guard-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private func mark(_ version: String = "Kikimimi 1.0 (1, test)") -> LaunchGuard {
        LaunchGuard(root: root, appVersion: version, startedAt: Date(timeIntervalSince1970: 1_800_000_000))
    }

    private func document(_ title: String) -> SavedDocument {
        SavedDocument(title: title, sourcePath: nil, isRecording: false,
                      createdAt: Date(timeIntervalSince1970: 1_800_000_000), updatedAt: Date(timeIntervalSince1970: 1_800_000_000),
                      languageCode: "en", autoMixedFrom: nil,
                      transcript: Transcript(sourceName: "a.wav", segments: [TranscriptSegment(start: 0, end: 1, text: title)],
                                             language: "en"),
                      notes: "")
    }

    // MARK: 印の読み書き

    func testNoLeftoverWithoutAFile() {
        XCTAssertNil(mark().leftover())
    }

    func testBeginReadingShowingClear() throws {
        let guardian = mark()
        let id = UUID()
        guardian.begin()
        XCTAssertEqual(guardian.leftover(), UnfinishedLaunch(stage: .reading, resultID: nil, appVersion: "Kikimimi 1.0 (1, test)",
                                                             startedAt: Date(timeIntervalSince1970: 1_800_000_000)))
        guardian.reading(id)
        XCTAssertEqual(guardian.leftover()?.stage, .reading)
        XCTAssertEqual(guardian.leftover()?.resultID, id)
        guardian.showing()
        XCTAssertEqual(guardian.leftover()?.stage, .showing)
        XCTAssertNil(guardian.leftover()?.resultID, "the showing stage does not name a result")
        guardian.clear()
        XCTAssertNil(guardian.leftover())
        XCTAssertFalse(FileManager.default.fileExists(atPath: guardian.url.path))
    }

    /// 次の起動 (別の LaunchGuard) から読んでも、段階と ID が返る
    func testLeftoverIsReadByTheNextLaunch() {
        let id = UUID()
        mark().reading(id)
        let next = LaunchGuard(root: root, appVersion: "Kikimimi 2.0 (2, test)")
        XCTAssertEqual(next.leftover()?.stage, .reading)
        XCTAssertEqual(next.leftover()?.resultID, id)
        XCTAssertEqual(next.leftover()?.appVersion, "Kikimimi 1.0 (1, test)", "it reports the version of the launch that left it")
    }

    func testBrokenFileIsUnfinishedWithoutAResult() throws {
        let guardian = mark()
        for bytes in [Data(), Data("{ not json".utf8), Data([0xFF, 0x00, 0xC0]), Data("{\"stage\":\"flying\"}".utf8),
                      Data(repeating: 0x20, count: LaunchGuard.maxFileSize + 1)] {
            try bytes.write(to: guardian.url)
            XCTAssertEqual(guardian.leftover(), UnfinishedLaunch(stage: nil, resultID: nil, appVersion: nil, startedAt: nil))
        }
        // 印のファイルの所がフォルダでも、落ちない
        try FileManager.default.removeItem(at: guardian.url)
        try FileManager.default.createDirectory(at: guardian.url, withIntermediateDirectories: true)
        XCTAssertEqual(guardian.leftover()?.stage, nil)
    }

    /// 印のファイルは、loadAll の読む物に入らない (名前が UUID でない)
    func testTheMarkDoesNotDisturbLoadAll() throws {
        let store = LibraryStore(root: root)
        try store.save(document("one"))
        mark().reading(UUID())
        let loaded = store.loadAll()
        XCTAssertEqual(loaded.documents.count, 1)
        XCTAssertEqual(loaded.setAside, [])
        XCTAssertTrue(FileManager.default.fileExists(atPath: mark().url.path))
    }

    // MARK: 読む直前の口

    func testLoadAllCallsWillReadBeforeEachResult() throws {
        let store = LibraryStore(root: root)
        let docs = [document("a"), document("b"), document("c")]
        for d in docs { try store.save(d) }
        var seen: [UUID] = []
        let loaded = store.loadAll(willRead: { seen.append($0) })
        XCTAssertEqual(Set(seen), Set(docs.map(\.id)))
        XCTAssertEqual(seen, seen.sorted { $0.uuidString < $1.uuidString }, "results are read in the order of their folder names")
        XCTAssertEqual(loaded.documents.count, 3)
    }

    // MARK: とっておいたファイルの並び

    /// 足した物は、段階を書き直しても、次の起動 (別の LaunchGuard の begin の後) にも残り、消すと無くなる
    func testSetAsideListIsKeptUntilCleared() throws {
        let guardian = mark()
        let file = root.appendingPathComponent("AAAA/document.unreadable-1.json")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: file)
        guardian.begin()
        guardian.noteSetAside(file)
        guardian.noteSetAside(file)
        guardian.reading(UUID())
        XCTAssertEqual(guardian.setAsideFiles().map(\.standardizedFileURL), [file.standardizedFileURL], "added once")
        let next = LaunchGuard(root: root, appVersion: "Kikimimi 2.0 (2, test)")
        next.begin()
        next.reading(UUID())
        next.showing()
        XCTAssertEqual(next.setAsideFiles().map(\.standardizedFileURL), [file.standardizedFileURL], "carried to the next mark")
        XCTAssertEqual(next.leftover()?.stage, .showing)
        next.clear()
        XCTAssertEqual(next.setAsideFiles(), [])
        // 印が無い時に足しても、印ができ、並びに入る
        next.noteSetAside(file)
        XCTAssertEqual(next.setAsideFiles().count, 1)
    }

    /// 今は無いファイル・保存先の外・変な場所は、返さない
    func testSetAsideListLeavesOutMissingAndOutsideFiles() throws {
        let guardian = mark()
        let kept = root.appendingPathComponent("BBBB/document.unreadable-2.json")
        try FileManager.default.createDirectory(at: kept.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data("x".utf8).write(to: kept)
        let gone = root.appendingPathComponent("CCCC/document.unreadable-3.json")
        guardian.noteSetAside(kept)
        guardian.noteSetAside(gone)
        guardian.noteSetAside(URL(fileURLWithPath: "/etc/hosts"))
        XCTAssertEqual(guardian.setAsideFiles().map(\.standardizedFileURL), [kept.standardizedFileURL])
        // 手で書いた変な並び: 外を指す・「..」・空・フォルダ
        let state = LaunchGuard.State(startedAt: Date(), appVersion: "v", stage: .reading,
                                      setAside: ["/etc/hosts", "../x", "", "BBBB", "BBBB/./document.unreadable-2.json",
                                                 "BBBB/document.unreadable-2.json"])
        try LibraryStore.encoder().encode(state).write(to: guardian.url)
        XCTAssertEqual(guardian.setAsideFiles().map(\.standardizedFileURL), [kept.standardizedFileURL])
    }

    /// 壊れた印・型の違う並びでは、空 (落ちない)。段階は、今までどおり読める物は読める
    func testBrokenSetAsideListIsEmpty() throws {
        let guardian = mark()
        for text in ["{ not json", "{\"setAside\": 3}", "{\"setAside\": [1, 2]}", "[]"] {
            try Data(text.utf8).write(to: guardian.url)
            XCTAssertEqual(guardian.setAsideFiles(), [])
            XCTAssertNotNil(guardian.leftover())
        }
    }

    /// loadAll は、読めないファイルをとっておいた直後に、didSetAside を呼ぶ
    func testLoadAllCallsDidSetAsideRightAfterSettingAside() throws {
        let store = LibraryStore(root: root)
        try store.save(document("good"))
        let bad = UUID()
        try FileManager.default.createDirectory(at: store.folder(for: bad), withIntermediateDirectories: true)
        try Data("{ not json".utf8).write(to: store.documentURL(for: bad))
        var noted: [URL] = []
        let loaded = store.loadAll(didSetAside: { file in
            XCTAssertTrue(FileManager.default.fileExists(atPath: file.path), "the file is already renamed")
            noted.append(file)
        })
        XCTAssertEqual(noted, loaded.setAside)
        XCTAssertEqual(noted.count, 1)
    }

    // MARK: 窓に出す選び

    func testPromptWhenTheResultIsKnown() {
        let id = UUID()
        let prompt = SafeLaunchPrompt(UnfinishedLaunch(stage: .reading, resultID: id, appVersion: "v", startedAt: nil)) { $0 == id }
        XCTAssertTrue(prompt.knowsResult)
        XCTAssertEqual(prompt.setAsideID, id)
        XCTAssertEqual(prompt.choices, [.skip, .load, .setAside])
        XCTAssertEqual(prompt.defaultChoice, .setAside)
        XCTAssertEqual(prompt.resolve(.setAside), .setAside)
        XCTAssertEqual(prompt.reportLine(choice: .setAside),
                       "SAFE LAUNCH: the last launch did not finish (stage reading, result \(id.uuidString)); choice set-aside")
        XCTAssertEqual(prompt.quitReportLine(),
                       "SAFE LAUNCH: the last launch did not finish (stage reading, result \(id.uuidString)); quit without choosing")
    }

    /// 手で確かめる道具 (tools/monkey/manual_check.sh の write_mark) が、じかに書く形の印を、段階 reading・その ID と読む
    func testLeftoverReadsTheMarkWrittenByTheManualCheckTool() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("launch-guard-manual-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: root) }
        let id = UUID()
        let text = "{\n  \"appVersion\" : \"manual check\",\n  \"readingID\" : \"\(id.uuidString)\",\n"
            + "  \"stage\" : \"reading\",\n  \"startedAt\" : \"2026-11-29T08:47:21Z\"\n}\n"
        try Data(text.utf8).write(to: root.appendingPathComponent(LaunchGuard.fileName))
        let left = try XCTUnwrap(LaunchGuard(root: root, appVersion: "v").leftover())
        XCTAssertEqual(left.stage, .reading)
        XCTAssertEqual(left.resultID, id)
        XCTAssertEqual(left.appVersion, "manual check")
        XCTAssertNotNil(left.startedAt)
    }

    /// 窓のボタンの並び: いちばん前 (位置 0) が「ききみみを終了」で、その後ろが choices の順
    func testButtonOrderPutsQuitFirst() {
        let id = UUID()
        let known = SafeLaunchPrompt(UnfinishedLaunch(stage: .reading, resultID: id, appVersion: "v", startedAt: nil)) { $0 == id }
        XCTAssertEqual(known.buttonCount, 4)
        XCTAssertEqual(known.buttonIndex(of: .skip), 1)
        XCTAssertEqual(known.buttonIndex(of: .load), 2)
        XCTAssertEqual(known.buttonIndex(of: .setAside), 3)
        XCTAssertEqual((0..<5).map { known.choice(atButton: $0) }, [nil, .skip, .load, .setAside, nil])
        let unknown = SafeLaunchPrompt(UnfinishedLaunch(stage: .showing, resultID: nil, appVersion: "v", startedAt: nil)) { _ in true }
        XCTAssertEqual(unknown.buttonCount, 3)
        XCTAssertNil(unknown.buttonIndex(of: .setAside))
        XCTAssertEqual((0..<4).map { unknown.choice(atButton: $0) }, [nil, .skip, .load, nil])
    }

    func testPromptWhenTheResultIsNotKnown() {
        let cases = [
            UnfinishedLaunch(stage: .showing, resultID: nil, appVersion: "v", startedAt: nil),
            UnfinishedLaunch(stage: .reading, resultID: nil, appVersion: "v", startedAt: nil),
            UnfinishedLaunch(stage: nil, resultID: nil, appVersion: nil, startedAt: nil)
        ]
        for unfinished in cases {
            let prompt = SafeLaunchPrompt(unfinished) { _ in true }
            XCTAssertFalse(prompt.knowsResult)
            XCTAssertEqual(prompt.choices, [.skip, .load])
            XCTAssertEqual(prompt.defaultChoice, .load)
            XCTAssertEqual(prompt.resolve(.setAside), .load, "set-aside without a known result loads")
            XCTAssertEqual(prompt.resolve(.skip), .skip)
        }
        XCTAssertEqual(SafeLaunchPrompt(cases[2]) { _ in true }.reportLine(choice: .load),
                       "SAFE LAUNCH: the last launch did not finish (stage unknown, result unknown); choice load")
    }

    /// 読んでいた結果のファイルがもう無い時は、とっておけないので、分からない時と同じ
    func testPromptWhenTheKnownResultIsGone() {
        let prompt = SafeLaunchPrompt(UnfinishedLaunch(stage: .reading, resultID: UUID(), appVersion: "v", startedAt: nil)) { _ in false }
        XCTAssertFalse(prompt.knowsResult)
        XCTAssertEqual(prompt.defaultChoice, .load)
    }

    // MARK: とっておいて読み込む

    func testSetAsideOneResultAndLoadTheRest() throws {
        let store = LibraryStore(root: root)
        let docs = [document("a"), document("b"), document("c")]
        for d in docs { try store.save(d) }
        let target = docs[1].id
        let date = Date(timeIntervalSince1970: 1_800_000_000)
        let aside = try XCTUnwrap(store.setAside(id: target, date: date))
        XCTAssertEqual(aside.deletingLastPathComponent().lastPathComponent, target.uuidString)
        XCTAssertTrue(aside.lastPathComponent.hasPrefix("document.unreadable-"))
        XCTAssertTrue(aside.lastPathComponent.hasSuffix(".json"))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.documentURL(for: target).path))
        let loaded = store.loadAll()
        XCTAssertEqual(Set(loaded.documents.map(\.id)), Set([docs[0].id, docs[2].id]))
        XCTAssertEqual(loaded.setAside, [], "loadAll does not set aside anything else")
        // 同じ日時でもう 1 度とっておいても、前のファイルを上書きしない
        try store.save(docs[1])
        let second = try XCTUnwrap(store.setAside(id: target, date: date))
        XCTAssertNotEqual(second, aside)
        XCTAssertTrue(FileManager.default.fileExists(atPath: aside.path))
        // 無い結果は、何もしない
        XCTAssertNil(store.setAside(id: UUID()))
    }

    // MARK: 確認用の環境変数

    func testSelfTestHooksAreReadOnlyInSelfTestLaunches() {
        let id = UUID()
        let env = ["KIKIMIMI_SAFE_LAUNCH_CHOICE": "set-aside", "KIKIMIMI_SELFTEST_CRASH_ON_READ": id.uuidString,
                   "KIKIMIMI_SELFTEST_CRASH_AFTER_LOAD": "1"]
        let selfTest = SafeLaunchSelfTestHooks(mode: .selfTest, environment: env)
        XCTAssertEqual(selfTest.choice, .setAside)
        XCTAssertEqual(selfTest.crashOnRead, id)
        XCTAssertTrue(selfTest.crashAfterLoad)
        for mode in [LaunchMode.app, .tool] {
            let normal = SafeLaunchSelfTestHooks(mode: mode, environment: env)
            XCTAssertEqual(normal.choice, .load)
            XCTAssertNil(normal.crashOnRead)
            XCTAssertFalse(normal.crashAfterLoad)
        }
        XCTAssertEqual(SafeLaunchSelfTestHooks(mode: .selfTest, environment: [:]).choice, .load)
        XCTAssertEqual(SafeLaunchSelfTestHooks(mode: .selfTest, environment: ["KIKIMIMI_SAFE_LAUNCH_CHOICE": "nope"]).choice, .load)
        XCTAssertEqual(SafeLaunchSelfTestHooks(mode: .selfTest, environment: ["KIKIMIMI_SAFE_LAUNCH_CHOICE": "skip"]).choice, .skip)
    }

    /// 窓のボタンを押させる形 (press-…・wait) と、ふつうの終了 (QUIT_AFTER_LOAD) は、確認用の起動の時だけ読む
    func testSelfTestPressAndQuitAreReadOnlyInSelfTestLaunches() {
        for press in SafeLaunchPress.allCases {
            let env = ["KIKIMIMI_SAFE_LAUNCH_CHOICE": press.rawValue, "KIKIMIMI_SELFTEST_QUIT_AFTER_LOAD": "1"]
            let selfTest = SafeLaunchSelfTestHooks(mode: .selfTest, environment: env)
            XCTAssertEqual(selfTest.press, press)
            XCTAssertTrue(selfTest.quitAfterLoad)
            for mode in [LaunchMode.app, .tool] {
                let normal = SafeLaunchSelfTestHooks(mode: mode, environment: env)
                XCTAssertNil(normal.press)
                XCTAssertFalse(normal.quitAfterLoad)
            }
        }
        XCTAssertNil(SafeLaunchSelfTestHooks(mode: .selfTest, environment: ["KIKIMIMI_SAFE_LAUNCH_CHOICE": "skip"]).press)
        XCTAssertEqual(SafeLaunchPress.pressDefault.choice, nil)
        XCTAssertEqual(SafeLaunchPress.wait.choice, nil)
        XCTAssertEqual(SafeLaunchPress.pressSetAside.choice, .setAside)
        XCTAssertEqual(SafeLaunchPress.pressSkip.choice, .skip)
        XCTAssertEqual(SafeLaunchPress.pressLoad.choice, .load)
        XCTAssertNil(SafeLaunchPress.pressQuit.choice)
        XCTAssertNil(SafeLaunchPress.keyReturn.choice)
        XCTAssertNil(SafeLaunchPress.keyQuit.choice)
    }

    /// ふつうの終了で結果を書くのは、終了をする形 (QUIT_AFTER_LOAD・press-quit・key-quit・wait) の時だけ
    func testReportsOnQuitOnlyForQuittingForms() {
        func hooks(_ env: [String: String]) -> SafeLaunchSelfTestHooks { SafeLaunchSelfTestHooks(mode: .selfTest, environment: env) }
        for value in ["press-quit", "key-quit", "wait"] {
            XCTAssertTrue(hooks(["KIKIMIMI_SAFE_LAUNCH_CHOICE": value]).reportsOnQuit, value)
        }
        for value in ["press-default", "press-load", "press-skip", "press-set-aside", "key-return", "load", "skip"] {
            XCTAssertFalse(hooks(["KIKIMIMI_SAFE_LAUNCH_CHOICE": value]).reportsOnQuit, value)
        }
        XCTAssertTrue(hooks(["KIKIMIMI_SELFTEST_QUIT_AFTER_LOAD": "1"]).reportsOnQuit)
    }

    /// 本物の Finder を開く口 (KIKIMIMI_SELFTEST_REAL_FINDER=1) は、確認用の起動の時だけ読む
    func testRealFinderIsReadOnlyInSelfTestLaunches() {
        let env = ["KIKIMIMI_SELFTEST_REAL_FINDER": "1"]
        XCTAssertTrue(SafeLaunchSelfTestHooks(mode: .selfTest, environment: env).realFinder)
        XCTAssertFalse(SafeLaunchSelfTestHooks(mode: .selfTest, environment: [:]).realFinder)
        for mode in [LaunchMode.app, .tool] {
            XCTAssertFalse(SafeLaunchSelfTestHooks(mode: mode, environment: env).realFinder)
        }
    }
}
