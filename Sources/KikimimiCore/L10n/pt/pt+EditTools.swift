// ポルトガル語 の表のうち、すべて置き換える・行の色の印 (ハイライト)・ハイライトの書き出し (ReplaceSheet・EditToolsMenu・行の右クリック・LineMark) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ptEditTools: [String: String] = [
        "Yellow": "Amarelo",
        "Green": "Verde",
        "Blue": "Azul",
        "Pink": "Rosa",
        "Replace all": "Substituir tudo",
        "Replace all…": "Substituir tudo…",
        "Find": "Buscar",
        "Replace with": "Substituir por",
        "Match case": "Diferenciar maiúsculas e minúsculas",
        "%d line is left as it is: replacing would make it empty or too long.": "%d linha fica como está: a substituição a deixaria vazia ou longa demais.",
        "%d lines are left as they are: replacing would make them empty or too long.": "%d linhas ficam como estão: a substituição as deixaria vazias ou longas demais.",
        "Replacing removes the translations of the changed lines. To translate them again, use “%@”.": "Substituir remove as traduções das linhas alteradas. Para traduzi-las novamente, use “%@”.",
        "Replace": "Substituir",
        "%1$@ in %2$@": "%1$@ em %2$@",
        "%d place": "%d ocorrência",
        "%d places": "%d ocorrências",
        "%d line": "%d linha",
        "%d lines": "%d linhas",
        "Replaced %1$@ in %2$@.": "Substituição feita: %1$@ em %2$@.",
        "Undo the last replace": "Desfazer a última substituição",
        "Show only highlighted lines": "Mostrar apenas as linhas destacadas",
        "Edit tools": "Ferramentas de edição",
        "Replace all, and show only highlighted lines": "Substituir tudo e mostrar apenas as linhas destacadas",
        "No highlighted lines. Right-click a line and choose “Highlight” to mark it.": "Não há linhas destacadas. Clique com o botão direito em uma linha e escolha “Destacar” para marcá-la.",
        "Highlighted: %@": "Destacada: %@",
        "Highlight": "Destacar",
        "Remove highlight": "Remover destaque",
        "Highlights (.md)": "Destaques (.md)",
    ]
}
