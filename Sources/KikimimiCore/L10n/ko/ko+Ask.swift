// 韓国語 の表のうち、文字起こしへの質問: 質問の欄 (AskPane)・答えの知らせ・書き出し (TranscriptQA・AppModel+Ask) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let koAsk: [String: String] = [
        "The transcript does not seem to say.": "전사본에는 나와 있지 않은 것 같습니다.",
        "%d line could not be read.": "%d개 줄을 읽을 수 없었습니다.",
        "%d lines could not be read.": "%d개 줄을 읽을 수 없었습니다.",
        "Type a question.": "질문을 입력하십시오.",
        "There is no text to search for the answer.": "답을 찾을 텍스트가 없습니다.",
        "The LLM’s answer could not be read, so there is no answer.": "LLM의 답을 읽을 수 없어 답이 없습니다.",
        "Answering questions needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "질문에 답하려면 로컬 LLM “%@”이(가) 필요합니다. 설정의 “점검 및 번역” 탭에서 다운로드해 주세요.",
        "Could not answer: %@": "답할 수 없음: %@",
        "Questions and answers (.md)": "질문과 답 (.md)",
        "Summary or questions": "요약 또는 질문",
        "Questions": "질문",
        "Ask a question about this recording. The LLM on your Mac answers only from the transcript, and each point shows the lines it comes from.": "이 녹음에 대해 질문할 수 있습니다. Mac의 LLM이 전사본만을 바탕으로 답하며, 각 요점에 근거가 된 줄을 표시합니다.",
        "Reading %1$d/%2$d": "읽는 중 %1$d/%2$d",
        "Ask about the transcript": "전사본에 대해 질문하기",
        "Answers can be wrong. Press a time to check the line it comes from.": "답이 틀릴 수 있습니다. 시간을 누르면 근거가 된 줄을 확인할 수 있습니다.",
        "Question: %@": "질문: %@",
        "Copy this answer as Markdown text": "이 답을 Markdown 텍스트로 복사",
        "Delete this answer": "이 답 삭제",
        "Answer: %@": "답: %@",
        "This line is no longer in the transcript": "이 줄은 더 이상 전사본에 없습니다",
        "This answer was stopped partway. Lines not read: %d.": "중간에 멈춘 답입니다. 읽지 않은 줄: %d",
        "Stop reading and keep the points found so far": "읽기를 멈추고 지금까지 찾은 요점을 남기기",
    ]
}
