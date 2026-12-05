// イタリア語 の表のうち、チャットの声でのやりとり: 入力の欄のマイクのボタン・帯・知らせの文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let itVoice: [String: String] = [
        "Listening…": "In ascolto…",
        "Nothing was said, so talking by voice was turned off.": "Non è stato detto nulla, quindi la conversazione a voce è stata disattivata.",
        "Reading the answer aloud…": "Lettura ad alta voce della risposta…",
        "Stop reading": "Interrompi lettura",
        "Stop talking": "Smetti di parlare",
        "Talk by voice": "Parla a voce",
        "Talking by voice is not available now.": "La conversazione a voce non è disponibile ora.",
        "Talking by voice is not available while a transcription is running.": "La conversazione a voce non è disponibile durante una trascrizione.",
        "Talking by voice is not available while an answer is being written.": "La conversazione a voce non è disponibile mentre si scrive una risposta.",
        "Talking by voice is not available while recording.": "La conversazione a voce non è disponibile durante la registrazione.",
        "To talk by voice, download a transcription model in Settings.": "Per parlare a voce, scarica un modello di trascrizione nelle Impostazioni.",
        "To talk by voice, download an LLM in Settings.": "Per parlare a voce, scarica un LLM nelle Impostazioni.",
        "Turning your voice into text…": "Conversione della voce in testo…",
        "What you said could not be caught, so talking by voice was turned off.": "Non è stato possibile capire ciò che hai detto, quindi la conversazione a voce è stata disattivata.",
        "What you said could not be caught. Please say it again.": "Non è stato possibile capire ciò che hai detto. Ripetilo, per favore.",
    ]
}
