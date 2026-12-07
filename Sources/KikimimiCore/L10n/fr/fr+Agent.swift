// フランス語 の表のうち、チャットが頼んだ設定をすぐ変える (agent): すぐ変えるのスイッチ・札の「元に戻した」・チャットの窓の説明 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let frAgent: [String: String] = [
        "After reading pages, changes are confirmed first.": "Après la lecture de pages, les changements sont d’abord confirmés.",
        "Apply requested settings right away": "Appliquer tout de suite les réglages demandés",
        "Ask about Kikimimi, or ask it to change a setting. When you ask, settings change right away. You can undo with “Undo”.": "Posez une question sur Kikimimi ou demandez-lui de modifier un réglage. Quand vous le demandez, le réglage change tout de suite. Vous pouvez revenir en arrière avec « Annuler ».",
        "The LLM runs on this Mac. When you ask, settings change right away. You can undo with “Undo”.": "Le LLM fonctionne sur ce Mac. Quand vous le demandez, le réglage change tout de suite. Vous pouvez revenir en arrière avec « Annuler ».",
        "Undone": "Annulé",
    ]
}
