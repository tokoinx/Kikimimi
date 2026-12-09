// ロシア語 の表のうち、話し声が在るのに文字にならなかった所の知らせ (結果の画面の上の帯) (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ruUntranscribed: [String: String] = [
        "Speech was found in %d place, but no text was written there.": "Найдена речь, но текст там не записан. Мест: %d.",
        "Speech was found in %d places, but no text was written there.": "Найдена речь, но текст там не записан. Мест: %d.",
        "About %d seconds of speech in total. Choose a time in “Go to a time” to jump there and listen. The result was not changed.": "Всего речи: около %d с. Выберите время в «Перейти ко времени», чтобы перейти туда и прослушать. Результат не изменён.",
        "If Japanese and English are mixed, transcribing again with “Japanese + English” may write these parts.": "Если японский и английский смешаны, повторная расшифровка как «японский + английский» может записать эти части.",
        "Go to a time": "Перейти ко времени",
        "%1$@ (about %2$d seconds)": "%1$@ (около %2$d с)",
        "…and %d more": "…и ещё: %d",
    ]
}
