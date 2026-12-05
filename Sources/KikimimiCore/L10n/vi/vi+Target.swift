// ベトナム語 の表のうち、結果ごとの訳す先: 結果の画面の「訳す先」のメニュー・翻訳のボタンと理由・設定の注記 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let viTarget: [String: String] = [
        "Change the usual language to translate into…": "Đổi ngôn ngữ dịch thường dùng…",
        "Choose the language to translate this result into. The usual language is set in Settings.": "Chọn ngôn ngữ để dịch kết quả này. Ngôn ngữ thường dùng được đặt trong Cài đặt.",
        "Everything is already translated into %@.": "Mọi thứ đã được dịch sang %@.",
        "This result is already in %@. Choose another language to translate it.": "Kết quả này đã bằng %@. Hãy chọn ngôn ngữ khác để dịch.",
        "Translate into: %@": "Dịch sang: %@",
        "Translate the rest to %@": "Dịch phần còn lại sang %@",
        "Wait until the audit or translation finishes.": "Hãy đợi kiểm tra hoặc dịch xong.",
        "When the download finishes, the file goes into this folder.": "Khi tải xong, tệp sẽ được đặt vào thư mục này.",
        "You can choose the language for each result with “Translate into” on the result screen.": "Bạn có thể chọn ngôn ngữ cho từng kết quả bằng “Dịch sang” trên màn hình kết quả.",
        "You cannot change the language to translate into during audit or translation. Wait until it finishes.": "Không thể đổi ngôn ngữ dịch khi đang kiểm tra hoặc dịch. Hãy đợi xong.",
    ]
}
