// イタリア語 の表のうち、すべて置き換える・行の色の印 (ハイライト)・ハイライトの書き出し (ReplaceSheet・EditToolsMenu・行の右クリック・LineMark) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let itEditTools: [String: String] = [
        "Yellow": "Giallo",
        "Green": "Verde",
        "Blue": "Blu",
        "Pink": "Rosa",
        "Replace all": "Sostituisci tutto",
        "Replace all…": "Sostituisci tutto…",
        "Find": "Trova",
        "Replace with": "Sostituisci con",
        "Match case": "Maiuscole/minuscole",
        "%d line is left as it is: replacing would make it empty or too long.": "%d riga resta invariata: la sostituzione la renderebbe vuota o troppo lunga.",
        "%d lines are left as they are: replacing would make them empty or too long.": "%d righe restano invariate: la sostituzione le renderebbe vuote o troppo lunghe.",
        "Replacing removes the translations of the changed lines. To translate them again, use “%@”.": "La sostituzione rimuove le traduzioni delle righe modificate. Per tradurle di nuovo, usa “%@”.",
        "Replace": "Sostituisci",
        "%1$@ in %2$@": "%1$@ in %2$@",
        "%d place": "%d punto",
        "%d places": "%d punti",
        "%d line": "%d riga",
        "%d lines": "%d righe",
        "Replaced %1$@ in %2$@.": "Sostituzione eseguita: %1$@ in %2$@.",
        "Undo the last replace": "Annulla l’ultima sostituzione",
        "Show only highlighted lines": "Mostra solo le righe evidenziate",
        "Edit tools": "Strumenti di modifica",
        "Replace all, and show only highlighted lines": "Sostituisci tutto e mostra solo le righe evidenziate",
        "No highlighted lines. Right-click a line and choose “Highlight” to mark it.": "Nessuna riga evidenziata. Fai clic con il tasto destro su una riga e scegli “Evidenzia” per contrassegnarla.",
        "Highlighted: %@": "Evidenziata: %@",
        "Highlight": "Evidenzia",
        "Remove highlight": "Rimuovi evidenziazione",
        "Highlights (.md)": "Evidenziazioni (.md)",
    ]
}
