// スペイン語 の表のうち、すべて置き換える・行の色の印 (ハイライト)・ハイライトの書き出し (ReplaceSheet・EditToolsMenu・行の右クリック・LineMark) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let esEditTools: [String: String] = [
        "Yellow": "Amarillo",
        "Green": "Verde",
        "Blue": "Azul",
        "Pink": "Rosa",
        "Replace all": "Reemplazar todo",
        "Replace all…": "Reemplazar todo…",
        "Find": "Buscar",
        "Replace with": "Reemplazar por",
        "Match case": "Coincidir mayúsculas y minúsculas",
        "%d line is left as it is: replacing would make it empty or too long.": "%d línea se deja como está: al reemplazar quedaría vacía o demasiado larga.",
        "%d lines are left as they are: replacing would make them empty or too long.": "%d líneas se dejan como están: al reemplazar quedarían vacías o demasiado largas.",
        "Replacing removes the translations of the changed lines. To translate them again, use “%@”.": "Al reemplazar se eliminan las traducciones de las líneas cambiadas. Para traducirlas de nuevo, usa “%@”.",
        "Replace": "Reemplazar",
        "%1$@ in %2$@": "%1$@ en %2$@",
        "%d place": "%d lugar",
        "%d places": "%d lugares",
        "%d line": "%d línea",
        "%d lines": "%d líneas",
        "Replaced %1$@ in %2$@.": "Reemplazo hecho: %1$@ en %2$@.",
        "Undo the last replace": "Deshacer el último reemplazo",
        "Show only highlighted lines": "Mostrar solo las líneas resaltadas",
        "Edit tools": "Herramientas de edición",
        "Replace all, and show only highlighted lines": "Reemplazar todo y mostrar solo las líneas resaltadas",
        "No highlighted lines. Right-click a line and choose “Highlight” to mark it.": "No hay líneas resaltadas. Haz clic con el botón derecho en una línea y elige “Resaltar” para marcarla.",
        "Highlighted: %@": "Resaltada: %@",
        "Highlight": "Resaltar",
        "Remove highlight": "Quitar resaltado",
        "Highlights (.md)": "Resaltados (.md)",
    ]
}
