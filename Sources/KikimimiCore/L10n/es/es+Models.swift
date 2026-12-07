// スペイン語 の表のうち、モデルの名前と役目: ツールバー・設定・チャットの窓のモデルのピッカー、チャットの LLM、LLM の待ちの 1 行 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let esModels: [String: String] = [
        "%@ (not downloaded)": "%@ (sin descargar)",
        "Add an LLM…": "Añadir un LLM…",
        "Audit & translation LLM": "LLM de auditoría y traducción",
        "Chat LLM": "LLM del chat",
        "If chat uses a different model, chat waits during audit/translation and reloads each time it switches.": "Si el chat usa otro modelo, espera durante la auditoría o la traducción y se vuelve a cargar cada vez que cambia.",
        "No LLM": "Sin LLM",
        "Same as audit & translation": "Igual que auditoría y traducción",
        "Same as audit & translation (%@)": "Igual que auditoría y traducción (%@)",
        "Summaries, minutes and questions about results also use the audit & translation LLM.": "Los resúmenes, las actas y las preguntas sobre los resultados también usan el LLM de auditoría y traducción.",
        "Transcription model": "Modelo de transcripción",
        "Waiting for audit/translation to finish (the chat LLM is a different model)": "Esperando a que termine la auditoría o la traducción (el LLM del chat es otro modelo)",
        "You can change the LLM after the audit or translation finishes.": "Puedes cambiar el LLM cuando termine la auditoría o la traducción.",
    ]
}
