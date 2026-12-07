// タイ語 の表のうち、モデルの名前と役目: ツールバー・設定・チャットの窓のモデルのピッカー、チャットの LLM、LLM の待ちの 1 行 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let thModels: [String: String] = [
        "%@ (not downloaded)": "%@ (ยังไม่ได้ดาวน์โหลด)",
        "Add an LLM…": "เพิ่ม LLM…",
        "Audit & translation LLM": "LLM สำหรับตรวจสอบและแปล",
        "Chat LLM": "LLM สำหรับแชต",
        "If chat uses a different model, chat waits during audit/translation and reloads each time it switches.": "ถ้าแชตใช้โมเดลอื่น แชตจะรอระหว่างการตรวจสอบหรือการแปล และโหลดใหม่ทุกครั้งที่สลับ",
        "No LLM": "ไม่มี LLM",
        "Same as audit & translation": "เหมือนกับตรวจสอบและแปล",
        "Same as audit & translation (%@)": "เหมือนกับตรวจสอบและแปล (%@)",
        "Summaries, minutes and questions about results also use the audit & translation LLM.": "สรุป บันทึกการประชุม และคำถามเกี่ยวกับผลลัพธ์ก็ใช้ LLM สำหรับตรวจสอบและแปลด้วย",
        "Transcription model": "โมเดลถอดเสียง",
        "Waiting for audit/translation to finish (the chat LLM is a different model)": "กำลังรอให้การตรวจสอบหรือการแปลเสร็จ (LLM สำหรับแชตเป็นโมเดลอื่น)",
        "You can change the LLM after the audit or translation finishes.": "เปลี่ยน LLM ได้หลังการตรวจสอบหรือการแปลเสร็จ",
    ]
}
