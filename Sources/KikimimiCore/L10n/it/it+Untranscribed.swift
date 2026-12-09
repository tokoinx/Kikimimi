// イタリア語 の表のうち、話し声が在るのに文字にならなかった所の知らせ (結果の画面の上の帯) (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let itUntranscribed: [String: String] = [
        "Speech was found in %d place, but no text was written there.": "È stato rilevato parlato in %d punto, ma lì non è stato scritto testo.",
        "Speech was found in %d places, but no text was written there.": "È stato rilevato parlato in %d punti, ma lì non è stato scritto testo.",
        "About %d seconds of speech in total. Choose a time in “Go to a time” to jump there and listen. The result was not changed.": "Circa %d secondi di parlato in totale. Scegli un momento in “Vai a un momento” per saltare lì e ascoltare. Il risultato non è stato modificato.",
        "If Japanese and English are mixed, transcribing again with “Japanese + English” may write these parts.": "Se giapponese e inglese sono mescolati, trascrivere di nuovo con “Giapponese + Inglese” potrebbe scrivere queste parti.",
        "Go to a time": "Vai a un momento",
        "%1$@ (about %2$d seconds)": "%1$@ (circa %2$d secondi)",
        "…and %d more": "…e altri %d",
    ]
}
