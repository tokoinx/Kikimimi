// インドネシア語 の表のうち、モデルの名前と役目: ツールバー・設定・チャットの窓のモデルのピッカー、チャットの LLM、LLM の待ちの 1 行 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let idModels: [String: String] = [
        "%@ (not downloaded)": "%@ (belum diunduh)",
        "Add an LLM…": "Tambahkan LLM…",
        "Audit & translation LLM": "LLM untuk audit & terjemahan",
        "Chat LLM": "LLM untuk obrolan",
        "If chat uses a different model, chat waits during audit/translation and reloads each time it switches.": "Jika obrolan memakai model lain, obrolan menunggu selama audit atau terjemahan dan memuat ulang setiap kali berganti.",
        "No LLM": "Tidak ada LLM",
        "Same as audit & translation": "Sama dengan audit & terjemahan",
        "Same as audit & translation (%@)": "Sama dengan audit & terjemahan (%@)",
        "Summaries, minutes and questions about results also use the audit & translation LLM.": "Ringkasan, notulen, dan pertanyaan tentang hasil juga memakai LLM untuk audit & terjemahan.",
        "Transcription model": "Model transkripsi",
        "Waiting for audit/translation to finish (the chat LLM is a different model)": "Menunggu audit atau terjemahan selesai (LLM obrolan adalah model lain)",
        "You can change the LLM after the audit or translation finishes.": "LLM dapat diganti setelah audit atau terjemahan selesai.",
    ]
}
