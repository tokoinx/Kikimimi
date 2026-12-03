// ベトナム語 の表のうち、すべて置き換える・行の色の印 (ハイライト)・ハイライトの書き出し (ReplaceSheet・EditToolsMenu・行の右クリック・LineMark) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let viEditTools: [String: String] = [
        "Yellow": "Vàng",
        "Green": "Xanh lá",
        "Blue": "Xanh dương",
        "Pink": "Hồng",
        "Replace all": "Thay thế tất cả",
        "Replace all…": "Thay thế tất cả…",
        "Find": "Tìm",
        "Replace with": "Thay bằng",
        "Match case": "Phân biệt chữ hoa/thường",
        "%d line is left as it is: replacing would make it empty or too long.": "%d dòng được giữ nguyên: thay thế sẽ làm dòng trống hoặc quá dài.",
        "%d lines are left as they are: replacing would make them empty or too long.": "%d dòng được giữ nguyên: thay thế sẽ làm dòng trống hoặc quá dài.",
        "Replacing removes the translations of the changed lines. To translate them again, use “%@”.": "Thay thế sẽ xóa bản dịch của các dòng đã đổi. Để dịch lại, hãy dùng “%@”.",
        "Replace": "Thay thế",
        "%1$@ in %2$@": "%1$@ trong %2$@",
        "%d place": "%d chỗ",
        "%d places": "%d chỗ",
        "%d line": "%d dòng",
        "%d lines": "%d dòng",
        "Replaced %1$@ in %2$@.": "Đã thay thế %1$@ trong %2$@.",
        "Undo the last replace": "Hoàn tác lần thay thế cuối",
        "Show only highlighted lines": "Chỉ hiện các dòng được tô sáng",
        "Edit tools": "Công cụ chỉnh sửa",
        "Replace all, and show only highlighted lines": "Thay thế tất cả và chỉ hiện các dòng được tô sáng",
        "No highlighted lines. Right-click a line and choose “Highlight” to mark it.": "Không có dòng nào được tô sáng. Bấm chuột phải vào một dòng và chọn “Tô sáng” để đánh dấu.",
        "Highlighted: %@": "Được tô sáng: %@",
        "Highlight": "Tô sáng",
        "Remove highlight": "Bỏ tô sáng",
        "Highlights (.md)": "Tô sáng (.md)",
    ]
}
