// 中国語 の表のうち、結果ごとの訳す先: 結果の画面の「訳す先」のメニュー・翻訳のボタンと理由・設定の注記 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let zhTarget: [String: String] = [
        "Change the usual language to translate into…": "更改默认翻译语言…",
        "Choose the language to translate this result into. The usual language is set in Settings.": "选择此结果要翻译成的语言。默认语言在设置中设定。",
        "Everything is already translated into %@.": "已全部翻译成%@。",
        "This result is already in %@. Choose another language to translate it.": "此结果已经是%@，没有需要翻译的内容。更改翻译目标语言即可翻译。",
        "Translate into: %@": "翻译成：%@",
        "Translate the rest to %@": "将其余部分翻译成%@",
        "Wait until the audit or translation finishes.": "请等待审核或翻译完成。",
        "When the download finishes, the file goes into this folder.": "下载完成后，文件会放入此文件夹。",
        "You can choose the language for each result with “Translate into” on the result screen.": "可以在结果界面的“翻译成”中为每个结果选择翻译语言。",
        "You cannot change the language to translate into during audit or translation. Wait until it finishes.": "审核或翻译进行中，无法更改翻译语言。请等待完成。",
    ]
}
