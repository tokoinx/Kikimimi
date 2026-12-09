// フランス語 の表のうち、話し声が在るのに文字にならなかった所の知らせ (結果の画面の上の帯) (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let frUntranscribed: [String: String] = [
        "Speech was found in %d place, but no text was written there.": "De la parole a été détectée à %d endroit, mais aucun texte n’y a été écrit.",
        "Speech was found in %d places, but no text was written there.": "De la parole a été détectée à %d endroits, mais aucun texte n’y a été écrit.",
        "About %d seconds of speech in total. Choose a time in “Go to a time” to jump there and listen. The result was not changed.": "Environ %d secondes de parole au total. Choisissez un moment dans « Aller à un moment » pour y aller et écouter. Le résultat n’a pas été modifié.",
        "If Japanese and English are mixed, transcribing again with “Japanese + English” may write these parts.": "Si le japonais et l’anglais sont mélangés, transcrire à nouveau avec « Japonais + anglais » peut écrire ces parties.",
        "Go to a time": "Aller à un moment",
        "%1$@ (about %2$d seconds)": "%1$@ (environ %2$d secondes)",
        "…and %d more": "…et %d de plus",
    ]
}
