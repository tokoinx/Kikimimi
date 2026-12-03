// フランス語 の表のうち、すべて置き換える・行の色の印 (ハイライト)・ハイライトの書き出し (ReplaceSheet・EditToolsMenu・行の右クリック・LineMark) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let frEditTools: [String: String] = [
        "Yellow": "Jaune",
        "Green": "Vert",
        "Blue": "Bleu",
        "Pink": "Rose",
        "Replace all": "Tout remplacer",
        "Replace all…": "Tout remplacer…",
        "Find": "Rechercher",
        "Replace with": "Remplacer par",
        "Match case": "Respecter la casse",
        "%d line is left as it is: replacing would make it empty or too long.": "%d ligne reste inchangée : le remplacement la rendrait vide ou trop longue.",
        "%d lines are left as they are: replacing would make them empty or too long.": "%d lignes restent inchangées : le remplacement les rendrait vides ou trop longues.",
        "Replacing removes the translations of the changed lines. To translate them again, use “%@”.": "Le remplacement supprime les traductions des lignes modifiées. Pour les traduire à nouveau, utilisez « %@ ».",
        "Replace": "Remplacer",
        "%1$@ in %2$@": "%1$@ dans %2$@",
        "%d place": "%d occurrence",
        "%d places": "%d occurrences",
        "%d line": "%d ligne",
        "%d lines": "%d lignes",
        "Replaced %1$@ in %2$@.": "Remplacement effectué : %1$@ dans %2$@.",
        "Undo the last replace": "Annuler le dernier remplacement",
        "Show only highlighted lines": "Afficher uniquement les lignes surlignées",
        "Edit tools": "Outils de modification",
        "Replace all, and show only highlighted lines": "Tout remplacer et afficher uniquement les lignes surlignées",
        "No highlighted lines. Right-click a line and choose “Highlight” to mark it.": "Aucune ligne surlignée. Cliquez sur une ligne avec le bouton droit et choisissez « Surligner » pour la marquer.",
        "Highlighted: %@": "Surlignée : %@",
        "Highlight": "Surligner",
        "Remove highlight": "Retirer le surlignage",
        "Highlights (.md)": "Surlignages (.md)",
    ]
}
