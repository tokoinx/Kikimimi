// ドイツ語 の表のうち、すべて置き換える・行の色の印 (ハイライト)・ハイライトの書き出し (ReplaceSheet・EditToolsMenu・行の右クリック・LineMark) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let deEditTools: [String: String] = [
        "Yellow": "Gelb",
        "Green": "Grün",
        "Blue": "Blau",
        "Pink": "Pink",
        "Replace all": "Alle ersetzen",
        "Replace all…": "Alle ersetzen…",
        "Find": "Suchen",
        "Replace with": "Ersetzen durch",
        "Match case": "Groß-/Kleinschreibung beachten",
        "%d line is left as it is: replacing would make it empty or too long.": "%d Zeile bleibt unverändert: Durch das Ersetzen würde sie leer oder zu lang.",
        "%d lines are left as they are: replacing would make them empty or too long.": "%d Zeilen bleiben unverändert: Durch das Ersetzen würden sie leer oder zu lang.",
        "Replacing removes the translations of the changed lines. To translate them again, use “%@”.": "Beim Ersetzen werden die Übersetzungen der geänderten Zeilen entfernt. Um sie erneut zu übersetzen, verwenden Sie „%@“.",
        "Replace": "Ersetzen",
        "%1$@ in %2$@": "%1$@ in %2$@",
        "%d place": "%d Stelle",
        "%d places": "%d Stellen",
        "%d line": "%d Zeile",
        "%d lines": "%d Zeilen",
        "Replaced %1$@ in %2$@.": "%1$@ in %2$@ ersetzt.",
        "Undo the last replace": "Letztes Ersetzen widerrufen",
        "Show only highlighted lines": "Nur markierte Zeilen anzeigen",
        "Edit tools": "Bearbeitungswerkzeuge",
        "Replace all, and show only highlighted lines": "Alle ersetzen und nur markierte Zeilen anzeigen",
        "No highlighted lines. Right-click a line and choose “Highlight” to mark it.": "Keine markierten Zeilen. Klicken Sie mit der rechten Maustaste auf eine Zeile und wählen Sie „Markieren“.",
        "Highlighted: %@": "Markiert: %@",
        "Highlight": "Markieren",
        "Remove highlight": "Markierung entfernen",
        "Highlights (.md)": "Markierungen (.md)",
    ]
}
