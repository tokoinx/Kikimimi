// ドイツ語 の表のうち、チャットが頼んだ設定をすぐ変える (agent): すぐ変えるのスイッチ・札の「元に戻した」・チャットの窓の説明 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let deAgent: [String: String] = [
        "After reading pages, changes are confirmed first.": "Nach dem Lesen von Seiten werden Änderungen zuerst bestätigt.",
        "Apply requested settings right away": "Gewünschte Einstellungen sofort anwenden",
        "Ask about Kikimimi, or ask it to change a setting. When you ask, settings change right away. You can undo with “Undo”.": "Fragen Sie nach Kikimimi oder bitten Sie darum, eine Einstellung zu ändern. Wenn Sie darum bitten, ändert sie sich sofort. Mit „Rückgängig“ machen Sie es rückgängig.",
        "The LLM runs on this Mac. When you ask, settings change right away. You can undo with “Undo”.": "Das LLM läuft auf diesem Mac. Wenn Sie darum bitten, ändert sich die Einstellung sofort. Mit „Rückgängig“ machen Sie es rückgängig.",
        "Undone": "Rückgängig gemacht",
    ]
}
