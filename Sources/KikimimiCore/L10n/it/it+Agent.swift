// イタリア語 の表のうち、チャットが頼んだ設定をすぐ変える (agent): すぐ変えるのスイッチ・札の「元に戻した」・チャットの窓の説明 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let itAgent: [String: String] = [
        "After reading pages, changes are confirmed first.": "Dopo aver letto delle pagine, le modifiche vengono prima confermate.",
        "Apply requested settings right away": "Applica subito le impostazioni richieste",
        "Ask about Kikimimi, or ask it to change a setting. When you ask, settings change right away. You can undo with “Undo”.": "Fai domande su Kikimimi o chiedi di cambiare un’impostazione. Quando lo chiedi, l’impostazione cambia subito. Puoi tornare indietro con “Annulla”.",
        "The LLM runs on this Mac. When you ask, settings change right away. You can undo with “Undo”.": "L’LLM funziona su questo Mac. Quando lo chiedi, l’impostazione cambia subito. Puoi tornare indietro con “Annulla”.",
        "Undone": "Annullato",
    ]
}
