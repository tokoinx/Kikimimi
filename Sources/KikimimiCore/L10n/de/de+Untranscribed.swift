// ドイツ語 の表のうち、話し声が在るのに文字にならなかった所の知らせ (結果の画面の上の帯) (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let deUntranscribed: [String: String] = [
        "Speech was found in %d place, but no text was written there.": "An %d Stelle wurde Sprache erkannt, aber dort wurde kein Text geschrieben.",
        "Speech was found in %d places, but no text was written there.": "An %d Stellen wurde Sprache erkannt, aber dort wurde kein Text geschrieben.",
        "About %d seconds of speech in total. Choose a time in “Go to a time” to jump there and listen. The result was not changed.": "Insgesamt etwa %d Sekunden Sprache. Wählen Sie unter „Zu einer Zeit springen“ eine Zeit, um dorthin zu springen und zuzuhören. Das Ergebnis wurde nicht geändert.",
        "If Japanese and English are mixed, transcribing again with “Japanese + English” may write these parts.": "Wenn Japanisch und Englisch gemischt sind, kann erneutes Transkribieren mit „Japanisch + Englisch“ diese Teile schreiben.",
        "Go to a time": "Zu einer Zeit springen",
        "%1$@ (about %2$d seconds)": "%1$@ (etwa %2$d Sekunden)",
        "…and %d more": "…und %d weitere",
    ]
}
