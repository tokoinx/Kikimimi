import Foundation
import XCTest
@testable import KikimimiCore

/// 役目の分類 (どの設定が、どの役目の出力を変えるか)
final class ModelRoleTests: XCTestCase {
    /// 分類の表。設定を足した時・分類を変えた時は、ここも考えて直す (名前で書いてあるので、考えずには通らない)
    func testClassificationTable() {
        let expected: [String: Set<ModelRole>] = [
            "modelID": [.transcription], "preferAccuracy": [.transcription], "useVAD": [.transcription],
            "autoVADOff": [.transcription], "filterHallucinations": [.transcription], "autoMixedLanguage": [.transcription],
            "initialPrompt": [.transcription, .audit, .translation],
            "useLedger": [.transcription, .audit, .translation],
            "llmModelID": [.audit, .translation, .chat],
            "chatLLMModelID": [.chat], "chatInstructions": [.chat],
            "auditInstructions": [.audit], "auditContextCheck": [.audit],
            "translationInstructions": [.translation], "reuseTranslationMemory": [.translation],
            "useAdapter": [.audit, .translation]
        ]
        var actual: [String: Set<ModelRole>] = [:]
        for key in SettingKey.allCases where !key.modelRoles.isEmpty { actual[key.rawValue] = key.modelRoles }
        XCTAssertEqual(actual, expected)
    }

    /// 状態に入れない設定の一覧 (画面の好み・作業の好み・仕事の指定・安全の設定)
    func testKeysOutsideTheState() {
        let outside = SettingKey.allCases.filter { $0.modelRoles.isEmpty }.map(\.rawValue)
        XCTAssertEqual(outside, [
            "uiLanguage", "languageCode", "hideFillers", "livePreview", "chatAutoApply", "autoAudit", "translationLanguage",
            "autoTranslate", "showBilingual", "showNotes", "showOutline", "notesWidth", "practice", "practiceDictation"
        ])
        XCTAssertEqual(SettingKey.modelStateKeys.count + outside.count, SettingKey.allCases.count)
    }

    /// 安全の設定 (チャットで頼んだ設定をすぐ変える) は、状態に入らない = 履歴から戻しても決して変わらない
    func testChatAutoApplyIsNeverInTheState() {
        XCTAssertTrue(SettingKey.chatAutoApply.modelRoles.isEmpty)
        XCTAssertFalse(SettingKey.modelStateKeys.contains(.chatAutoApply))
        let state = ModelState(settings: [.chatAutoApply: .bool(false), .useVAD: .bool(false)])
        XCTAssertNil(state.settings[SettingKey.chatAutoApply.rawValue])
        XCTAssertEqual(state.settings[SettingKey.useVAD.rawValue], .bool(false))
        // 戻す時の案にも出ない (状態に無いので)
        var other = state
        other.settings[SettingKey.chatAutoApply.rawValue] = .bool(true)
        let plan = RestorePlan(current: state, target: other, installedLLMs: [], installedWhisperModels: [],
                               availableAdapters: [])
        XCTAssertNil(plan.settings[SettingKey.chatAutoApply.rawValue])
    }
}

/// モデルの状態の写し・指紋・違いの要約
final class ModelStateTests: XCTestCase {
    static let date = Date(timeIntervalSince1970: 1_800_000_000)

    static func ledger() -> CorrectionLedger {
        CorrectionLedger(corrections: [
            LearnedCorrection(wrong: "Roblocks", right: "Roblox", language: "en", accepted: 3, example: "I play Roblocks.",
                              updated: date),
            LearnedCorrection(wrong: "ききみに", right: "ききみみ", language: "ja", taught: true, updated: date),
            LearnedCorrection(wrong: "than", right: "then", accepted: 0, rejected: 2, updated: date)
        ])
    }

    static func memory() -> TranslationMemory {
        TranslationMemory(sentences: [
            RememberedTranslation(source: "Welcome to the class.", sourceLanguage: "en", target: "ja",
                                  translation: "授業へようこそ。", updated: date),
            RememberedTranslation(source: "See you next week.", sourceLanguage: "en", target: "ja",
                                  translation: "また来週。", updated: date)
        ], terms: [TermPair(source: "Roblox", translation: "ロブロックス", target: "ja", updated: date)])
    }

