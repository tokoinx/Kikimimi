// スペイン語 の表のうち、保存した結果の整理: 名前を変える・フォルダ・タグ・タグで絞る (JobListView の右クリック・NameSheet・TagFilterMenu) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let esOrganize: [String: String] = [
        "Rename…": "Renombrar…",
        "Rename": "Renombrar",
        "Move to Folder": "Mover a carpeta",
        "New Folder…": "Nueva carpeta…",
        "New Folder": "Nueva carpeta",
        "Remove from Folder": "Quitar de la carpeta",
        "Tags": "Etiquetas",
        "New Tag…": "Nueva etiqueta…",
        "New Tag": "Nueva etiqueta",
        "All results": "Todos los resultados",
        "Showing only results tagged #%@": "Mostrando solo los resultados con la etiqueta #%@",
        "Show only the results with a tag": "Mostrar solo los resultados con una etiqueta",
        "Filter by tag": "Filtrar por etiqueta",
        "Name": "Nombre",
        "Enter a name.": "Introduce un nombre.",
        "Up to %d character. The rest will be cut.": "Hasta %d carácter. El resto se recortará.",
        "Up to %d characters. The rest will be cut.": "Hasta %d caracteres. El resto se recortará.",
    ]
}
