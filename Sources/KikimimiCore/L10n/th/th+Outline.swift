// タイ語 の表のうち、要約とチャプター (Outliner・OutlinePane・要約の仕事の知らせ) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let thOutline: [String: String] = [
        "Summary": "สรุป",
        "Summary (.md)": "สรุป (.md)",
        "Key points": "ประเด็นสำคัญ",
        "Chapters": "บท",
        "Make a summary": "สร้างสรุป",
        "Make again": "สร้างใหม่",
        "A summary and chapters are made by the LLM on your Mac. Each point shows the line it comes from.": "สรุปและบทสร้างโดย LLM ในเครื่อง Mac ของคุณ ทุกประเด็นจะบอกบรรทัดที่เป็นที่มา",
        "Show a summary and chapters on the right, made by the LLM on your Mac (click a point to see the line it comes from)": "แสดงสรุปและบทที่ด้านขวา สร้างโดย LLM ในเครื่อง Mac ของคุณ (คลิกประเด็นเพื่อดูบรรทัดที่เป็นที่มา)",
        "Show the line this comes from (%@)": "ดูบรรทัดที่เป็นที่มา (%@)",
        "Show the line where this chapter starts (%@)": "ดูบรรทัดที่บทนี้เริ่มต้น (%@)",
        "Key point: %@": "ประเด็นสำคัญ: %@",
        "Chapter at %1$@: %2$@": "บทที่ %1$@: %2$@",
        "Made with %1$@ · %2$@": "สร้างด้วย %1$@ · %2$@",
        "Copy the summary as Markdown text": "คัดลอกสรุปเป็นข้อความ Markdown",
        "Summarizing…": "กำลังสร้างสรุป…",
        "Summarizing… (loading the LLM)": "กำลังสร้างสรุป… (กำลังโหลด LLM)",
        "Summarizing %1$d/%2$d": "กำลังสร้างสรุป %1$d/%2$d",
        "Could not summarize: %@": "สร้างสรุปไม่ได้: %@",
        "Making the summary was canceled. The previous summary is kept.": "ยกเลิกการสร้างสรุปแล้ว สรุปเดิมจะยังอยู่",
        "Making a summary needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "การสร้างสรุปต้องใช้ LLM ในเครื่อง “%@” ดาวน์โหลดได้ในแท็บ “ตรวจสอบและแปล” ของการตั้งค่า",
        "A summary is being made. It will be stopped, then the result is removed from the list.": "กำลังสร้างสรุปอยู่ ระบบจะหยุดก่อน แล้วนำผลออกจากรายการ",
        "A summary is being made. It will be stopped, then the result is moved to the Trash.": "กำลังสร้างสรุปอยู่ ระบบจะหยุดก่อน แล้วย้ายผลไปถังขยะ",
        "The LLM’s answer could not be read in %d place, so the summary may miss a part of the recording.": "อ่านคำตอบของ LLM ไม่ได้ %d จุด สรุปจึงอาจขาดบางส่วนของการบันทึก",
        "The LLM’s answer could not be read in %d places, so the summary may miss parts of the recording.": "อ่านคำตอบของ LLM ไม่ได้ %d จุด สรุปจึงอาจขาดบางส่วนของการบันทึก",
        "The LLM’s answer could not be read, so no summary was made.": "อ่านคำตอบของ LLM ไม่ได้ จึงสร้างสรุปไม่ได้",
        "There is no text to summarize.": "ไม่มีข้อความให้สรุป",
    ]
}
