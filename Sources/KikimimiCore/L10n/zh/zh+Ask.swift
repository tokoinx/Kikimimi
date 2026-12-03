// 中国語 の表のうち、文字起こしへの質問: 質問の欄 (AskPane)・答えの知らせ・書き出し (TranscriptQA・AppModel+Ask) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let zhAsk: [String: String] = [
        "The transcript does not seem to say.": "转写中似乎没有提到。",
        "%d line could not be read.": "有 %d 行无法读取。",
        "%d lines could not be read.": "有 %d 行无法读取。",
        "Type a question.": "请输入问题。",
        "There is no text to search for the answer.": "没有可用于查找答案的文本。",
        "The LLM’s answer could not be read, so there is no answer.": "无法读取 LLM 的回答，因此没有答案。",
        "Answering questions needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "回答问题需要本地 LLM“%@”。请在“设置”的“审核与翻译”标签页中下载。",
        "Could not answer: %@": "无法回答：%@",
        "Questions and answers (.md)": "问题与回答 (.md)",
        "Summary or questions": "摘要或问题",
        "Questions": "问题",
        "Ask a question about this recording. The LLM on your Mac answers only from the transcript, and each point shows the lines it comes from.": "可以就这段录音提问。Mac 上的 LLM 只根据转写内容回答，每个要点都会标出来源行。",
        "Reading %1$d/%2$d": "正在读取 %1$d/%2$d",
        "Ask about the transcript": "就转写内容提问",
        "Answers can be wrong. Press a time to check the line it comes from.": "回答可能有误。点按时间即可查看来源行。",
        "Question: %@": "问题：%@",
        "Copy this answer as Markdown text": "将此回答拷贝为 Markdown 文本",
        "Delete this answer": "删除此回答",
        "Answer: %@": "回答：%@",
        "This line is no longer in the transcript": "转写中已没有这一行",
        "This answer was stopped partway. Lines not read: %d.": "这是中途停止的回答。未读取的行：%d",
        "Stop reading and keep the points found so far": "停止读取，并保留目前找到的要点",
    ]
}
