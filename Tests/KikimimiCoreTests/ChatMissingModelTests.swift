import Foundation
import XCTest
@testable import KikimimiCore

/// 手元に無いモデルを「使う」設定の案は、そのモデルのダウンロードの依頼に置き換える
final class ChatMissingModelTests: XCTestCase {
    let catalog = ChatSettingsCatalog.items()

    private func split(_ reply: String, installed: Set<String>) -> (keys: [String], actions: [String]) {
        let parsed = ChatActionParser.parse(reply, catalog: catalog)
        let result = ChatMissingModel.split(proposals: parsed.proposals, actions: parsed.actions,
                                            isInstalled: { installed.contains($0) })
        return (result.proposals.map(\.key), result.actions.map(\.normalized))
    }

    func testAMissingLLMBecomesADownload() {
        let result = split("OK.\n[[set llmModelID=qwen3.5-9b]]", installed: ["qwen3.5-4b"])
        XCTAssertEqual(result.keys, [])
        XCTAssertEqual(result.actions, ["download=qwen3.5-9b"])
        // ダウンロードは「確認」の段 (押すまで走らない)
        XCTAssertEqual(ChatActions.request(name: "download", value: "qwen3.5-9b")?.risk, .confirm)
    }

    func testEveryModelKeyIsCovered() {
        XCTAssertEqual(split("[[set chatLLMModelID=qwen3.5-9b]]", installed: []).actions, ["download=qwen3.5-9b"])
        let whisper = ModelCatalog.all.map(\.id).first { $0 != ModelCatalog.all.first?.id } ?? ""
        XCTAssertEqual(split("[[set modelID=\(whisper)]]", installed: []).actions, ["download=\(whisper)"])
    }

    func testAnInstalledModelStaysASetting() {
        let result = split("[[set llmModelID=qwen3.5-9b]]", installed: ["qwen3.5-9b"])
        XCTAssertEqual(result.keys, ["llmModelID"])
        XCTAssertEqual(result.actions, [])
        // 「監査・翻訳と同じ」(空の値) と、モデルでない設定は、そのまま
        XCTAssertNil(ChatMissingModel.downloadRequest(key: "chatLLMModelID", value: "", isInstalled: { _ in false }))
        XCTAssertNil(ChatMissingModel.downloadRequest(key: "useVAD", value: "off", isInstalled: { _ in false }))
        XCTAssertNil(ChatMissingModel.downloadRequest(key: "llmModelID", value: "file:mine.gguf", isInstalled: { _ in false }))
    }

    func testTheSameDownloadIsNotAddedTwice() {
        let result = split("[[set llmModelID=qwen3.5-9b]]\n[[set chatLLMModelID=qwen3.5-9b]]\n[[do download=qwen3.5-9b]]",
                           installed: [])
        XCTAssertEqual(result.actions, ["download=qwen3.5-9b"])
        XCTAssertEqual(result.keys, [])
    }

    func testOtherSettingsAreKeptInOrder() {
        let result = split("[[set useVAD=off]]\n[[set llmModelID=qwen3.5-9b]]\n[[do summarize]]", installed: [])
        XCTAssertEqual(result.keys, ["useVAD"])
        XCTAssertEqual(result.actions, ["summarize", "download=qwen3.5-9b"])
    }
}