    static func state(settings extra: [SettingKey: SettingValue] = [:]) -> ModelState {
        var settings: [SettingKey: SettingValue] = [
            .modelID: .string("large-v3-turbo-q5_0"), .initialPrompt: .string("Roblox, Kikimimi"),
            .llmModelID: .string("qwen3.5-4b"), .chatLLMModelID: .string(""), .useLedger: .bool(true),
            .reuseTranslationMemory: .bool(true), .useAdapter: .bool(true), .auditContextCheck: .bool(true),
            .auditInstructions: .string("Keep brand names."), .translationInstructions: .string(""),
            .chatInstructions: .string("")
        ]
        for (k, v) in extra { settings[k] = v }
        return ModelState(settings: settings, ledger: ledger(), memory: memory(),
                          adapters: [AdapterReference(kind: .audit, modelKey: "qwen3.5-4b", fileName: "qwen3.5-4b.lora.gguf",
                                                      size: 1234, sha256: String(repeating: "a", count: 64))],
                          base: BaseModels(llm: ModelFileReference(fileName: "qwen3.5-4b.gguf", size: 2_700_000_000),
                                           whisperModelID: "large-v3-turbo-q5_0"))
    }

    func testCodableRoundTripKeepsTheFileShapes() throws {
        let state = Self.state()
        let data = try state.canonicalData()
        let back = try ModelState.decoder().decode(ModelState.self, from: data)
        XCTAssertEqual(back, state)
        XCTAssertEqual(try back.canonicalData(), data)
        // 台帳と記憶は、それぞれのファイルと同じ形 (そのまま読める)
        let object = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let ledgerData = try JSONSerialization.data(withJSONObject: try XCTUnwrap(object["ledger"]))
        XCTAssertEqual(try ModelState.decoder().decode(CorrectionLedger.self, from: ledgerData), state.ledger)
        let memoryData = try JSONSerialization.data(withJSONObject: try XCTUnwrap(object["memory"]))
        XCTAssertEqual(try ModelState.decoder().decode(TranslationMemory.self, from: memoryData), state.memory)
        // 値の種類は名前で残る (真偽と数を取り違えない)
        let settings = try XCTUnwrap(object["settings"] as? [String: [String: Any]])
        XCTAssertEqual(settings["useLedger"]?["bool"] as? Bool, true)
        XCTAssertEqual(settings["llmModelID"]?["string"] as? String, "qwen3.5-4b")
    }

    func testFingerprintIgnoresOrder() {
        let a = Self.state()
        var b = a
        b.ledger.corrections.reverse()
        b.memory.sentences.reverse()
        b.memory.terms.reverse()
        for role in ModelRole.allCases {
            XCTAssertEqual(a.fingerprint(for: role), b.fingerprint(for: role), role.rawValue)
            XCTAssertEqual(a.fingerprint(for: role).count, 64)
        }
        XCTAssertEqual(Set(a.fingerprints.values).count, 4, "each role has its own fingerprint")
    }

