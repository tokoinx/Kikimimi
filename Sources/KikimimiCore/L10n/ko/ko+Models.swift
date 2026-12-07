// 韓国語 の表のうち、モデルの名前と役目: ツールバー・設定・チャットの窓のモデルのピッカー、チャットの LLM、LLM の待ちの 1 行 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let koModels: [String: String] = [
        "%@ (not downloaded)": "%@ (다운로드 안 됨)",
        "Add an LLM…": "LLM 추가…",
        "Audit & translation LLM": "점검 및 번역 LLM",
        "Chat LLM": "채팅 LLM",
        "If chat uses a different model, chat waits during audit/translation and reloads each time it switches.": "채팅이 다른 모델을 쓰면, 점검·번역 중에는 기다리고 바꿀 때마다 다시 불러옵니다.",
        "No LLM": "LLM 없음",
        "Same as audit & translation": "점검 및 번역과 같음",
        "Same as audit & translation (%@)": "점검 및 번역과 같음 (%@)",
        "Summaries, minutes and questions about results also use the audit & translation LLM.": "요약, 회의록, 결과에 대한 질문도 점검 및 번역 LLM을 사용합니다.",
        "Transcription model": "문자 변환 모델",
        "Waiting for audit/translation to finish (the chat LLM is a different model)": "점검·번역이 끝나기를 기다리는 중 (채팅 LLM이 다른 모델입니다)",
        "You can change the LLM after the audit or translation finishes.": "점검이나 번역이 끝나면 LLM을 바꿀 수 있습니다.",
    ]
}
