// 韓国語 の表のうち、保存した結果の整理: 名前を変える・フォルダ・タグ・タグで絞る (JobListView の右クリック・NameSheet・TagFilterMenu) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let koOrganize: [String: String] = [
        "Rename…": "이름 변경…",
        "Rename": "이름 변경",
        "Move to Folder": "폴더로 이동",
        "New Folder…": "새로운 폴더…",
        "New Folder": "새로운 폴더",
        "Remove from Folder": "폴더에서 제거",
        "Tags": "태그",
        "New Tag…": "새로운 태그…",
        "New Tag": "새로운 태그",
        "All results": "모든 결과",
        "Showing only results tagged #%@": "태그 #%@이(가) 있는 결과만 표시 중",
        "Show only the results with a tag": "태그가 있는 결과만 표시",
        "Filter by tag": "태그로 필터링",
        "Name": "이름",
        "Enter a name.": "이름을 입력하십시오.",
        "Up to %d character. The rest will be cut.": "최대 %d자입니다. 나머지는 잘립니다.",
        "Up to %d characters. The rest will be cut.": "최대 %d자입니다. 나머지는 잘립니다.",
    ]
}
