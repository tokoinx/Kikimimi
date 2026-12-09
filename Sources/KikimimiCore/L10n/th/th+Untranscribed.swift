// タイ語 の表のうち、話し声が在るのに文字にならなかった所の知らせ (結果の画面の上の帯) (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let thUntranscribed: [String: String] = [
        "Speech was found in %d place, but no text was written there.": "พบเสียงพูด %d ตำแหน่ง แต่ไม่มีข้อความถูกเขียนไว้ตรงนั้น",
        "Speech was found in %d places, but no text was written there.": "พบเสียงพูด %d ตำแหน่ง แต่ไม่มีข้อความถูกเขียนไว้ตรงนั้น",
        "About %d seconds of speech in total. Choose a time in “Go to a time” to jump there and listen. The result was not changed.": "รวมเสียงพูดประมาณ %d วินาที เลือกเวลาใน “ไปยังเวลา” เพื่อข้ามไปฟังตรงนั้น ผลลัพธ์ไม่ได้ถูกเปลี่ยน",
        "If Japanese and English are mixed, transcribing again with “Japanese + English” may write these parts.": "ถ้ามีภาษาญี่ปุ่นและอังกฤษปนกัน การถอดเสียงใหม่ด้วย “ญี่ปุ่น + อังกฤษ” อาจเขียนส่วนเหล่านี้ได้",
        "Go to a time": "ไปยังเวลา",
        "%1$@ (about %2$d seconds)": "%1$@ (ประมาณ %2$d วินาที)",
        "…and %d more": "…และอีก %d ตำแหน่ง",
    ]
}
