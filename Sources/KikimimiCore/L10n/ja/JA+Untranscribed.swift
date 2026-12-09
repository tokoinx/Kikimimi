// 日本語の表: 話し声が在るのに文字にならなかった所の知らせ (結果の画面の上の帯)。鍵 = 英語、値 = 日本語。
extension JA {
    static let untranscribed: [String: String] = [
        "Speech was found in %d place, but no text was written there.": "話し声があるのに、文字にならなかった所が %d か所あります。",
        "Speech was found in %d places, but no text was written there.": "話し声があるのに、文字にならなかった所が %d か所あります。",
        "About %d seconds of speech in total. Choose a time in “Go to a time” to jump there and listen. The result was not changed.": "合わせて約 %d 秒の話し声です。「その時刻へ」で時刻を選ぶと、そこへ移って聞けます。結果は変えていません。",
        "If Japanese and English are mixed, transcribing again with “Japanese + English” may write these parts.": "日本語と英語が混ざっている時は、「日本語＋英語」でやり直すと、文字になることがあります。",
        "Go to a time": "その時刻へ",
        "%1$@ (about %2$d seconds)": "%1$@ (約 %2$d 秒)",
        "…and %d more": "ほか %d か所",
    ]
}
