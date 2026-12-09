// ポルトガル語 (ブラジル) の表のうち、話し声が在るのに文字にならなかった所の知らせ (結果の画面の上の帯) (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ptUntranscribed: [String: String] = [
        "Speech was found in %d place, but no text was written there.": "Foi detectada fala em %d ponto, mas nenhum texto foi escrito ali.",
        "Speech was found in %d places, but no text was written there.": "Foi detectada fala em %d pontos, mas nenhum texto foi escrito ali.",
        "About %d seconds of speech in total. Choose a time in “Go to a time” to jump there and listen. The result was not changed.": "Cerca de %d segundos de fala no total. Escolha um momento em “Ir para um momento” para ir até lá e ouvir. O resultado não foi alterado.",
        "If Japanese and English are mixed, transcribing again with “Japanese + English” may write these parts.": "Se japonês e inglês estiverem misturados, transcrever novamente com “Japonês + inglês” pode escrever essas partes.",
        "Go to a time": "Ir para um momento",
        "%1$@ (about %2$d seconds)": "%1$@ (cerca de %2$d segundos)",
        "…and %d more": "…e mais %d",
    ]
}
