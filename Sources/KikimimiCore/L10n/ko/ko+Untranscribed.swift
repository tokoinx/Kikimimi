// 韓国語 の表のうち、話し声が在るのに文字にならなかった所の知らせ (結果の画面の上の帯) (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let koUntranscribed: [String: String] = [
        "Speech was found in %d place, but no text was written there.": "음성이 %d곳에서 발견되었지만, 그곳에는 문자가 없습니다.",
        "Speech was found in %d places, but no text was written there.": "음성이 %d곳에서 발견되었지만, 그곳에는 문자가 없습니다.",
        "About %d seconds of speech in total. Choose a time in “Go to a time” to jump there and listen. The result was not changed.": "음성은 모두 약 %d초입니다. “시간으로 이동”에서 시간을 고르면 그곳으로 이동해 들을 수 있습니다. 결과는 바꾸지 않았습니다.",
        "If Japanese and English are mixed, transcribing again with “Japanese + English” may write these parts.": "일본어와 영어가 섞여 있으면, “일본어 + 영어”로 다시 문자 변환하면 이 부분이 문자로 나올 수 있습니다.",
        "Go to a time": "시간으로 이동",
        "%1$@ (about %2$d seconds)": "%1$@ (약 %2$d초)",
        "…and %d more": "…외 %d곳",
    ]
}
