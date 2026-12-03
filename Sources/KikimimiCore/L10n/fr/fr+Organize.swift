// フランス語 の表のうち、保存した結果の整理: 名前を変える・フォルダ・タグ・タグで絞る (JobListView の右クリック・NameSheet・TagFilterMenu) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let frOrganize: [String: String] = [
        "Rename…": "Renommer…",
        "Rename": "Renommer",
        "Move to Folder": "Placer dans un dossier",
        "New Folder…": "Nouveau dossier…",
        "New Folder": "Nouveau dossier",
        "Remove from Folder": "Retirer du dossier",
        "Tags": "Tags",
        "New Tag…": "Nouveau tag…",
        "New Tag": "Nouveau tag",
        "All results": "Tous les résultats",
        "Showing only results tagged #%@": "Seuls les résultats avec le tag #%@ sont affichés",
        "Show only the results with a tag": "Afficher uniquement les résultats avec un tag",
        "Filter by tag": "Filtrer par tag",
        "Name": "Nom",
        "Enter a name.": "Saisissez un nom.",
        "Up to %d character. The rest will be cut.": "%d caractère au maximum. Le reste sera coupé.",
        "Up to %d characters. The rest will be cut.": "%d caractères au maximum. Le reste sera coupé.",
    ]
}
