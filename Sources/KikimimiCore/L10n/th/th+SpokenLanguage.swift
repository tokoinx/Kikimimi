// タイ語 の表のうち、話している言語の判定: 設定の言語と違うようだという知らせと、言語の詳しい表示 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let thSpokenLanguage: [String: String] = [
        "This recording sounds like %1$@. It is being transcribed as “%2$@”.": "เสียงบันทึกนี้ดูเหมือนเป็น%1$@ ตอนนี้กำลังถอดเสียงเป็น “%2$@”",
        "This recording sounds like %1$@. It was transcribed as “%2$@”.": "เสียงบันทึกนี้ดูเหมือนเป็น%1$@ ถอดเสียงเป็น “%2$@” แล้ว",
        "Your language setting was not changed. You can transcribe it again in the detected language; the current result stays.": "ไม่ได้เปลี่ยนการตั้งค่าภาษา คุณถอดเสียงใหม่ด้วยภาษาที่ตรวจพบได้ ผลลัพธ์ปัจจุบันจะยังอยู่",
        "Transcribe again in %@": "ถอดเสียงอีกครั้งเป็น%@",
        "Stop and transcribe again in %@": "หยุดแล้วถอดเสียงอีกครั้งเป็น%@",
        "Transcribe again with Auto-detect": "ถอดเสียงอีกครั้งด้วยการตรวจจับอัตโนมัติ",
        "Stop and transcribe again with Auto-detect": "หยุดแล้วถอดเสียงอีกครั้งด้วยการตรวจจับอัตโนมัติ",
        "Decided from the audio: %@": "ตัดสินจากเสียง: %@",
        "Languages alternate: %@": "ภาษาสลับกัน: %@",
        "Could not decide from the audio": "ตัดสินจากเสียงไม่ได้",
        "No speech was found": "ไม่พบเสียงพูด",
        "Not checked (the recording is short)": "ไม่ได้ตรวจ (เสียงบันทึกสั้น)",
        "Not checked (no VAD)": "ไม่ได้ตรวจ (ไม่มี VAD)",
        "Not checked": "ไม่ได้ตรวจ",
        "Setting: %@": "การตั้งค่า: %@",
        "Transcribed as: %@": "ถอดเสียงเป็น: %@",
        "Raw model probability (not a calibrated confidence)": "ความน่าจะเป็นดิบของโมเดล (ไม่ใช่ความมั่นใจที่ปรับเทียบแล้ว)",
        "Parts of the audio that were checked": "ส่วนของเสียงที่ตรวจแล้ว",
        "%d ms": "%d มิลลิวินาที",
        "Language details": "รายละเอียดภาษา",
    ]
}
