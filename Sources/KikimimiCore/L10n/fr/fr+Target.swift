// フランス語 の表のうち、結果ごとの訳す先: 結果の画面の「訳す先」のメニュー・翻訳のボタンと理由・設定の注記 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let frTarget: [String: String] = [
        "Change the usual language to translate into…": "Modifier la langue de traduction habituelle…",
        "Choose the language to translate this result into. The usual language is set in Settings.": "Choisissez la langue dans laquelle traduire ce résultat. La langue habituelle se règle dans Réglages.",
        "Everything is already translated into %@.": "Tout est déjà traduit en %@.",
        "This result is already in %@. Choose another language to translate it.": "Ce résultat est déjà en %@. Choisissez une autre langue pour le traduire.",
        "Translate into: %@": "Traduire en : %@",
        "Translate the rest to %@": "Traduire le reste en %@",
        "Wait until the audit or translation finishes.": "Attendez la fin de la révision ou de la traduction.",
        "When the download finishes, the file goes into this folder.": "Une fois le téléchargement terminé, le fichier est placé dans ce dossier.",
        "You can choose the language for each result with “Translate into” on the result screen.": "Vous pouvez choisir la langue de chaque résultat avec « Traduire en » sur l’écran du résultat.",
        "You cannot change the language to translate into during audit or translation. Wait until it finishes.": "Impossible de changer la langue de traduction pendant une révision ou une traduction. Attendez la fin.",
    ]
}
