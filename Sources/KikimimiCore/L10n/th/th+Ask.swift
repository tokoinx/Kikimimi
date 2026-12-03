// タイ語 の表のうち、文字起こしへの質問: 質問の欄 (AskPane)・答えの知らせ・書き出し (TranscriptQA・AppModel+Ask) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let thAsk: [String: String] = [
        "The transcript does not seem to say.": "ดูเหมือนว่าข้อความถอดเสียงไม่ได้กล่าวถึง",
        "%d line could not be read.": "อ่านไม่ได้ %d บรรทัด",
        "%d lines could not be read.": "อ่านไม่ได้ %d บรรทัด",
        "Type a question.": "ป้อนคำถาม",
        "There is no text to search for the answer.": "ไม่มีข้อความให้ค้นหาคำตอบ",
        "The LLM’s answer could not be read, so there is no answer.": "อ่านคำตอบของ LLM ไม่ได้ จึงไม่มีคำตอบ",
        "Answering questions needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "การตอบคำถามต้องใช้ LLM ในเครื่อง “%@” ดาวน์โหลดได้ในแท็บ “ตรวจสอบและแปล” ของการตั้งค่า",
        "Could not answer: %@": "ตอบไม่ได้: %@",
        "Questions and answers (.md)": "คำถามและคำตอบ (.md)",
        "Summary or questions": "สรุปหรือคำถาม",
        "Questions": "คำถาม",
        "Ask a question about this recording. The LLM on your Mac answers only from the transcript, and each point shows the lines it comes from.": "ถามคำถามเกี่ยวกับการบันทึกนี้ได้ LLM ใน Mac จะตอบจากข้อความถอดเสียงเท่านั้น และแต่ละประเด็นจะแสดงบรรทัดที่มา",
        "Reading %1$d/%2$d": "กำลังอ่าน %1$d/%2$d",
        "Ask about the transcript": "ถามเกี่ยวกับข้อความถอดเสียง",
        "Answers can be wrong. Press a time to check the line it comes from.": "คำตอบอาจผิดได้ กดที่เวลาเพื่อตรวจสอบบรรทัดที่มา",
        "Question: %@": "คำถาม: %@",
        "Copy this answer as Markdown text": "คัดลอกคำตอบนี้เป็นข้อความ Markdown",
        "Delete this answer": "ลบคำตอบนี้",
        "Answer: %@": "คำตอบ: %@",
        "This line is no longer in the transcript": "บรรทัดนี้ไม่อยู่ในข้อความถอดเสียงแล้ว",
        "This answer was stopped partway. Lines not read: %d.": "คำตอบนี้หยุดกลางคัน บรรทัดที่ยังไม่ได้อ่าน: %d",
        "Stop reading and keep the points found so far": "หยุดอ่านและเก็บประเด็นที่พบจนถึงตอนนี้",
    ]
}
