import Foundation

/// 利用者が役目ごと (チャット・翻訳・監査) に書く指示 (システム・プロンプトに足す文)。
/// 指示を LLM に渡す前に整える所は、ここの 1 か所。設定の決まり (上限・改行) も、ここの定数から作る
public enum UserInstructions {
    /// 指示の長さの上限 (文字数。`String.count` で数える)。設定の定義 (`SettingKey`) も、この値を使う。
    /// 2026-12-15 に、Qwen3.5 4B と 9B の語彙で量った (同じ数。Tests/KikimimiLLMTests/MemoryTokenCountTests):
    /// 600 字は、日本語で 307 トークン・英語で 116 トークン。足す見出しを含めた増え方は、
    /// チャットの system の文 4,130 トークン (日本語の画面。英語の画面は 4,126) に +390 (日本語)・+199 (英語)、翻訳の 1 回の依頼に +331・+140、監査に +332・+141。
    /// 文脈は 8,192 トークン。チャットの必ず要る分 (system・状況の欄を 1,500 と置く・答え 768・余り) は、日本語 600 字で 6,870、
    /// 残り 1,322 は過去のやり取りに回る (入らない分は古い方から落ちる)。翻訳と監査は、答えの分を削らずに 4,800 トークン以上余る
    public static let maxLength = 600

    /// 指示の欄の決まり: 600 字まで・改行を入れられる
    public static let rule = SettingTextRule(maxLength: maxLength, allowsNewlines: true)

    /// LLM に渡す形に整えた指示。空 (や空白・改行だけ) なら nil。
    /// 1. CRLF・CR を LF にそろえる
    /// 2. LF のほかの制御文字 (`SettingTextRule.isControl`) を空白にする
    /// 3. 前後の空白と改行を取る
    /// 4. 3 つ以上続く LF を 2 つにする (空の行は 1 つまで)
    /// 5. 600 字を超えたら頭の 600 字にし、切った後ろの空白を取る
    public static func cleaned(_ text: String?) -> String? {
        guard let text else { return nil }
        var s = text.replacingOccurrences(of: "\r\n", with: "\n").replacingOccurrences(of: "\r", with: "\n")
        if s.unicodeScalars.contains(where: { $0 != "\n" && SettingTextRule.isControl($0) }) {
            var scalars = String.UnicodeScalarView()
            for scalar in s.unicodeScalars {
                scalars.append(scalar != "\n" && SettingTextRule.isControl(scalar) ? " " : scalar)
            }
            s = String(scalars)
        }
        s = s.trimmingCharacters(in: .whitespacesAndNewlines)
        while s.contains("\n\n\n") {
            s = s.replacingOccurrences(of: "\n\n\n", with: "\n\n")
        }
        if s.count > maxLength {
            s = String(s.prefix(maxLength)).trimmingCharacters(in: .whitespacesAndNewlines)
        }
        return s.isEmpty ? nil : s
    }
}

/// アプリが役目ごとに LLM へ渡している、決まった指示の文 (設定の画面で、読むだけで見せる)。
/// 中身は、本番が使う関数を呼ぶだけ (文を写さない)。英語の文で、訳さない
public enum BuiltInInstructions {
    /// 監査の指示 (system の文)。話す言語のコード (`Languages`)。「日本語＋英語」は、2 つの言語が混ざる形の文
    public static func audit(language: String?) -> String {
        Auditor.systemPrompt(language: language, mixed: language.flatMap { Languages.candidates(for: $0) })
    }

    /// 翻訳の指示 (system の文)。話す言語と訳す先のコード
    public static func translation(language: String?, target: String) -> String {
        Translator.systemPrompt(language: language, target: target)
    }

    /// チャットの指示 (system の文)。今の設定 (一覧・リサーチの入切・すぐ変えるの入切) で作る。
    /// ページを読んでいない回の形。利用者の指示を渡すと、本番と同じ所に足した文になる
    public static func chat(catalog: [ChatSettingItem], researchOn: Bool, autoApply: Bool,
                            instructions: String? = nil) -> String {
        ChatPromptBuilder.systemText(catalog: catalog, researchOn: researchOn, hasPages: false, autoApply: autoApply,
                                     instructions: instructions)
    }
}
