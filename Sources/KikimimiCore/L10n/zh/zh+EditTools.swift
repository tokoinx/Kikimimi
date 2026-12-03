// 中国語 の表のうち、すべて置き換える・行の色の印 (ハイライト)・ハイライトの書き出し (ReplaceSheet・EditToolsMenu・行の右クリック・LineMark) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let zhEditTools: [String: String] = [
        "Yellow": "黄色",
        "Green": "绿色",
        "Blue": "蓝色",
        "Pink": "粉色",
        "Replace all": "全部替换",
        "Replace all…": "全部替换…",
        "Find": "查找",
        "Replace with": "替换为",
        "Match case": "区分大小写",
        "%d line is left as it is: replacing would make it empty or too long.": "%d 行保持不变：替换后会变为空或过长。",
        "%d lines are left as they are: replacing would make them empty or too long.": "%d 行保持不变：替换后会变为空或过长。",
        "Replacing removes the translations of the changed lines. To translate them again, use “%@”.": "替换会删除已更改行的翻译。要重新翻译，请使用“%@”。",
        "Replace": "替换",
        "%1$@ in %2$@": "%2$@中 %1$@",
        "%d place": "%d 处",
        "%d places": "%d 处",
        "%d line": "%d 行",
        "%d lines": "%d 行",
        "Replaced %1$@ in %2$@.": "已替换 %2$@中的 %1$@。",
        "Undo the last replace": "撤销上次替换",
        "Show only highlighted lines": "仅显示高亮的行",
        "Edit tools": "编辑工具",
        "Replace all, and show only highlighted lines": "全部替换，以及仅显示高亮的行",
        "No highlighted lines. Right-click a line and choose “Highlight” to mark it.": "没有高亮的行。右键点按一行并选择“高亮”即可标记。",
        "Highlighted: %@": "已高亮：%@",
        "Highlight": "高亮",
        "Remove highlight": "移除高亮",
        "Highlights (.md)": "高亮 (.md)",
    ]
}
