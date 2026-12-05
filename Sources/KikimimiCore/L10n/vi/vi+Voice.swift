// ベトナム語 の表のうち、チャットの声でのやりとり: 入力の欄のマイクのボタン・帯・知らせの文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let viVoice: [String: String] = [
        "Listening…": "Đang nghe…",
        "Nothing was said, so talking by voice was turned off.": "Không có ai nói, nên trò chuyện bằng giọng nói đã tắt.",
        "Reading the answer aloud…": "Đang đọc to câu trả lời…",
        "Stop reading": "Dừng đọc",
        "Stop talking": "Dừng nói",
        "Talk by voice": "Nói bằng giọng nói",
        "Talking by voice is not available now.": "Hiện không thể trò chuyện bằng giọng nói.",
        "Talking by voice is not available while a transcription is running.": "Không thể trò chuyện bằng giọng nói khi đang chép lời.",
        "Talking by voice is not available while an answer is being written.": "Không thể trò chuyện bằng giọng nói khi đang viết câu trả lời.",
        "Talking by voice is not available while recording.": "Không thể trò chuyện bằng giọng nói khi đang ghi âm.",
        "To talk by voice, download a transcription model in Settings.": "Để nói bằng giọng nói, hãy tải mô hình chép lời trong Cài đặt.",
        "To talk by voice, download an LLM in Settings.": "Để nói bằng giọng nói, hãy tải LLM trong Cài đặt.",
        "Turning your voice into text…": "Đang chuyển giọng nói thành văn bản…",
        "What you said could not be caught, so talking by voice was turned off.": "Không nghe rõ điều bạn nói, nên trò chuyện bằng giọng nói đã tắt.",
        "What you said could not be caught. Please say it again.": "Không nghe rõ điều bạn nói. Vui lòng nói lại.",
    ]
}
