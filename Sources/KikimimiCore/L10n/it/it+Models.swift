// イタリア語 の表のうち、モデルの名前と役目: ツールバー・設定・チャットの窓のモデルのピッカー、チャットの LLM、LLM の待ちの 1 行 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let itModels: [String: String] = [
        "%@ (not downloaded)": "%@ (non scaricato)",
        "Add an LLM…": "Aggiungi un LLM…",
        "Audit & translation LLM": "LLM per verifica e traduzione",
        "Chat LLM": "LLM della chat",
        "If chat uses a different model, chat waits during audit/translation and reloads each time it switches.": "Se la chat usa un altro modello, attende durante la verifica o la traduzione e lo ricarica a ogni cambio.",
        "No LLM": "Nessun LLM",
        "Same as audit & translation": "Come verifica e traduzione",
        "Same as audit & translation (%@)": "Come verifica e traduzione (%@)",
        "Summaries, minutes and questions about results also use the audit & translation LLM.": "Anche riassunti, verbali e domande sui risultati usano l’LLM per verifica e traduzione.",
        "Transcription model": "Modello di trascrizione",
        "Waiting for audit/translation to finish (the chat LLM is a different model)": "In attesa della fine della verifica o della traduzione (l’LLM della chat è un altro modello)",
        "You can change the LLM after the audit or translation finishes.": "Potrai cambiare LLM al termine della verifica o della traduzione.",
    ]
}
