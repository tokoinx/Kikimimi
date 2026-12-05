// スペイン語 の表のうち、チャットの声でのやりとり: 入力の欄のマイクのボタン・帯・知らせの文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let esVoice: [String: String] = [
        "Listening…": "Escuchando…",
        "Nothing was said, so talking by voice was turned off.": "No se dijo nada, así que se desactivó la conversación por voz.",
        "Reading the answer aloud…": "Leyendo la respuesta en voz alta…",
        "Stop reading": "Dejar de leer",
        "Stop talking": "Dejar de hablar",
        "Talk by voice": "Hablar por voz",
        "Talking by voice is not available now.": "La conversación por voz no está disponible ahora.",
        "Talking by voice is not available while a transcription is running.": "La conversación por voz no está disponible mientras se transcribe.",
        "Talking by voice is not available while an answer is being written.": "La conversación por voz no está disponible mientras se escribe una respuesta.",
        "Talking by voice is not available while recording.": "La conversación por voz no está disponible mientras se graba.",
        "To talk by voice, download a transcription model in Settings.": "Para hablar por voz, descarga un modelo de transcripción en Ajustes.",
        "To talk by voice, download an LLM in Settings.": "Para hablar por voz, descarga un LLM en Ajustes.",
        "Turning your voice into text…": "Convirtiendo tu voz en texto…",
        "What you said could not be caught, so talking by voice was turned off.": "No se entendió lo que dijiste, así que se desactivó la conversación por voz.",
        "What you said could not be caught. Please say it again.": "No se entendió lo que dijiste. Dilo otra vez.",
    ]
}
