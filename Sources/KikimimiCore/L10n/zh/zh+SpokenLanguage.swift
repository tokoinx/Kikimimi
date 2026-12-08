// 中国語 (簡体字) の表のうち、話している言語の判定: 設定の言語と違うようだという知らせと、言語の詳しい表示 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let zhSpokenLanguage: [String: String] = [
        "This recording sounds like %1$@. It is being transcribed as “%2$@”.": "这段录音听起来像是%1$@。目前正按“%2$@”转写。",
        "This recording sounds like %1$@. It was transcribed as “%2$@”.": "这段录音听起来像是%1$@。已按“%2$@”转写。",
        "Your language setting was not changed. You can transcribe it again in the detected language; the current result stays.": "语言设置没有更改。你可以用检测到的语言重新转写，当前结果会保留。",
        "Transcribe again in %@": "用%@重新转写",
        "Stop and transcribe again in %@": "停止并用%@重新转写",
        "Transcribe again with Auto-detect": "用自动检测重新转写",
        "Stop and transcribe again with Auto-detect": "停止并用自动检测重新转写",
        "Decided from the audio: %@": "根据音频判定：%@",
        "Languages alternate: %@": "语言交替出现：%@",
        "Could not decide from the audio": "无法根据音频判定",
        "No speech was found": "未发现语音",
        "Not checked (the recording is short)": "未检查（录音较短）",
        "Not checked (no VAD)": "未检查（无 VAD）",
        "Not checked": "未检查",
        "Setting: %@": "设置：%@",
        "Transcribed as: %@": "转写语言：%@",
        "Raw model probability (not a calibrated confidence)": "模型的原始概率（不是校准后的置信度）",
        "Parts of the audio that were checked": "检查过的音频片段",
        "%d ms": "%d 毫秒",
        "Language details": "语言详情",
    ]
}
