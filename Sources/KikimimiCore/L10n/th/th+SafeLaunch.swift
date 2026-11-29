// タイ語 の表のうち、安全な起動 (前の起動が終わりまで行かなかった時の窓) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let thSafeLaunch: [String: String] = [
        "Kikimimi did not finish starting last time": "ครั้งก่อน Kikimimi เริ่มทำงานไม่เสร็จ",
        "Your saved results have not been loaded yet. If one of them is the cause, you can open Kikimimi without loading them and look at the files in Finder.": "ยังไม่ได้โหลดผลที่บันทึกไว้ หากสาเหตุมาจากผลใดผลหนึ่ง คุณสามารถเปิด Kikimimi โดยไม่โหลดผลเหล่านั้น แล้วดูไฟล์ใน Finder ได้",
        "Kikimimi stopped while reading one saved result. You can set that result aside and load the rest. Its file is kept in its folder as “document.unreadable-…”.": "Kikimimi หยุดทำงานระหว่างอ่านผลที่บันทึกไว้หนึ่งรายการ คุณสามารถแยกผลนั้นไว้ แล้วโหลดผลที่เหลือได้ ไฟล์ของผลนั้นจะถูกเก็บไว้ในโฟลเดอร์ของมันในชื่อ “document.unreadable-…”",
        "Load saved results": "โหลดผลที่บันทึกไว้",
        "Quit Kikimimi": "ออกจาก Kikimimi",
        "Open without loading": "เปิดโดยไม่โหลด",
        "Set that result aside and load": "แยกผลนั้นไว้แล้วโหลด",
        "The result that was being read when Kikimimi stopped was set aside. Its file is kept in its folder as “document.unreadable-…”.": "แยกผลที่กำลังอ่านอยู่ตอนที่ Kikimimi หยุดทำงานไว้แล้ว ไฟล์ของผลนั้นถูกเก็บไว้ในโฟลเดอร์ของมันในชื่อ “document.unreadable-…”",
        "Saved results were not loaded this time. They will be loaded the next time you open Kikimimi.": "ครั้งนี้ไม่ได้โหลดผลที่บันทึกไว้ จะโหลดในครั้งถัดไปที่คุณเปิด Kikimimi",
    ]
}
