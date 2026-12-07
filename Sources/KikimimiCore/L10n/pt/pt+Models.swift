// ポルトガル語 の表のうち、モデルの名前と役目: ツールバー・設定・チャットの窓のモデルのピッカー、チャットの LLM、LLM の待ちの 1 行 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ptModels: [String: String] = [
        "%@ (not downloaded)": "%@ (não baixado)",
        "Add an LLM…": "Adicionar um LLM…",
        "Audit & translation LLM": "LLM de auditoria e tradução",
        "Chat LLM": "LLM do chat",
        "If chat uses a different model, chat waits during audit/translation and reloads each time it switches.": "Se o chat usar outro modelo, ele espera durante a auditoria ou a tradução e recarrega a cada troca.",
        "No LLM": "Nenhum LLM",
        "Same as audit & translation": "Igual a auditoria e tradução",
        "Same as audit & translation (%@)": "Igual a auditoria e tradução (%@)",
        "Summaries, minutes and questions about results also use the audit & translation LLM.": "Resumos, atas e perguntas sobre resultados também usam o LLM de auditoria e tradução.",
        "Transcription model": "Modelo de transcrição",
        "Waiting for audit/translation to finish (the chat LLM is a different model)": "Aguardando o fim da auditoria ou da tradução (o LLM do chat é outro modelo)",
        "You can change the LLM after the audit or translation finishes.": "Você pode mudar o LLM quando a auditoria ou a tradução terminar.",
    ]
}
