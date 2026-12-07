// ベトナム語 の表のうち、チャットが頼んだ設定をすぐ変える (agent): すぐ変えるのスイッチ・札の「元に戻した」・チャットの窓の説明 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let viAgent: [String: String] = [
        "After reading pages, changes are confirmed first.": "Sau khi đọc trang web, thay đổi sẽ được xác nhận trước.",
        "Apply requested settings right away": "Áp dụng ngay cài đặt được yêu cầu",
        "Ask about Kikimimi, or ask it to change a setting. When you ask, settings change right away. You can undo with “Undo”.": "Hãy hỏi về Kikimimi hoặc nhờ đổi một cài đặt. Khi bạn nhờ, cài đặt sẽ đổi ngay. Bạn có thể quay lại bằng “Hoàn tác”.",
        "The LLM runs on this Mac. When you ask, settings change right away. You can undo with “Undo”.": "LLM chạy trên máy Mac này. Khi bạn nhờ, cài đặt sẽ đổi ngay. Bạn có thể quay lại bằng “Hoàn tác”.",
        "Undone": "Đã hoàn tác",
    ]
}
