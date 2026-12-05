// 韓国語 の表のうち、チャットの声でのやりとり: 入力の欄のマイクのボタン・帯・知らせの文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let koVoice: [String: String] = [
        "Listening…": "듣는 중…",
        "Nothing was said, so talking by voice was turned off.": "아무 말도 들리지 않아 음성 대화를 껐습니다.",
        "Reading the answer aloud…": "답변을 읽어 주는 중…",
        "Stop reading": "읽기 중지",
        "Stop talking": "음성 대화 끝내기",
        "Talk by voice": "음성으로 말하기",
        "Talking by voice is not available now.": "지금은 음성 대화를 사용할 수 없습니다.",
        "Talking by voice is not available while a transcription is running.": "받아쓰기 중에는 음성 대화를 사용할 수 없습니다.",
        "Talking by voice is not available while an answer is being written.": "답변을 작성하는 동안에는 음성 대화를 사용할 수 없습니다.",
        "Talking by voice is not available while recording.": "녹음 중에는 음성 대화를 사용할 수 없습니다.",
        "To talk by voice, download a transcription model in Settings.": "음성 대화를 사용하려면 설정에서 받아쓰기 모델을 다운로드하세요.",
        "To talk by voice, download an LLM in Settings.": "음성 대화를 사용하려면 설정에서 LLM을 다운로드하세요.",
        "Turning your voice into text…": "음성을 텍스트로 바꾸는 중…",
        "What you said could not be caught, so talking by voice was turned off.": "알아듣지 못해 음성 대화를 껐습니다.",
        "What you said could not be caught. Please say it again.": "알아듣지 못했습니다. 다시 말해 주세요.",
    ]
}
