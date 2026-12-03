// 中国語 の表のうち、保存した結果の整理: 名前を変える・フォルダ・タグ・タグで絞る (JobListView の右クリック・NameSheet・TagFilterMenu) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let zhOrganize: [String: String] = [
        "Rename…": "重新命名…",
        "Rename": "重新命名",
        "Move to Folder": "移到文件夹",
        "New Folder…": "新建文件夹…",
        "New Folder": "新建文件夹",
        "Remove from Folder": "从文件夹中移出",
        "Tags": "标签",
        "New Tag…": "新建标签…",
        "New Tag": "新建标签",
        "All results": "所有结果",
        "Showing only results tagged #%@": "仅显示带有标签 #%@ 的结果",
        "Show only the results with a tag": "仅显示带有某个标签的结果",
        "Filter by tag": "按标签过滤",
        "Name": "名称",
        "Enter a name.": "请输入名称。",
        "Up to %d character. The rest will be cut.": "最多 %d 个字符。其余部分将被截掉。",
        "Up to %d characters. The rest will be cut.": "最多 %d 个字符。其余部分将被截掉。",
    ]
}
