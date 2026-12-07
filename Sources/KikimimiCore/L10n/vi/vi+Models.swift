// ベトナム語 の表のうち、モデルの名前と役目: ツールバー・設定・チャットの窓のモデルのピッカー、チャットの LLM、LLM の待ちの 1 行 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let viModels: [String: String] = [
        "%@ (not downloaded)": "%@ (chưa tải về)",
        "Add an LLM…": "Thêm LLM…",
        "Audit & translation LLM": "LLM cho rà soát & dịch",
        "Chat LLM": "LLM cho trò chuyện",
        "If chat uses a different model, chat waits during audit/translation and reloads each time it switches.": "Nếu trò chuyện dùng mô hình khác, nó sẽ chờ trong lúc rà soát hoặc dịch và tải lại mỗi khi chuyển.",
        "No LLM": "Không có LLM",
        "Same as audit & translation": "Giống rà soát & dịch",
        "Same as audit & translation (%@)": "Giống rà soát & dịch (%@)",
        "Summaries, minutes and questions about results also use the audit & translation LLM.": "Tóm tắt, biên bản và câu hỏi về kết quả cũng dùng LLM cho rà soát & dịch.",
        "Transcription model": "Mô hình chép lời",
        "Waiting for audit/translation to finish (the chat LLM is a different model)": "Đang chờ rà soát hoặc dịch xong (LLM cho trò chuyện là mô hình khác)",
        "You can change the LLM after the audit or translation finishes.": "Có thể đổi LLM sau khi rà soát hoặc dịch xong.",
    ]
}
