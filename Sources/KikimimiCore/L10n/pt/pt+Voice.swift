// ポルトガル語 の表のうち、チャットの声でのやりとり: 入力の欄のマイクのボタン・帯・知らせの文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ptVoice: [String: String] = [
        "Listening…": "Ouvindo…",
        "Nothing was said, so talking by voice was turned off.": "Nada foi dito, então a conversa por voz foi desativada.",
        "Reading the answer aloud…": "Lendo a resposta em voz alta…",
        "Stop reading": "Parar de ler",
        "Stop talking": "Parar de falar",
        "Talk by voice": "Falar por voz",
        "Talking by voice is not available now.": "A conversa por voz não está disponível agora.",
        "Talking by voice is not available while a transcription is running.": "A conversa por voz não está disponível durante uma transcrição.",
        "Talking by voice is not available while an answer is being written.": "A conversa por voz não está disponível enquanto uma resposta é escrita.",
        "Talking by voice is not available while recording.": "A conversa por voz não está disponível durante a gravação.",
        "To talk by voice, download a transcription model in Settings.": "Para falar por voz, baixe um modelo de transcrição em Ajustes.",
        "To talk by voice, download an LLM in Settings.": "Para falar por voz, baixe um LLM em Ajustes.",
        "Turning your voice into text…": "Convertendo sua voz em texto…",
        "What you said could not be caught, so talking by voice was turned off.": "Não foi possível entender o que você disse, então a conversa por voz foi desativada.",
        "What you said could not be caught. Please say it again.": "Não foi possível entender o que você disse. Diga de novo, por favor.",
    ]
}
