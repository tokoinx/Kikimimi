import Foundation
import XCTest
@testable import KikimimiCore

/// 履歴の置き場 (保存・一覧・読む・消す・上限・同じ中身・blobs の掃除・読めない index) と、戻す時の案
final class ModelVersionStoreTests: XCTestCase {
    private var root: URL!

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory
            .appendingPathComponent("kikimimi-model-versions-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root)
    }

    private var store: ModelVersionStore { ModelVersionStore(directory: root.appendingPathComponent("ModelVersions")) }

    /// 差分の無い状態 (見本の状態の差分は、中身のファイルが無いので、保存できない)
    private func plain(settings extra: [SettingKey: SettingValue] = [:]) -> ModelState {
        var state = ModelStateTests.state(settings: extra)
        state.adapters = []
        return state
    }

    /// 差分のファイル (中身と、その参照)
    private func adapterFile(_ text: String, kind: AdapterKind = .audit) throws -> (url: URL, ref: AdapterReference) {
        let url = root.appendingPathComponent("adapter-\(UUID().uuidString).gguf")
        let data = Data(text.utf8)
        try data.write(to: url)
        return (url, AdapterReference(kind: kind, modelKey: "qwen3.5-4b", fileName: url.lastPathComponent,
                                      size: Int64(data.count), sha256: ModelDigest.sha256(data)))
    }

    private func blobCount() -> Int {
        let blobs = store.directory.appendingPathComponent("blobs")
        return ((try? FileManager.default.contentsOfDirectory(atPath: blobs.path)) ?? []).filter { $0.hasSuffix(".gguf") }.count
    }

    func testFileDigestMatchesTheData() throws {
        let file = try adapterFile("hello adapter")
        XCTAssertEqual(try ModelDigest.sha256(fileAt: file.url), file.ref.sha256)
        // 空の文の SHA-256 (よく知られた値)
        XCTAssertEqual(ModelDigest.sha256(Data()), "e3b0c44298fc1c149afbf4c8996fb92427ae41e4649b934ca495991b7852b855")
    }

    func testSaveListLoadRenameDelete() throws {
        let file = try adapterFile("adapter one")
        var state = plain()
        state.adapters = [file.ref]
        let saved = try store.save(state, label: "  first\tversion\n", origin: .manual, adapterFiles: [file.ref.sha256: file.url],
                                   date: ModelStateTests.date)
        XCTAssertFalse(saved.reused)
        XCTAssertEqual(saved.info.label, "first version")
        XCTAssertEqual(saved.info.summary.ledgerEntries, 3)
        XCTAssertEqual(saved.info.summary.memorySentences, 2)
        XCTAssertEqual(saved.info.summary.memoryTerms, 1)
        XCTAssertEqual(saved.info.summary.instructionLengths["audit"], "Keep brand names.".count)
        XCTAssertEqual(saved.info.summary.instructionLengths["chat"], 0)
        XCTAssertEqual(saved.info.summary.adapters, 1)
        XCTAssertEqual(saved.info.fingerprints, state.fingerprints)
        XCTAssertEqual(try store.load(saved.info.id), state)
        XCTAssertEqual(blobCount(), 1)
        XCTAssertNotNil(store.adapterURL(sha256: file.ref.sha256))
        XCTAssertEqual(try Data(contentsOf: XCTUnwrap(store.adapterURL(sha256: file.ref.sha256))), Data("adapter one".utf8))
        // 一覧は新しい順
        let later = try store.save(plain(settings: [.useVAD: .bool(false)]), origin: .manual,
                                   date: ModelStateTests.date.addingTimeInterval(60))
        XCTAssertEqual(store.list().versions.map(\.id), [later.info.id, saved.info.id])
        XCTAssertNil(store.list().setAside)
        // 札を変える (80 字まで)
        let renamed = try store.rename(saved.info.id, label: String(repeating: "あ", count: 100))
        XCTAssertEqual(renamed.label.count, ModelVersionInfo.labelLimit)
        XCTAssertEqual(store.list().versions.last?.label.count, ModelVersionInfo.labelLimit)
        // 消すと、どの版も指していない差分の中身も消える
        try store.delete(saved.info.id)
        XCTAssertEqual(store.list().versions.map(\.id), [later.info.id])
        XCTAssertEqual(blobCount(), 0)
        XCTAssertThrowsError(try store.load(saved.info.id))
        XCTAssertThrowsError(try store.delete(saved.info.id))
        XCTAssertThrowsError(try store.load("../x"))
    }

