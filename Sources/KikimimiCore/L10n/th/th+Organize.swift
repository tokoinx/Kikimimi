// タイ語 の表のうち、保存した結果の整理: 名前を変える・フォルダ・タグ・タグで絞る (JobListView の右クリック・NameSheet・TagFilterMenu) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let thOrganize: [String: String] = [
        "Rename…": "เปลี่ยนชื่อ…",
        "Rename": "เปลี่ยนชื่อ",
        "Move to Folder": "ย้ายไปยังโฟลเดอร์",
        "New Folder…": "โฟลเดอร์ใหม่…",
        "New Folder": "โฟลเดอร์ใหม่",
        "Remove from Folder": "เอาออกจากโฟลเดอร์",
        "Tags": "แท็ก",
        "New Tag…": "แท็กใหม่…",
        "New Tag": "แท็กใหม่",
        "All results": "ผลลัพธ์ทั้งหมด",
        "Showing only results tagged #%@": "กำลังแสดงเฉพาะผลลัพธ์ที่มีแท็ก #%@",
        "Show only the results with a tag": "แสดงเฉพาะผลลัพธ์ที่มีแท็ก",
        "Filter by tag": "กรองตามแท็ก",
        "Name": "ชื่อ",
        "Enter a name.": "ป้อนชื่อ",
        "Up to %d character. The rest will be cut.": "ไม่เกิน %d อักขระ ส่วนที่เหลือจะถูกตัดออก",
        "Up to %d characters. The rest will be cut.": "ไม่เกิน %d อักขระ ส่วนที่เหลือจะถูกตัดออก",
    ]
}
