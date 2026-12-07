// 中国語 の表のうち、モデルの名前と役目: ツールバー・設定・チャットの窓のモデルのピッカー、チャットの LLM、LLM の待ちの 1 行 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let zhModels: [String: String] = [
        "%@ (not downloaded)": "%@（未下载）",
        "Add an LLM…": "添加 LLM…",
        "Audit & translation LLM": "审核与翻译的 LLM",
        "Chat LLM": "聊天的 LLM",
        "If chat uses a different model, chat waits during audit/translation and reloads each time it switches.": "如果聊天使用其他模型，审核或翻译期间聊天会等待，并在每次切换时重新加载。",
        "No LLM": "没有 LLM",
        "Same as audit & translation": "与审核与翻译相同",
        "Same as audit & translation (%@)": "与审核与翻译相同（%@）",
        "Summaries, minutes and questions about results also use the audit & translation LLM.": "摘要、会议纪要和对结果的提问也使用审核与翻译的 LLM。",
        "Transcription model": "转写模型",
        "Waiting for audit/translation to finish (the chat LLM is a different model)": "正在等待审核或翻译完成（聊天的 LLM 是其他模型）",
        "You can change the LLM after the audit or translation finishes.": "审核或翻译完成后，可以更改 LLM。",
    ]
}
