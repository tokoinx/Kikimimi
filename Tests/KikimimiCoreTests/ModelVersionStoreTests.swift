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

    func testUnreadableIndexIsSetAside() throws {
        let saved = try store.save(plain(), origin: .manual)
        try Data("{ not json".utf8).write(to: store.indexURL)
        let listing = store.list()
        XCTAssertEqual(listing.versions, [])
        let aside = try XCTUnwrap(listing.setAside)
        XCTAssertTrue(aside.lastPathComponent.hasPrefix("index.unreadable-"))
        XCTAssertEqual(try String(contentsOf: aside, encoding: .utf8), "{ not json")
        // 版のフォルダーは消さない (手で戻せる)
        XCTAssertTrue(FileManager.default.fileExists(atPath: store.stateURL(saved.info.id).path))
        // その後は、空の一覧から続けられる
        let next = try store.save(plain(settings: [.useVAD: .bool(false)]), origin: .manual)
        XCTAssertEqual(store.list().versions.map(\.id), [next.info.id])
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
