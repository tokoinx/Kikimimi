// ドイツ語 の表のうち、チャットの声でのやりとり: 入力の欄のマイクのボタン・帯・知らせの文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let deVoice: [String: String] = [
        "Listening…": "Höre zu…",
        "Nothing was said, so talking by voice was turned off.": "Es wurde nichts gesagt, daher wurde das Sprechen ausgeschaltet.",
        "Reading the answer aloud…": "Antwort wird vorgelesen…",
        "Stop reading": "Vorlesen stoppen",
        "Stop talking": "Sprechen beenden",
        "Talk by voice": "Per Stimme sprechen",
        "Talking by voice is not available now.": "Sprechen ist gerade nicht verfügbar.",
        "Talking by voice is not available while a transcription is running.": "Sprechen ist während einer Transkription nicht verfügbar.",
        "Talking by voice is not available while an answer is being written.": "Sprechen ist nicht verfügbar, während eine Antwort geschrieben wird.",
        "Talking by voice is not available while recording.": "Sprechen ist während einer Aufnahme nicht verfügbar.",
        "To talk by voice, download a transcription model in Settings.": "Um per Stimme zu sprechen, lade in den Einstellungen ein Transkriptionsmodell.",
        "To talk by voice, download an LLM in Settings.": "Um per Stimme zu sprechen, lade in den Einstellungen ein LLM.",
        "Turning your voice into text…": "Deine Stimme wird in Text umgewandelt…",
        "What you said could not be caught, so talking by voice was turned off.": "Das Gesagte wurde nicht verstanden, daher wurde das Sprechen ausgeschaltet.",
        "What you said could not be caught. Please say it again.": "Das Gesagte wurde nicht verstanden. Bitte sag es noch einmal.",
    ]
}
