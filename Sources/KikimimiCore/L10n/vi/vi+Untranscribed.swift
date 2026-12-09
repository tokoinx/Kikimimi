// ベトナム語 の表のうち、話し声が在るのに文字にならなかった所の知らせ (結果の画面の上の帯) (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let viUntranscribed: [String: String] = [
        "Speech was found in %d place, but no text was written there.": "Có giọng nói ở %d chỗ nhưng ở đó không có chữ nào được chép.",
        "Speech was found in %d places, but no text was written there.": "Có giọng nói ở %d chỗ nhưng ở đó không có chữ nào được chép.",
        "About %d seconds of speech in total. Choose a time in “Go to a time” to jump there and listen. The result was not changed.": "Tổng cộng khoảng %d giây giọng nói. Chọn một thời điểm trong “Đến thời điểm” để chuyển đến đó và nghe. Kết quả không bị thay đổi.",
        "If Japanese and English are mixed, transcribing again with “Japanese + English” may write these parts.": "Nếu tiếng Nhật và tiếng Anh xen lẫn, chép lời lại bằng “Nhật + Anh” có thể chép được những phần này.",
        "Go to a time": "Đến thời điểm",
        "%1$@ (about %2$d seconds)": "%1$@ (khoảng %2$d giây)",
        "…and %d more": "…và %d chỗ nữa",
    ]
}