    func testSameAdapterIsStoredOnce() throws {
        let file = try adapterFile("shared adapter")
        var a = plain()
        a.adapters = [file.ref]
        var b = plain(settings: [.useVAD: .bool(false)])
        b.adapters = [file.ref]
        let first = try store.save(a, origin: .manual, adapterFiles: [file.ref.sha256: file.url])
        // 2 つ目は、blobs に在るので、ファイルを渡さなくてよい
        let second = try store.save(b, origin: .manual)
        XCTAssertEqual(blobCount(), 1)
        try store.delete(first.info.id)
        XCTAssertEqual(blobCount(), 1, "the other version still points to the adapter")
        try store.delete(second.info.id)
        XCTAssertEqual(blobCount(), 0)
    }

    func testAdapterChecks() throws {
        let file = try adapterFile("adapter")
        var state = plain()
        state.adapters = [file.ref]
        // ファイルが無い
        XCTAssertThrowsError(try store.save(state, origin: .manual)) { error in
            XCTAssertEqual(error as? ModelVersionStore.StoreError, .adapterMissing(file.ref.sha256))
        }
        // 中身が違う
        let other = try adapterFile("something else")
        XCTAssertThrowsError(try store.save(state, origin: .manual, adapterFiles: [file.ref.sha256: other.url])) { error in
            XCTAssertEqual(error as? ModelVersionStore.StoreError,
                           .adapterMismatch(expected: file.ref.sha256, actual: other.ref.sha256))
        }
        XCTAssertEqual(blobCount(), 0)
        XCTAssertEqual(store.list().versions.count, 0)
    }

    /// 自動の保存で、いちばん新しい版と中身が同じなら、新しく作らない (手で残す時は作る)
    func testAutomaticSaveReusesTheSameLatestState() throws {
        let state = plain()
        let first = try store.save(state, origin: .beforeRestore, date: ModelStateTests.date)
        let again = try store.save(state, origin: .beforeRestore, date: ModelStateTests.date.addingTimeInterval(5))
        XCTAssertTrue(again.reused)
        XCTAssertEqual(again.info.id, first.info.id)
        // 日付の細かい所 (秒より下) だけが違う台帳でも、同じ中身と見る (保存すると秒までになるため)
        var fractional = state
        fractional.ledger.corrections[0].updated = ModelStateTests.date.addingTimeInterval(0.25)
        XCTAssertTrue(try store.save(fractional, origin: .beforeAdoption).reused)
        let manual = try store.save(state, origin: .manual, date: ModelStateTests.date.addingTimeInterval(10))
        XCTAssertFalse(manual.reused)
        let changed = try store.save(plain(settings: [.useVAD: .bool(false)]), origin: .beforeRestore,
                                     date: ModelStateTests.date.addingTimeInterval(20))
        XCTAssertFalse(changed.reused)
        XCTAssertEqual(store.list().versions.count, 3)
    }

    /// 自動の版は新しい 20 個まで。手で残した版は消さない
    func testAutomaticVersionsAreLimited() throws {
        let manual = try store.save(plain(), label: "keep", origin: .manual, date: ModelStateTests.date)
        var ids: [String] = []
        for i in 0..<(ModelVersionStore.automaticLimit + 3) {
            let state = plain(settings: [.initialPrompt: .string("hint \(i)")])
            let origin: ModelVersionOrigin = i % 2 == 0 ? .beforeRestore : .beforeTraining
            ids.append(try store.save(state, origin: origin, date: ModelStateTests.date.addingTimeInterval(Double(i + 1))).info.id)
        }
        let listed = store.list().versions
        XCTAssertEqual(listed.count, ModelVersionStore.automaticLimit + 1)
        XCTAssertTrue(listed.contains { $0.id == manual.info.id })
        XCTAssertEqual(Set(listed.filter(\.origin.isAutomatic).map(\.id)), Set(ids.suffix(ModelVersionStore.automaticLimit)))
        for old in ids.prefix(3) {
            XCTAssertFalse(FileManager.default.fileExists(atPath: store.versionURL(old).path), "the oldest automatic version is removed")
        }
    }

    /// 3 つ残す (手・戻す前・テスト)。日付はずらす
    private func threeVersions() throws -> [ModelVersionInfo] {
        let a = try store.save(plain(), label: "first", origin: .manual, date: ModelStateTests.date)
        let b = try store.save(plain(settings: [.useVAD: .bool(false)]), origin: .beforeRestore,
                               date: ModelStateTests.date.addingTimeInterval(60))
        let c = try store.save(plain(settings: [.initialPrompt: .string("x")]), label: "third", origin: .exam,
                               date: ModelStateTests.date.addingTimeInterval(120))
        return [c.info, b.info, a.info]
    }

