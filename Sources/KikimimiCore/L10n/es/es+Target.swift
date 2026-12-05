// スペイン語 の表のうち、結果ごとの訳す先: 結果の画面の「訳す先」のメニュー・翻訳のボタンと理由・設定の注記 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let esTarget: [String: String] = [
        "Change the usual language to translate into…": "Cambiar el idioma de traducción habitual…",
        "Choose the language to translate this result into. The usual language is set in Settings.": "Elige el idioma al que traducir este resultado. El idioma habitual se define en Ajustes.",
        "Everything is already translated into %@.": "Todo ya está traducido a %@.",
        "This result is already in %@. Choose another language to translate it.": "Este resultado ya está en %@. Elige otro idioma para traducirlo.",
        "Translate into: %@": "Traducir a: %@",
        "Translate the rest to %@": "Traducir el resto a %@",
        "Wait until the audit or translation finishes.": "Espera a que termine la revisión o la traducción.",
        "When the download finishes, the file goes into this folder.": "Cuando termine la descarga, el archivo se guardará en esta carpeta.",
        "You can choose the language for each result with “Translate into” on the result screen.": "Puedes elegir el idioma de cada resultado con “Traducir a” en la pantalla del resultado.",
        "You cannot change the language to translate into during audit or translation. Wait until it finishes.": "No puedes cambiar el idioma de traducción durante una revisión o traducción. Espera a que termine.",
    ]
}
