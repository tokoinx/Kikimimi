// イタリア語 の表のうち、結果ごとの訳す先: 結果の画面の「訳す先」のメニュー・翻訳のボタンと理由・設定の注記 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let itTarget: [String: String] = [
        "Change the usual language to translate into…": "Cambia la lingua di traduzione abituale…",
        "Choose the language to translate this result into. The usual language is set in Settings.": "Scegli la lingua in cui tradurre questo risultato. La lingua abituale si imposta nelle Impostazioni.",
        "Everything is already translated into %@.": "È già tutto tradotto in %@.",
        "This result is already in %@. Choose another language to translate it.": "Questo risultato è già in %@. Scegli un’altra lingua per tradurlo.",
        "Translate into: %@": "Traduci in: %@",
        "Translate the rest to %@": "Traduci il resto in %@",
        "Wait until the audit or translation finishes.": "Attendi la fine della revisione o della traduzione.",
        "When the download finishes, the file goes into this folder.": "Al termine del download, il file viene messo in questa cartella.",
        "You can choose the language for each result with “Translate into” on the result screen.": "Puoi scegliere la lingua di ogni risultato con “Traduci in” nella schermata del risultato.",
        "You cannot change the language to translate into during audit or translation. Wait until it finishes.": "Non puoi cambiare la lingua di traduzione durante una revisione o una traduzione. Attendi la fine.",
    ]
}
