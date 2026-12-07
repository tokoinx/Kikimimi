// タイ語 の表のうち、チャットが頼んだ設定をすぐ変える (agent): すぐ変えるのスイッチ・札の「元に戻した」・チャットの窓の説明 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let thAgent: [String: String] = [
        "After reading pages, changes are confirmed first.": "หลังอ่านหน้าเว็บแล้ว จะยืนยันก่อนเปลี่ยน",
        "Apply requested settings right away": "ใช้การตั้งค่าที่ขอทันที",
        "Ask about Kikimimi, or ask it to change a setting. When you ask, settings change right away. You can undo with “Undo”.": "ถามเกี่ยวกับ Kikimimi หรือขอให้เปลี่ยนการตั้งค่าได้ เมื่อขอ การตั้งค่าจะเปลี่ยนทันที ย้อนกลับได้ด้วย “เลิกทำ”",
        "The LLM runs on this Mac. When you ask, settings change right away. You can undo with “Undo”.": "LLM ทำงานบน Mac เครื่องนี้ เมื่อขอ การตั้งค่าจะเปลี่ยนทันที ย้อนกลับได้ด้วย “เลิกทำ”",
        "Undone": "เลิกทำแล้ว",
    ]
}