    /// (a) 読めない index は、名前を変えてよけ、版のフォルダーの info.json から一覧を作り直す (札・出どころ・日付が同じ)
    func testUnreadableIndexIsSetAsideAndRebuilt() throws {
        let saved = try threeVersions()
        try Data("{ not json".utf8).write(to: store.indexURL)
        let listing = store.list()
        XCTAssertEqual(listing.versions, saved)
        let aside = try XCTUnwrap(listing.setAside)
        XCTAssertTrue(aside.lastPathComponent.hasPrefix("index.unreadable-"))
        XCTAssertEqual(try String(contentsOf: aside, encoding: .utf8), "{ not json")
        // (d) 作り直した後の保存・消すは、今までどおり
        let next = try store.save(plain(settings: [.useVAD: .bool(true), .modelID: .string("small")]), origin: .manual,
                                  date: ModelStateTests.date.addingTimeInterval(180))
        XCTAssertEqual(store.list().versions.map(\.id), [next.info.id] + saved.map(\.id))
        XCTAssertNil(store.list().setAside)
        try store.delete(saved[1].id)
        XCTAssertEqual(store.list().versions.map(\.id), [next.info.id, saved[0].id, saved[2].id])
    }

    /// (b) index が無い時も、同じに作り直す
    func testMissingIndexIsRebuilt() throws {
        let saved = try threeVersions()
        try FileManager.default.removeItem(at: store.indexURL)
        let listing = store.list()
        XCTAssertEqual(listing.versions, saved)
        XCTAssertNil(listing.setAside)
        XCTAssertEqual(try store.rename(saved[2].id, label: "renamed").label, "renamed")
        // 札を変えると、info.json も変わる (もう一度 index を消しても、新しい札が残る)
        try FileManager.default.removeItem(at: store.indexURL)
        XCTAssertEqual(store.list().versions.last?.label, "renamed")
    }

    /// (c) info.json の無いフォルダー (前の形) も、state.json が読めれば一覧に出る (札は空・出どころは manual・日付はファイルの日付)。
    /// state.json も読めないフォルダーは、読めないの印で出る。index に載っていないフォルダーも、次の一覧に入る
    func testFoldersWithoutInfoAreListed() throws {
        let saved = try threeVersions()
        try FileManager.default.removeItem(at: store.infoURL(saved[1].id))
        let fileDate = ModelStateTests.date.addingTimeInterval(30)
        try FileManager.default.setAttributes([.modificationDate: fileDate], ofItemAtPath: store.stateURL(saved[1].id).path)
        // index に載っていない、壊れたフォルダー (保存の途中で止まった物)
        let orphan = "0000aaaa-orphan"
        try FileManager.default.createDirectory(at: store.versionURL(orphan), withIntermediateDirectories: true)
        try Data("half".utf8).write(to: store.stateURL(orphan))
        try FileManager.default.removeItem(at: store.indexURL)
        let listed = store.list().versions
        XCTAssertEqual(Set(listed.map(\.id)), Set(saved.map(\.id) + [orphan]))
        let old = try XCTUnwrap(listed.first { $0.id == saved[1].id })
        XCTAssertEqual(old.label, "")
        XCTAssertEqual(old.origin, .manual)
        XCTAssertEqual(old.saved, fileDate)
        XCTAssertEqual(old.fingerprints, saved[1].fingerprints)
        XCTAssertEqual(old.summary, saved[1].summary)
        XCTAssertFalse(old.isUnreadable)
        XCTAssertTrue(try XCTUnwrap(listed.first { $0.id == orphan }).isUnreadable)
        // 読める index が在っても、載っていないフォルダーは一覧に入る
        _ = try store.rename(saved[0].id, label: "write the index")
        let extra = "0000bbbb-extra"
        try FileManager.default.createDirectory(at: store.versionURL(extra), withIntermediateDirectories: true)
        try plain().canonicalData().write(to: store.stateURL(extra))
        XCTAssertTrue(store.list().versions.contains { $0.id == extra && !$0.isUnreadable })
    }

    /// (d) 作り直した後も、自動の版は新しい 20 個まで
    func testAutomaticLimitAfterRebuild() throws {
        for i in 0..<5 {
            try store.save(plain(settings: [.initialPrompt: .string("a\(i)")]), origin: .exam,
                           date: ModelStateTests.date.addingTimeInterval(Double(i)))
        }
        try FileManager.default.removeItem(at: store.indexURL)
        for i in 5..<(ModelVersionStore.automaticLimit + 2) {
            try store.save(plain(settings: [.initialPrompt: .string("a\(i)")]), origin: .beforeRestore,
                           date: ModelStateTests.date.addingTimeInterval(Double(i)))
        }
        XCTAssertEqual(store.list().versions.count, ModelVersionStore.automaticLimit)
    }