    /// 関係ない変化では、指紋は変わらない
    func testFingerprintIgnoresUnrelatedChanges() {
        let a = Self.state()
        var b = a
        // 数えた回数 (効き方が変わらない範囲)・日付・例の行
        b.ledger.corrections[0].accepted = 7
        b.ledger.corrections[0].updated = Date()
        b.ledger.corrections[0].example = "another line"
        b.memory.sentences[0].updated = Self.date.addingTimeInterval(10)
        b.memory.sentences[0].machine = "machine text"
        XCTAssertEqual(a.fingerprints, b.fingerprints)
        // 翻訳のメモリは、監査・文字起こし・チャットの指紋を変えない
        let c = Self.state(settings: [.translationInstructions: .string("Use polite Japanese.")])
        XCTAssertNotEqual(a.fingerprint(for: .translation), c.fingerprint(for: .translation))
        for role in [ModelRole.transcription, .audit, .chat] {
            XCTAssertEqual(a.fingerprint(for: role), c.fingerprint(for: role), role.rawValue)
        }
        // メモリの前後の空白だけの違いは、LLM に渡す文を変えないので、指紋も変えない
        let d = Self.state(settings: [.auditInstructions: .string("  Keep brand names.\n")])
        XCTAssertEqual(a.fingerprint(for: .audit), d.fingerprint(for: .audit))
        // 文字起こしの設定は、文字起こしだけ
        let e = Self.state(settings: [.useVAD: .bool(false)])
        XCTAssertNotEqual(a.fingerprint(for: .transcription), e.fingerprint(for: .transcription))
        XCTAssertEqual(a.fingerprint(for: .audit), e.fingerprint(for: .audit))
        XCTAssertEqual(a.fingerprint(for: .translation), e.fingerprint(for: .translation))
        // 監査用の差分の入れ替えは、翻訳の指紋を変えない
        var f = a
        f.adapters[0].sha256 = String(repeating: "b", count: 64)
        XCTAssertNotEqual(a.fingerprint(for: .audit), f.fingerprint(for: .audit))
        XCTAssertEqual(a.fingerprint(for: .translation), f.fingerprint(for: .translation))
    }

    /// 関係する変化では、指紋が変わる
    func testFingerprintChangesWithRelatedChanges() {
        let a = Self.state()
        // 台帳の直しが効くようになる (自動で当てるか) → 監査・文字起こし・翻訳 (語彙のヒント)
        var b = a
        b.ledger.corrections[2].accepted = 5
        XCTAssertNotEqual(a.fingerprint(for: .audit), b.fingerprint(for: .audit))
        XCTAssertNotEqual(a.fingerprint(for: .transcription), b.fingerprint(for: .transcription))
        XCTAssertEqual(a.fingerprint(for: .chat), b.fingerprint(for: .chat))
        // 台帳を使う設定が切なら、台帳の中身は指紋に入らない
        var off1 = Self.state(settings: [.useLedger: .bool(false)])
        var off2 = off1
        off2.ledger = CorrectionLedger()
        XCTAssertEqual(off1.fingerprint(for: .audit), off2.fingerprint(for: .audit))
        off1.ledger.corrections.removeFirst()
        XCTAssertEqual(off1.fingerprint(for: .audit), off2.fingerprint(for: .audit))
        // 記憶の訳 → 翻訳だけ
        var c = a
        c.memory.sentences[0].translation = "クラスへようこそ。"
        XCTAssertNotEqual(a.fingerprint(for: .translation), c.fingerprint(for: .translation))
        XCTAssertEqual(a.fingerprint(for: .audit), c.fingerprint(for: .audit))
        // 記憶を使う設定が切なら、文の中身は入らない (止めた検査は入る)
        let r1 = Self.state(settings: [.reuseTranslationMemory: .bool(false)])
        var r2 = r1
        r2.memory.sentences = []
        XCTAssertEqual(r1.fingerprint(for: .translation), r2.fingerprint(for: .translation))
        r2.memory.gate = [GateCount(check: "short", target: "ja", confirmed: 9, edited: 0, updated: Self.date)]
        XCTAssertTrue(TranslationMemory.isSuppressed(r2.memory.gate[0]))
        XCTAssertNotEqual(r1.fingerprint(for: .translation), r2.fingerprint(for: .translation))
        // 差分を使う設定が切なら、差分は入らない
        let n1 = Self.state(settings: [.useAdapter: .bool(false)])
        var n2 = n1
        n2.adapters = []
        XCTAssertEqual(n1.fingerprint(for: .audit), n2.fingerprint(for: .audit))
        // 土台の LLM の大きさ
        var d = a
        d.base.llm?.size = 5_700_000_000
        XCTAssertNotEqual(a.fingerprint(for: .audit), d.fingerprint(for: .audit))
        XCTAssertNotEqual(a.fingerprint(for: .chat), d.fingerprint(for: .chat), "the chat uses the same LLM")
        XCTAssertEqual(a.fingerprint(for: .transcription), d.fingerprint(for: .transcription))
    }

