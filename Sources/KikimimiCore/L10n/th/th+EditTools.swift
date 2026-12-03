// タイ語 の表のうち、すべて置き換える・行の色の印 (ハイライト)・ハイライトの書き出し (ReplaceSheet・EditToolsMenu・行の右クリック・LineMark) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let thEditTools: [String: String] = [
        "Yellow": "สีเหลือง",
        "Green": "สีเขียว",
        "Blue": "สีน้ำเงิน",
        "Pink": "สีชมพู",
        "Replace all": "แทนที่ทั้งหมด",
        "Replace all…": "แทนที่ทั้งหมด…",
        "Find": "ค้นหา",
        "Replace with": "แทนที่ด้วย",
        "Match case": "ตรงตามตัวพิมพ์",
        "%d line is left as it is: replacing would make it empty or too long.": "คงไว้ตามเดิม %d บรรทัด: การแทนที่จะทำให้ว่างหรือยาวเกินไป",
        "%d lines are left as they are: replacing would make them empty or too long.": "คงไว้ตามเดิม %d บรรทัด: การแทนที่จะทำให้ว่างหรือยาวเกินไป",
        "Replacing removes the translations of the changed lines. To translate them again, use “%@”.": "การแทนที่จะลบคำแปลของบรรทัดที่เปลี่ยน หากต้องการแปลใหม่ ให้ใช้ “%@”",
        "Replace": "แทนที่",
        "%1$@ in %2$@": "%1$@ ใน %2$@",
        "%d place": "%d ตำแหน่ง",
        "%d places": "%d ตำแหน่ง",
        "%d line": "%d บรรทัด",
        "%d lines": "%d บรรทัด",
        "Replaced %1$@ in %2$@.": "แทนที่ %1$@ ใน %2$@ แล้ว",
        "Undo the last replace": "เลิกทำการแทนที่ครั้งล่าสุด",
        "Show only highlighted lines": "แสดงเฉพาะบรรทัดที่ไฮไลต์",
        "Edit tools": "เครื่องมือแก้ไข",
        "Replace all, and show only highlighted lines": "แทนที่ทั้งหมด และแสดงเฉพาะบรรทัดที่ไฮไลต์",
        "No highlighted lines. Right-click a line and choose “Highlight” to mark it.": "ไม่มีบรรทัดที่ไฮไลต์ คลิกขวาที่บรรทัดแล้วเลือก “ไฮไลต์” เพื่อทำเครื่องหมาย",
        "Highlighted: %@": "ไฮไลต์แล้ว: %@",
        "Highlight": "ไฮไลต์",
        "Remove highlight": "เอาไฮไลต์ออก",
        "Highlights (.md)": "ไฮไลต์ (.md)",
    ]
}
