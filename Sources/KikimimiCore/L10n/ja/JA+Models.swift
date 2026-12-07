// 日本語の表: モデルの名前と役目: ツールバー・設定・チャットの窓のモデルのピッカー、チャットの LLM、LLM の待ちの 1 行。鍵 = 英語、値 = 日本語。
extension JA {
    static let models: [String: String] = [
        "%@ (not downloaded)": "%@ (未取得)",
        "Add an LLM…": "LLM を追加…",
        "Audit & translation LLM": "監査・翻訳の LLM",
        "Chat LLM": "チャットの LLM",
        "If chat uses a different model, chat waits during audit/translation and reloads each time it switches.": "チャットが別のモデルの時は、監査・翻訳の間は待ち、切り替えるたびに読み直します。",
        "No LLM": "LLM なし",
        "Same as audit & translation": "監査・翻訳と同じ",
        "Same as audit & translation (%@)": "監査・翻訳と同じ (%@)",
        "Summaries, minutes and questions about results also use the audit & translation LLM.": "要約・議事録・結果への質問も、監査・翻訳の LLM を使います。",
        "Transcription model": "文字起こしのモデル",
        "Waiting for audit/translation to finish (the chat LLM is a different model)": "監査・翻訳が終わるのを待っています (チャットの LLM が別のモデルのため)",
        "You can change the LLM after the audit or translation finishes.": "監査・翻訳が終わると、LLM を変えられます。",
    ]
}
