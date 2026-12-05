// ロシア語 の表のうち、結果ごとの訳す先: 結果の画面の「訳す先」のメニュー・翻訳のボタンと理由・設定の注記 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ruTarget: [String: String] = [
        "Change the usual language to translate into…": "Изменить обычный язык перевода…",
        "Choose the language to translate this result into. The usual language is set in Settings.": "Выберите язык, на который переводить этот результат. Обычный язык задаётся в Настройках.",
        "Everything is already translated into %@.": "Всё уже переведено. Язык: %@.",
        "This result is already in %@. Choose another language to translate it.": "Этот результат уже на языке «%@». Выберите другой язык, чтобы перевести его.",
        "Translate into: %@": "Перевести на: %@",
        "Translate the rest to %@": "Перевести остальное. Язык: %@",
        "Wait until the audit or translation finishes.": "Дождитесь окончания проверки или перевода.",
        "When the download finishes, the file goes into this folder.": "Когда загрузка закончится, файл попадёт в эту папку.",
        "You can choose the language for each result with “Translate into” on the result screen.": "Язык для каждого результата можно выбрать в пункте «Перевести на» на экране результата.",
        "You cannot change the language to translate into during audit or translation. Wait until it finishes.": "Во время проверки или перевода нельзя изменить язык перевода. Дождитесь окончания.",
    ]
}
