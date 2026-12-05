// 中国語 の表のうち、チャットの声でのやりとり: 入力の欄のマイクのボタン・帯・知らせの文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let zhVoice: [String: String] = [
        "Listening…": "正在聆听…",
        "Nothing was said, so talking by voice was turned off.": "没有听到说话，已关闭语音对话。",
        "Reading the answer aloud…": "正在朗读回答…",
        "Stop reading": "停止朗读",
        "Stop talking": "停止语音对话",
        "Talk by voice": "用语音说话",
        "Talking by voice is not available now.": "现在无法使用语音对话。",
        "Talking by voice is not available while a transcription is running.": "转写进行中，无法使用语音对话。",
        "Talking by voice is not available while an answer is being written.": "正在写回答，无法使用语音对话。",
        "Talking by voice is not available while recording.": "录音中无法使用语音对话。",
        "To talk by voice, download a transcription model in Settings.": "要使用语音对话，请在设置中下载转写模型。",
        "To talk by voice, download an LLM in Settings.": "要使用语音对话，请在设置中下载 LLM。",
        "Turning your voice into text…": "正在将语音转为文字…",
        "What you said could not be caught, so talking by voice was turned off.": "没有听清，已关闭语音对话。",
        "What you said could not be caught. Please say it again.": "没有听清。请再说一遍。",
    ]
}
