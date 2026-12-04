// ベトナム語 の表のうち、オンライン会議の音: 会議・この Mac の音の録音の入口・録音中の帯・許可と途中で止まった時の知らせの文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let viMeeting: [String: String] = [
        "Get the consent of the other people before you record them.": "Hãy xin sự đồng ý của người khác trước khi ghi âm họ.",
        "Kikimimi is not allowed to record this Mac’s sound. In System Settings › Privacy & Security › Screen & System Audio Recording, allow Kikimimi, then open Kikimimi again.": "Kikimimi không được phép ghi âm âm thanh của máy Mac này. Trong Cài đặt hệ thống › Quyền riêng tư & Bảo mật › Ghi màn hình & âm thanh hệ thống, hãy cho phép Kikimimi rồi mở lại Kikimimi.",
        "No display was found to record this Mac’s sound from.": "Không tìm thấy màn hình nào để ghi âm thanh của máy Mac này.",
        "Open System Settings": "Mở Cài đặt hệ thống",
        "Record a meeting": "Ghi âm cuộc họp",
        "Record a meeting (microphone and this Mac’s sound)": "Ghi âm cuộc họp (micrô và âm thanh của máy Mac này)",
        "Record this Mac’s sound only": "Chỉ ghi âm thanh của máy Mac này",
        "Recording stopped because this Mac’s sound stopped. The recording so far will be transcribed. (%@)": "Đã dừng ghi âm vì âm thanh của máy Mac này đã dừng. Phần ghi âm đến giờ sẽ được chép lời. (%@)",
        "Recording the microphone and this Mac’s sound": "Đang ghi micrô và âm thanh của máy Mac này",
        "Recording this Mac’s sound": "Đang ghi âm thanh của máy Mac này",
        "This Mac’s sound stopped partway. The microphone is still being recorded.": "Âm thanh của máy Mac này đã dừng giữa chừng. Micrô vẫn đang được ghi.",
        "This Mac’s sound stopped.": "Âm thanh của máy Mac này đã dừng.",
    ]
}
