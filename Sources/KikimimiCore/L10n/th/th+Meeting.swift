// タイ語 の表のうち、オンライン会議の音: 会議・この Mac の音の録音の入口・録音中の帯・許可と途中で止まった時の知らせの文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let thMeeting: [String: String] = [
        "Get the consent of the other people before you record them.": "โปรดขอความยินยอมจากผู้อื่นก่อนบันทึกเสียงพวกเขา",
        "Kikimimi is not allowed to record this Mac’s sound. In System Settings › Privacy & Security › Screen & System Audio Recording, allow Kikimimi, then open Kikimimi again.": "Kikimimi ไม่ได้รับอนุญาตให้บันทึกเสียงของ Mac เครื่องนี้ ไปที่การตั้งค่าระบบ › ความเป็นส่วนตัวและความปลอดภัย › การบันทึกหน้าจอและเสียงของระบบ อนุญาต Kikimimi แล้วเปิด Kikimimi ใหม่",
        "No display was found to record this Mac’s sound from.": "ไม่พบจอภาพสำหรับบันทึกเสียงของ Mac เครื่องนี้",
        "Open System Settings": "เปิดการตั้งค่าระบบ",
        "Record a meeting": "บันทึกการประชุม",
        "Record a meeting (microphone and this Mac’s sound)": "บันทึกการประชุม (ไมโครโฟนและเสียงของ Mac เครื่องนี้)",
        "Record this Mac’s sound only": "บันทึกเฉพาะเสียงของ Mac เครื่องนี้",
        "Recording stopped because this Mac’s sound stopped. The recording so far will be transcribed. (%@)": "หยุดบันทึกแล้ว เพราะเสียงของ Mac เครื่องนี้หยุด ส่วนที่บันทึกไว้จนถึงตอนนี้จะถูกถอดความ (%@)",
        "Recording the microphone and this Mac’s sound": "กำลังบันทึกไมโครโฟนและเสียงของ Mac เครื่องนี้",
        "Recording this Mac’s sound": "กำลังบันทึกเสียงของ Mac เครื่องนี้",
        "This Mac’s sound stopped partway. The microphone is still being recorded.": "เสียงของ Mac เครื่องนี้หยุดกลางทาง ไมโครโฟนยังคงบันทึกอยู่",
        "This Mac’s sound stopped.": "เสียงของ Mac เครื่องนี้หยุดแล้ว",
    ]
}
