// ポルトガル語 の表のうち、チャットが頼んだ設定をすぐ変える (agent): すぐ変えるのスイッチ・札の「元に戻した」・チャットの窓の説明 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ptAgent: [String: String] = [
        "After reading pages, changes are confirmed first.": "Depois de ler páginas, as mudanças são confirmadas primeiro.",
        "Apply requested settings right away": "Aplicar na hora os ajustes pedidos",
        "Ask about Kikimimi, or ask it to change a setting. When you ask, settings change right away. You can undo with “Undo”.": "Pergunte sobre o Kikimimi ou peça para mudar um ajuste. Quando você pede, o ajuste muda na hora. Você pode voltar atrás com “Desfazer”.",
        "The LLM runs on this Mac. When you ask, settings change right away. You can undo with “Undo”.": "O LLM roda neste Mac. Quando você pede, o ajuste muda na hora. Você pode voltar atrás com “Desfazer”.",
        "Undone": "Desfeito",
    ]
}
