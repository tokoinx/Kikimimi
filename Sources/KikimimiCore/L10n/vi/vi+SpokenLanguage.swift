// ベトナム語 の表のうち、話している言語の判定: 設定の言語と違うようだという知らせと、言語の詳しい表示 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let viSpokenLanguage: [String: String] = [
        "This recording sounds like %1$@. It is being transcribed as “%2$@”.": "Bản ghi này có vẻ là %1$@. Đang chép lời theo “%2$@”.",
        "This recording sounds like %1$@. It was transcribed as “%2$@”.": "Bản ghi này có vẻ là %1$@. Đã chép lời theo “%2$@”.",
        "Your language setting was not changed. You can transcribe it again in the detected language; the current result stays.": "Cài đặt ngôn ngữ không bị thay đổi. Bạn có thể chép lời lại bằng ngôn ngữ đã nhận diện; kết quả hiện tại vẫn được giữ.",
        "Transcribe again in %@": "Chép lời lại bằng %@",
        "Stop and transcribe again in %@": "Dừng và chép lời lại bằng %@",
        "Transcribe again with Auto-detect": "Chép lời lại với tự động nhận diện",
        "Stop and transcribe again with Auto-detect": "Dừng và chép lời lại với tự động nhận diện",
        "Decided from the audio: %@": "Xác định từ âm thanh: %@",
        "Languages alternate: %@": "Các ngôn ngữ xen kẽ: %@",
        "Could not decide from the audio": "Không thể xác định từ âm thanh",
        "No speech was found": "Không tìm thấy lời nói",
        "Not checked (the recording is short)": "Chưa kiểm tra (bản ghi ngắn)",
        "Not checked (no VAD)": "Chưa kiểm tra (không có VAD)",
        "Not checked": "Chưa kiểm tra",
        "Setting: %@": "Cài đặt: %@",
        "Transcribed as: %@": "Đã chép lời theo: %@",
        "Raw model probability (not a calibrated confidence)": "Xác suất thô của mô hình (không phải độ tin cậy đã hiệu chỉnh)",
        "Parts of the audio that were checked": "Các phần âm thanh đã kiểm tra",
        "%d ms": "%d ms",
        "Language details": "Chi tiết ngôn ngữ",
    ]
}
