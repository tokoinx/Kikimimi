// 中国語 (簡体字) の表のうち、話し声が在るのに文字にならなかった所の知らせ (結果の画面の上の帯) (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let zhUntranscribed: [String: String] = [
        "Speech was found in %d place, but no text was written there.": "在 %d 处发现了语音，但那里没有转写出文字。",
        "Speech was found in %d places, but no text was written there.": "在 %d 处发现了语音，但那里没有转写出文字。",
        "About %d seconds of speech in total. Choose a time in “Go to a time” to jump there and listen. The result was not changed.": "语音合计约 %d 秒。在“跳到时间”中选择一个时间，即可跳到那里收听。结果没有更改。",
        "If Japanese and English are mixed, transcribing again with “Japanese + English” may write these parts.": "如果日语和英语混在一起，用“日语 + 英语”重新转写，可能会写出这些部分。",
        "Go to a time": "跳到时间",
        "%1$@ (about %2$d seconds)": "%1$@（约 %2$d 秒）",
        "…and %d more": "……另有 %d 处",
    ]
}
