// ロシア語 の表のうち、保存した結果の整理: 名前を変える・フォルダ・タグ・タグで絞る (JobListView の右クリック・NameSheet・TagFilterMenu) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ruOrganize: [String: String] = [
        "Rename…": "Переименовать…",
        "Rename": "Переименовать",
        "Move to Folder": "Переместить в папку",
        "New Folder…": "Новая папка…",
        "New Folder": "Новая папка",
        "Remove from Folder": "Убрать из папки",
        "Tags": "Теги",
        "New Tag…": "Новый тег…",
        "New Tag": "Новый тег",
        "All results": "Все результаты",
        "Showing only results tagged #%@": "Показаны только результаты с тегом #%@",
        "Show only the results with a tag": "Показывать только результаты с тегом",
        "Filter by tag": "Фильтр по тегу",
        "Name": "Имя",
        "Enter a name.": "Введите имя.",
        "Up to %d character. The rest will be cut.": "Не больше символов: %d. Остальное будет обрезано.",
        "Up to %d characters. The rest will be cut.": "Не больше символов: %d. Остальное будет обрезано.",
    ]
}