    func testUnreadableStateIsMarked() throws {
        let saved = try store.save(plain(), origin: .manual)
        try Data("broken".utf8).write(to: store.stateURL(saved.info.id))
        let listed = store.list().versions
        XCTAssertEqual(listed.count, 1)
        XCTAssertTrue(listed[0].isUnreadable)
        XCTAssertThrowsError(try store.load(saved.info.id))
    }

    /// 読めない state.json が在る間は、差分の中身を掃除しない (その版が指す中身かもしれない)
    func testBlobsAreKeptWhileAStateIsUnreadable() throws {
        let file = try adapterFile("adapter kept")
        var a = plain()
        a.adapters = [file.ref]
        let first = try store.save(a, origin: .manual, adapterFiles: [file.ref.sha256: file.url])
        let other = try store.save(plain(settings: [.useVAD: .bool(false)]), origin: .manual)
        try Data("broken".utf8).write(to: store.stateURL(other.info.id))
        try store.delete(first.info.id)
        XCTAssertEqual(blobCount(), 1)
    }

    func testUnknownOriginIsReadAsManual() throws {
        let data = Data(#"["manual", "beforeRestore", "somethingNew"]"#.utf8)
        XCTAssertEqual(try JSONDecoder().decode([ModelVersionOrigin].self, from: data), [.manual, .beforeRestore, .manual])
        XCTAssertFalse(ModelVersionOrigin.manual.isAutomatic)
        XCTAssertTrue(ModelVersionOrigin.beforeAdoption.isAutomatic)
    }

    /// テストを始める時の版: 自動の版 (同じ状態なら使い回す)。保存して読むと、出どころが残る
    func testExamOrigin() throws {
        XCTAssertTrue(ModelVersionOrigin.exam.isAutomatic)
        XCTAssertEqual(try JSONDecoder().decode([ModelVersionOrigin].self, from: Data(#"["exam"]"#.utf8)), [.exam])
        // 同じ値の状態 (見本の記憶の id は、作るたびに変わるので、1 つを使い回す)
        let state = plain()
        let first = try store.save(state, origin: .exam)
        XCTAssertEqual(store.list().versions.first?.origin, .exam)
        XCTAssertEqual(try store.load(first.info.id), state)
        XCTAssertTrue(try store.save(state, origin: .exam).reused)
        XCTAssertEqual(store.list().versions.count, 1)
    }

    func testRestorePlan() throws {
        let current = ModelStateTests.state()
        var target = ModelStateTests.state(settings: [.llmModelID: .string("qwen3.5-9b"), .modelID: .string("small-q5_1"),
                                                      .chatLLMModelID: .string("file:mine"),
                                                      .auditInstructions: .string("Other memory.")])
        let missing = AdapterReference(kind: .translation, modelKey: "qwen3.5-9b", fileName: "x.gguf", size: 1,
                                       sha256: String(repeating: "e", count: 64))
        target.adapters.append(missing)
        let plan = RestorePlan(current: current, target: target, installedLLMs: ["qwen3.5-4b"],
                               installedWhisperModels: ["large-v3-turbo-q5_0", "small-q5_1"],
                               availableAdapters: [String(repeating: "a", count: 64)])
        XCTAssertEqual(plan.blocked, [.modelNotInstalled(key: "llmModelID", value: "qwen3.5-9b"),
                                      .modelNotInstalled(key: "chatLLMModelID", value: "file:mine"),
                                      .adapterMissing(missing)])
        XCTAssertFalse(plan.isComplete)
        XCTAssertEqual(plan.settings, ["modelID": .string("small-q5_1"), "auditInstructions": .string("Other memory.")])
        XCTAssertEqual(plan.adapters, [current.adapters[0]])
        XCTAssertEqual(plan.diff.settings.count, 4)
        // チャットの LLM を「同じ」(空) に戻すのは、いつでもできる
        let back = RestorePlan(current: target, target: current, installedLLMs: ["qwen3.5-4b"], installedWhisperModels: [],
                               availableAdapters: [])
        XCTAssertEqual(back.settings["chatLLMModelID"], .string(""))
        XCTAssertEqual(back.settings["llmModelID"], .string("qwen3.5-4b"))
        XCTAssertEqual(back.blocked, [.modelNotInstalled(key: "modelID", value: "large-v3-turbo-q5_0")])
    }
}
