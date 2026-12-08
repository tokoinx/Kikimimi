// 韓国語 の表のうち、話している言語の判定: 設定の言語と違うようだという知らせと、言語の詳しい表示 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let koSpokenLanguage: [String: String] = [
        "This recording sounds like %1$@. It is being transcribed as “%2$@”.": "이 녹음은 %1$@인 것 같습니다. 지금은 “%2$@”(으)로 문자 변환하고 있습니다.",
        "This recording sounds like %1$@. It was transcribed as “%2$@”.": "이 녹음은 %1$@인 것 같습니다. “%2$@”(으)로 문자 변환했습니다.",
        "Your language setting was not changed. You can transcribe it again in the detected language; the current result stays.": "언어 설정은 바꾸지 않았습니다. 감지된 언어로 다시 문자 변환할 수 있으며, 현재 결과는 남습니다.",
        "Transcribe again in %@": "%@(으)로 다시 문자 변환",
        "Stop and transcribe again in %@": "중지하고 %@(으)로 다시 문자 변환",
        "Transcribe again with Auto-detect": "자동 감지로 다시 문자 변환",
        "Stop and transcribe again with Auto-detect": "중지하고 자동 감지로 다시 문자 변환",
        "Decided from the audio: %@": "오디오로 판단한 언어: %@",
        "Languages alternate: %@": "언어가 번갈아 나옵니다: %@",
        "Could not decide from the audio": "오디오로는 판단할 수 없었습니다",
        "No speech was found": "음성을 찾지 못했습니다",
        "Not checked (the recording is short)": "확인하지 않음 (짧은 녹음)",
        "Not checked (no VAD)": "확인하지 않음 (VAD 없음)",
        "Not checked": "확인하지 않음",
        "Setting: %@": "설정: %@",
        "Transcribed as: %@": "문자 변환한 언어: %@",
        "Raw model probability (not a calibrated confidence)": "모델의 원시 확률 (보정된 신뢰도가 아님)",
        "Parts of the audio that were checked": "확인한 오디오 구간",
        "%d ms": "%d ms",
        "Language details": "언어 세부 정보",
    ]
}
