// ドイツ語 の表のうち、結果ごとの訳す先: 結果の画面の「訳す先」のメニュー・翻訳のボタンと理由・設定の注記 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let deTarget: [String: String] = [
        "Change the usual language to translate into…": "Übliche Zielsprache ändern…",
        "Choose the language to translate this result into. The usual language is set in Settings.": "Wählen Sie die Sprache, in die dieses Ergebnis übersetzt wird. Die übliche Sprache legen Sie in den Einstellungen fest.",
        "Everything is already translated into %@.": "Alles ist bereits in %@ übersetzt.",
        "This result is already in %@. Choose another language to translate it.": "Dieses Ergebnis ist bereits auf %@. Wählen Sie eine andere Sprache, um es zu übersetzen.",
        "Translate into: %@": "Übersetzen in: %@",
        "Translate the rest to %@": "Rest in %@ übersetzen",
        "Wait until the audit or translation finishes.": "Warte, bis die Prüfung oder Übersetzung fertig ist.",
        "When the download finishes, the file goes into this folder.": "Nach dem Laden kommt die Datei in diesen Ordner.",
        "You can choose the language for each result with “Translate into” on the result screen.": "Die Sprache für jedes Ergebnis wählst du im Ergebnis mit „Übersetzen in“.",
        "You cannot change the language to translate into during audit or translation. Wait until it finishes.": "Während einer Prüfung oder Übersetzung kann die Zielsprache nicht geändert werden. Warte, bis sie fertig ist.",
    ]
}
