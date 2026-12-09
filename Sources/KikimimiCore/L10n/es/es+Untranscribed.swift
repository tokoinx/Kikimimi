// スペイン語 の表のうち、話し声が在るのに文字にならなかった所の知らせ (結果の画面の上の帯) (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let esUntranscribed: [String: String] = [
        "Speech was found in %d place, but no text was written there.": "Se detectó voz en %d lugar, pero no se escribió texto allí.",
        "Speech was found in %d places, but no text was written there.": "Se detectó voz en %d lugares, pero no se escribió texto allí.",
        "About %d seconds of speech in total. Choose a time in “Go to a time” to jump there and listen. The result was not changed.": "Unos %d segundos de voz en total. Elige un momento en “Ir a un momento” para saltar allí y escuchar. El resultado no se cambió.",
        "If Japanese and English are mixed, transcribing again with “Japanese + English” may write these parts.": "Si se mezclan japonés e inglés, transcribir de nuevo con “Japonés + inglés” puede escribir estas partes.",
        "Go to a time": "Ir a un momento",
        "%1$@ (about %2$d seconds)": "%1$@ (unos %2$d segundos)",
        "…and %d more": "…y %d más",
    ]
}
