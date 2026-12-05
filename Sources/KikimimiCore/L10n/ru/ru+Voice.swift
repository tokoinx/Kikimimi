// ロシア語 の表のうち、チャットの声でのやりとり: 入力の欄のマイクのボタン・帯・知らせの文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ruVoice: [String: String] = [
        "Listening…": "Слушаю…",
        "Nothing was said, so talking by voice was turned off.": "Ничего не было сказано, поэтому голосовой разговор выключен.",
        "Reading the answer aloud…": "Ответ читается вслух…",
        "Stop reading": "Остановить чтение",
        "Stop talking": "Закончить разговор",
        "Talk by voice": "Говорить голосом",
        "Talking by voice is not available now.": "Голосовой разговор сейчас недоступен.",
        "Talking by voice is not available while a transcription is running.": "Голосовой разговор недоступен во время транскрипции.",
        "Talking by voice is not available while an answer is being written.": "Голосовой разговор недоступен, пока пишется ответ.",
        "Talking by voice is not available while recording.": "Голосовой разговор недоступен во время записи.",
        "To talk by voice, download a transcription model in Settings.": "Чтобы говорить голосом, загрузите модель транскрипции в Настройках.",
        "To talk by voice, download an LLM in Settings.": "Чтобы говорить голосом, загрузите LLM в Настройках.",
        "Turning your voice into text…": "Голос превращается в текст…",
        "What you said could not be caught, so talking by voice was turned off.": "Сказанное не удалось разобрать, поэтому голосовой разговор выключен.",
        "What you said could not be caught. Please say it again.": "Сказанное не удалось разобрать. Скажите ещё раз.",
    ]
}
