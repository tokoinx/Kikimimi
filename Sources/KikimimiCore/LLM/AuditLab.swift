import Foundation

/// 監査の「試しの口」: 監査の段を、測る時だけ、環境変数 KIKIMIMI_AUDIT_LAB で切り替える。
///
/// 何のための口か: 本物の LLM で、監査の段 (話題・音の関門・穴埋め) が点をどう変えるかを、
/// 測る道具 (`--eval-llm`) のコードを触らずに比べるため。
///
/// 読むのは、`--eval-llm` で起こした時だけ (`CommandLine.arguments` に `--eval-llm` が在る時)。
/// ふつうの起動・確認用の起動では、環境変数が在っても読まず、何も書き出さない。
///
/// 使い方 (「名前=数」を , でつなぐ。0 は切、1 は入。書かない項目は既定 (入) のまま):
/// - `context`: 同じ音の語を、話の流れで見直す (= `AuditOptions.contextCheck`)。0 で前の作り (話題・音の関門・穴埋めなし)
/// - `topic`: 録音の話題を聞く
/// - `sound`: 音の関門 (元の語と音が近くない直しを、提案どまりにする)
/// - `roundtrip`: 日本語の読みの穴埋め
/// - `homophones`: 英語の同じ音の語の穴埋め
///
/// 例:
/// - 前の作りの点: `KIKIMIMI_AUDIT_LAB="context=0" build/Kikimimi.app/Contents/MacOS/Kikimimi --eval-llm <モデル.gguf> --set <問題集.json>`
/// - 読みの穴埋めだけを切る: `KIKIMIMI_AUDIT_LAB="roundtrip=0" … --eval-llm …`
/// - 話題なし: `KIKIMIMI_AUDIT_LAB="topic=0" … --eval-llm …`
///
/// 口が開いている時は、どの段で何が起きたか (話題の 1 文・穴埋めの問いと答え・候補・評価役の票・音の関門) を、
/// 標準エラーに `AUDIT LAB: …` の行で書き出す (`--eval-llm` の出力には、行ごとの結果しか出ないため)
enum AuditLab {
    /// 上書きする値 (nil は、上書きしない)
    struct Settings: Equatable {
        var contextCheck: Bool?
        var topic: Bool?
        var sound: Bool?
        var roundtrip: Bool?
        var homophones: Bool?
    }

    /// 口が開いているか: `--eval-llm` で起こされ、環境変数が在る
    static let isOpen: Bool = CommandLine.arguments.contains("--eval-llm")
        && ProcessInfo.processInfo.environment["KIKIMIMI_AUDIT_LAB"] != nil

    /// 上書きする値 (口が閉じていれば、どれも nil)
    static let settings: Settings = isOpen ? parse(ProcessInfo.processInfo.environment["KIKIMIMI_AUDIT_LAB"]) : Settings()

    /// 「名前=数,名前=数」を読む。知らない名前・読めない数は無視する
    static func parse(_ text: String?) -> Settings {
        var settings = Settings()
        guard let text else { return settings }
        for item in text.split(separator: ",") {
            let pair = item.split(separator: "=", maxSplits: 1).map { $0.trimmingCharacters(in: .whitespaces) }
            guard pair.count == 2, let value = Int(pair[1]) else { continue }
            let on = value != 0
            switch pair[0] {
            case "context": settings.contextCheck = on
            case "topic": settings.topic = on
            case "sound": settings.sound = on
            case "roundtrip": settings.roundtrip = on
            case "homophones": settings.homophones = on
            default: continue
            }
        }
        return settings
    }

    /// どの段で何が起きたかを、標準エラーに 1 行で書く (口が開いている時だけ)
    static func log(_ message: @autoclosure () -> String) {
        guard isOpen else { return }
        let line = "AUDIT LAB: " + message().replacingOccurrences(of: "\n", with: " ") + "\n"
        FileHandle.standardError.write(Data(line.utf8))
    }
}