    /// チャットの LLM を別に選んでいる時は、監査・翻訳の LLM の設定はチャットの指紋に入らない
    func testChatFollowsTheAuditLLMOnlyWhenSame() {
        let same1 = Self.state()
        let same2 = Self.state(settings: [.llmModelID: .string("qwen3.5-9b")])
        XCTAssertNotEqual(same1.fingerprint(for: .chat), same2.fingerprint(for: .chat))
        var own1 = Self.state(settings: [.chatLLMModelID: .string("qwen3.5-9b")])
        var own2 = Self.state(settings: [.chatLLMModelID: .string("qwen3.5-9b"), .llmModelID: .string("qwen3.5-2b")])
        own1.base.chatLLM = ModelFileReference(fileName: "qwen3.5-9b.gguf", size: 5_700_000_000)
        own2.base.chatLLM = own1.base.chatLLM
        XCTAssertEqual(own1.fingerprint(for: .chat), own2.fingerprint(for: .chat))
        XCTAssertNotEqual(own1.fingerprint(for: .audit), own2.fingerprint(for: .audit))
    }

    func testDiff() {
        let a = Self.state()
        XCTAssertTrue(ModelState.diff(from: a, to: a).isEmpty)
        XCTAssertEqual(ModelState.diff(from: a, to: a).roles, [])
        var b = Self.state(settings: [.auditInstructions: .string("Keep product names as they are."),
                                      .useVAD: .bool(false)])
        b.ledger.corrections.removeFirst()
        _ = b.ledger.teach(wrong: "Kikimimy", right: "Kikimimi", language: "en", date: Self.date)
        b.ledger.corrections[0].accepted = 4
        b.memory.sentences.append(RememberedTranslation(source: "Thank you.", target: "ja", translation: "ありがとう。",
                                                        updated: Self.date))
        b.memory.sentences[0].translation = "授業にようこそ。"
        b.memory.terms = []
        b.adapters[0].sha256 = String(repeating: "c", count: 64)
        b.adapters.append(AdapterReference(kind: .translation, modelKey: "qwen3.5-4b",
                                           fileName: "qwen3.5-4b.translation.lora.gguf", size: 99,
                                           sha256: String(repeating: "d", count: 64)))
        let d = ModelState.diff(from: a, to: b)
        XCTAssertFalse(d.isEmpty)
        XCTAssertEqual(d.settings.map(\.key), ["useVAD", "auditInstructions"])
        XCTAssertEqual(d.settings.first?.before, .bool(true), "a missing value is compared with the default")
        XCTAssertEqual(d.settings.first?.after, .bool(false))
        XCTAssertEqual([d.ledgerAdded, d.ledgerRemoved, d.ledgerChanged], [1, 1, 1])
        XCTAssertEqual(d.ledgerSamples.map(\.change), [.added, .removed, .changed])
        XCTAssertEqual(d.ledgerSamples.first?.right, "Kikimimi")
        XCTAssertEqual([d.memorySentencesAdded, d.memorySentencesRemoved, d.memorySentencesChanged], [1, 0, 1])
        XCTAssertEqual([d.memoryTermsAdded, d.memoryTermsRemoved, d.memoryTermsChanged], [0, 1, 0])
        XCTAssertEqual(d.adapters.map(\.change), [.changed, .added])
        XCTAssertFalse(d.baseChanged)
        XCTAssertEqual(d.roles, [.transcription, .audit, .translation])
        // 見本は多くて 5 つ
        var many = a
        for i in 0..<9 { _ = many.ledger.teach(wrong: "w\(i)x", right: "r\(i)y") }
        let m = ModelState.diff(from: a, to: many)
        XCTAssertEqual(m.ledgerAdded, 9)
        XCTAssertEqual(m.ledgerSamples.count, ModelStateDiff.sampleLimit)
        // 土台が変わった
        var base = a
        base.base.whisperModelID = "small-q5_1"
        XCTAssertTrue(ModelState.diff(from: a, to: base).baseChanged)
        XCTAssertEqual(ModelState.diff(from: a, to: base).roles, [.transcription])
    }
}
