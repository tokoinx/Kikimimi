// ロシア語 の表のうち、モデルの名前と役目: ツールバー・設定・チャットの窓のモデルのピッカー、チャットの LLM、LLM の待ちの 1 行 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ruModels: [String: String] = [
        "%@ (not downloaded)": "%@ (не загружена)",
        "Add an LLM…": "Добавить LLM…",
        "Audit & translation LLM": "LLM для проверки и перевода",
        "Chat LLM": "LLM для чата",
        "If chat uses a different model, chat waits during audit/translation and reloads each time it switches.": "Если чат использует другую модель, он ждёт во время проверки или перевода и загружает модель заново при каждом переключении.",
        "No LLM": "Нет LLM",
        "Same as audit & translation": "Как для проверки и перевода",
        "Same as audit & translation (%@)": "Как для проверки и перевода (%@)",
        "Summaries, minutes and questions about results also use the audit & translation LLM.": "Сводки, протоколы и вопросы по результатам тоже используют LLM для проверки и перевода.",
        "Transcription model": "Модель расшифровки",
        "Waiting for audit/translation to finish (the chat LLM is a different model)": "Ожидание окончания проверки или перевода (LLM для чата — другая модель)",
        "You can change the LLM after the audit or translation finishes.": "LLM можно сменить после окончания проверки или перевода.",
    ]
}
