// ドイツ語 の表のうち、モデルの名前と役目: ツールバー・設定・チャットの窓のモデルのピッカー、チャットの LLM、LLM の待ちの 1 行 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let deModels: [String: String] = [
        "%@ (not downloaded)": "%@ (nicht geladen)",
        "Add an LLM…": "LLM hinzufügen…",
        "Audit & translation LLM": "LLM für Prüfung & Übersetzung",
        "Chat LLM": "LLM für den Chat",
        "If chat uses a different model, chat waits during audit/translation and reloads each time it switches.": "Nutzt der Chat ein anderes Modell, wartet er während Prüfung oder Übersetzung und lädt das Modell bei jedem Wechsel neu.",
        "No LLM": "Kein LLM",
        "Same as audit & translation": "Wie Prüfung & Übersetzung",
        "Same as audit & translation (%@)": "Wie Prüfung & Übersetzung (%@)",
        "Summaries, minutes and questions about results also use the audit & translation LLM.": "Zusammenfassungen, Protokolle und Fragen zu Ergebnissen nutzen ebenfalls das LLM für Prüfung & Übersetzung.",
        "Transcription model": "Transkriptionsmodell",
        "Waiting for audit/translation to finish (the chat LLM is a different model)": "Warte auf das Ende von Prüfung oder Übersetzung (das Chat-LLM ist ein anderes Modell)",
        "You can change the LLM after the audit or translation finishes.": "Das LLM lässt sich ändern, wenn die Prüfung oder Übersetzung fertig ist.",
    ]
}
