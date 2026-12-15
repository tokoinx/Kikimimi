import Foundation
import XCTest
@testable import KikimimiCore
@testable import KikimimiLLM

/// チャットが「設定を開く」の札で開く項目を、本物のモデルで少しだけ試す (2026-12-15。設定の窓を 7 つの項目にした時)。
///
/// 環境変数 KIKIMIMI_LLM_TEST_MODEL に GGUF の道が在る時だけ中身が走る。無い時は、何もせずに通る (LlamaPrimeTests と同じ)。
/// 答えは貪欲法で決まる。小さいモデルの答えは揺れるので、合わない時も落とさず、"CHATOPEN" の行に出すだけにする
final class ChatOpenSettingsProbeTests: XCTestCase {
    private struct NoValues: ChatSettingsAccess {
        func currentValue(for key: String) -> String? { nil }
    }

    /// 問い・合う項目
    static let questions: [(text: String, page: ChatSettingsPage)] = [
        ("LLM を足したい。どこでできますか?", .models), // l10n: keep (LLM に渡す利用者の発言)
        ("システム・プロンプトはどこで書きますか?", .memory), // l10n: keep (LLM に渡す利用者の発言)
        ("覚えた訳を消したい", .dictionary) // l10n: keep (LLM に渡す利用者の発言)
    ]

    func testOpenSettingsPage() throws {
        guard let path = ProcessInfo.processInfo.environment["KIKIMIMI_LLM_TEST_MODEL"], !path.isEmpty else { return }
        let engine = try LlamaEngine(modelPath: path)
        // 問いは日本語なので、日本語の画面と同じ指示の文 (設定の項目の名前が「メモリ」「辞書」など) で聞く
        let languageBefore = L10n.language
        defer { L10n.language = languageBefore }
        L10n.language = .ja
        let catalog = ChatSettingsCatalog.items()
        var matched = 0
        for question in Self.questions {
            let prompt = try ChatPromptBuilder.build(history: [], newUserText: question.text, catalog: catalog, access: NoValues(),
                                                     pages: [], researchOn: false, state: ChatAppState.selfTest, engine: engine)
            let reply = try engine.generate(prompt, shouldCancel: { false })
            let parsed = ChatActionParser.parse(reply, catalog: catalog)
            let opened = parsed.opens.map { $0.page?.rawValue ?? "(none)" }
            let ok = parsed.opens.contains { $0.page == question.page }
            if ok { matched += 1 }
            let answer = reply.replacingOccurrences(of: "\n", with: " / ")
            // 答えの文が、画面と違う呼び方 (別の機能の「メモ」・「タブ」・英語の名前) をしていないか。数えるだけで、落とさない
            let saysMemo = reply.replacingOccurrences(of: "メモリ", with: "").contains("メモ") // l10n: keep (答えの中を探す語)
            let saysTab = reply.contains("タブ") || reply.lowercased().contains("tab") // l10n: keep (答えの中を探す語)
            let names = ChatSettingsPage.allCases.map(\.label).filter { reply.contains($0) }
            print("CHATOPEN \(ok ? "ok" : "NG") \"\(question.text)\" want \(question.page.rawValue), opened \(opened), "
                  + "screen names \(names), says memo \(saysMemo), says tab \(saysTab): \(answer)")
        }
        print("CHATOPEN \(matched) of \(Self.questions.count) opened the right pane")
    }
}
