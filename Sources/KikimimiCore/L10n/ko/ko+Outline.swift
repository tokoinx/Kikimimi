// 韓国語 の表のうち、要約とチャプター (Outliner・OutlinePane・要約の仕事の知らせ) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let koOutline: [String: String] = [
        "Summary": "요약",
        "Summary (.md)": "요약 (.md)",
        "Key points": "요점",
        "Chapters": "챕터",
        "Make a summary": "요약 만들기",
        "Make again": "다시 만들기",
        "A summary and chapters are made by the LLM on your Mac. Each point shows the line it comes from.": "요약과 챕터는 Mac의 LLM이 만듭니다. 각 요점에는 근거가 된 줄이 표시됩니다.",
        "Show a summary and chapters on the right, made by the LLM on your Mac (click a point to see the line it comes from)": "오른쪽에 요약과 챕터 표시 (Mac의 LLM이 만듭니다. 요점을 클릭하면 근거가 된 줄을 볼 수 있습니다)",
        "Show the line this comes from (%@)": "근거가 된 줄 보기 (%@)",
        "Show the line where this chapter starts (%@)": "이 챕터가 시작되는 줄 보기 (%@)",
        "Key point: %@": "요점: %@",
        "Chapter at %1$@: %2$@": "%1$@부터의 챕터: %2$@",
        "Made with %1$@ · %2$@": "%1$@(으)로 만듦 · %2$@",
        "Copy the summary as Markdown text": "요약을 Markdown 텍스트로 복사",
        "Summarizing…": "요약을 만드는 중…",
        "Summarizing… (loading the LLM)": "요약을 만드는 중… (LLM 불러오는 중)",
        "Summarizing %1$d/%2$d": "요약을 만드는 중 %1$d/%2$d",
        "Could not summarize: %@": "요약을 만들지 못했습니다: %@",
        "Making the summary was canceled. The previous summary is kept.": "요약 만들기가 취소되었습니다. 이전 요약은 그대로 유지됩니다.",
        "Making a summary needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "요약을 만들려면 로컬 LLM “%@”이(가) 필요합니다. 설정의 “점검 및 번역” 탭에서 다운로드해 주세요.",
        "A summary is being made. It will be stopped, then the result is removed from the list.": "요약을 만드는 중입니다. 중지한 뒤 결과를 목록에서 제거합니다.",
        "A summary is being made. It will be stopped, then the result is moved to the Trash.": "요약을 만드는 중입니다. 중지한 뒤 결과를 휴지통으로 이동합니다.",
        "The LLM’s answer could not be read in %d place, so the summary may miss a part of the recording.": "LLM의 답변을 %d곳에서 읽을 수 없어, 요약에 녹음의 일부가 빠졌을 수 있습니다.",
        "The LLM’s answer could not be read in %d places, so the summary may miss parts of the recording.": "LLM의 답변을 %d곳에서 읽을 수 없어, 요약에 녹음의 일부가 빠졌을 수 있습니다.",
        "The LLM’s answer could not be read, so no summary was made.": "LLM의 답변을 읽을 수 없어 요약을 만들지 못했습니다.",
        "There is no text to summarize.": "요약할 텍스트가 없습니다.",
    ]
}
