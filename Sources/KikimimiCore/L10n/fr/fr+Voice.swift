// フランス語 の表のうち、チャットの声でのやりとり: 入力の欄のマイクのボタン・帯・知らせの文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let frVoice: [String: String] = [
        "Listening…": "Écoute…",
        "Nothing was said, so talking by voice was turned off.": "Rien n’a été dit, la conversation vocale a donc été désactivée.",
        "Reading the answer aloud…": "Lecture de la réponse à voix haute…",
        "Stop reading": "Arrêter la lecture",
        "Stop talking": "Arrêter de parler",
        "Talk by voice": "Parler à voix haute",
        "Talking by voice is not available now.": "La conversation vocale n’est pas disponible pour le moment.",
        "Talking by voice is not available while a transcription is running.": "La conversation vocale n’est pas disponible pendant une transcription.",
        "Talking by voice is not available while an answer is being written.": "La conversation vocale n’est pas disponible pendant l’écriture d’une réponse.",
        "Talking by voice is not available while recording.": "La conversation vocale n’est pas disponible pendant l’enregistrement.",
        "To talk by voice, download a transcription model in Settings.": "Pour parler à voix haute, téléchargez un modèle de transcription dans Réglages.",
        "To talk by voice, download an LLM in Settings.": "Pour parler à voix haute, téléchargez un LLM dans Réglages.",
        "Turning your voice into text…": "Conversion de votre voix en texte…",
        "What you said could not be caught, so talking by voice was turned off.": "Vos paroles n’ont pas pu être comprises, la conversation vocale a donc été désactivée.",
        "What you said could not be caught. Please say it again.": "Vos paroles n’ont pas pu être comprises. Répétez, s’il vous plaît.",
    ]
}
