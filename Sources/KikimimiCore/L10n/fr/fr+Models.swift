// フランス語 の表のうち、モデルの名前と役目: ツールバー・設定・チャットの窓のモデルのピッカー、チャットの LLM、LLM の待ちの 1 行 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let frModels: [String: String] = [
        "%@ (not downloaded)": "%@ (non téléchargé)",
        "Add an LLM…": "Ajouter un LLM…",
        "Audit & translation LLM": "LLM de vérification et traduction",
        "Chat LLM": "LLM de la discussion",
        "If chat uses a different model, chat waits during audit/translation and reloads each time it switches.": "Si la discussion utilise un autre modèle, elle attend pendant la vérification ou la traduction et le recharge à chaque changement.",
        "No LLM": "Aucun LLM",
        "Same as audit & translation": "Identique à vérification et traduction",
        "Same as audit & translation (%@)": "Identique à vérification et traduction (%@)",
        "Summaries, minutes and questions about results also use the audit & translation LLM.": "Les résumés, les comptes rendus et les questions sur les résultats utilisent aussi le LLM de vérification et traduction.",
        "Transcription model": "Modèle de transcription",
        "Waiting for audit/translation to finish (the chat LLM is a different model)": "En attente de la fin de la vérification ou de la traduction (le LLM de la discussion est un autre modèle)",
        "You can change the LLM after the audit or translation finishes.": "Vous pourrez changer de LLM une fois la vérification ou la traduction terminée.",
    ]
}
