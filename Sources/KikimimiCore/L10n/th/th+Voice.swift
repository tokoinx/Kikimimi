// タイ語 の表のうち、チャットの声でのやりとり: 入力の欄のマイクのボタン・帯・知らせの文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let thVoice: [String: String] = [
        "Listening…": "กำลังฟัง…",
        "Nothing was said, so talking by voice was turned off.": "ไม่มีเสียงพูด จึงปิดการคุยด้วยเสียงแล้ว",
        "Reading the answer aloud…": "กำลังอ่านคำตอบออกเสียง…",
        "Stop reading": "หยุดอ่าน",
        "Stop talking": "หยุดคุยด้วยเสียง",
        "Talk by voice": "พูดด้วยเสียง",
        "Talking by voice is not available now.": "ขณะนี้ใช้การคุยด้วยเสียงไม่ได้",
        "Talking by voice is not available while a transcription is running.": "ใช้การคุยด้วยเสียงไม่ได้ระหว่างการถอดเสียง",
        "Talking by voice is not available while an answer is being written.": "ใช้การคุยด้วยเสียงไม่ได้ระหว่างที่กำลังเขียนคำตอบ",
        "Talking by voice is not available while recording.": "ใช้การคุยด้วยเสียงไม่ได้ระหว่างการบันทึกเสียง",
        "To talk by voice, download a transcription model in Settings.": "หากต้องการคุยด้วยเสียง ให้ดาวน์โหลดโมเดลถอดเสียงในการตั้งค่า",
        "To talk by voice, download an LLM in Settings.": "หากต้องการคุยด้วยเสียง ให้ดาวน์โหลด LLM ในการตั้งค่า",
        "Turning your voice into text…": "กำลังแปลงเสียงของคุณเป็นข้อความ…",
        "What you said could not be caught, so talking by voice was turned off.": "ฟังสิ่งที่คุณพูดไม่ออก จึงปิดการคุยด้วยเสียงแล้ว",
        "What you said could not be caught. Please say it again.": "ฟังสิ่งที่คุณพูดไม่ออก โปรดพูดอีกครั้ง",
    ]
}
