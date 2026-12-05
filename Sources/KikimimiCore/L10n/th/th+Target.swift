// タイ語 の表のうち、結果ごとの訳す先: 結果の画面の「訳す先」のメニュー・翻訳のボタンと理由・設定の注記 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let thTarget: [String: String] = [
        "Change the usual language to translate into…": "เปลี่ยนภาษาที่แปลตามปกติ…",
        "Choose the language to translate this result into. The usual language is set in Settings.": "เลือกภาษาที่จะแปลผลลัพธ์นี้ ภาษาตามปกติตั้งได้ในการตั้งค่า",
        "Everything is already translated into %@.": "แปลเป็น%@ครบแล้ว",
        "This result is already in %@. Choose another language to translate it.": "ผลลัพธ์นี้เป็น%@อยู่แล้ว จึงไม่มีส่วนที่ต้องแปล เลือกภาษาอื่นเพื่อแปล",
        "Translate into: %@": "แปลเป็น: %@",
        "Translate the rest to %@": "แปลส่วนที่เหลือเป็น%@",
        "Wait until the audit or translation finishes.": "โปรดรอจนการตรวจทานหรือการแปลเสร็จ",
        "When the download finishes, the file goes into this folder.": "เมื่อดาวน์โหลดเสร็จ ไฟล์จะอยู่ในโฟลเดอร์นี้",
        "You can choose the language for each result with “Translate into” on the result screen.": "เลือกภาษาของแต่ละผลลัพธ์ได้ที่ “แปลเป็น” ในหน้าผลลัพธ์",
        "You cannot change the language to translate into during audit or translation. Wait until it finishes.": "เปลี่ยนภาษาที่แปลไม่ได้ระหว่างการตรวจทานหรือการแปล โปรดรอจนเสร็จ",
    ]
}
