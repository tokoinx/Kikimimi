// 日本語の表: 文字起こしへの質問: 質問の欄 (AskPane)・答えの知らせ・書き出し (TranscriptQA・AppModel+Ask)。
// 鍵 = 英語、値 = 日本語。
extension JA {
    static let ask: [String: String] = [
        "The transcript does not seem to say.": "文字起こしには書かれていないようです。",
        "%d line could not be read.": "%d 行を読めませんでした。",
        "%d lines could not be read.": "%d 行を読めませんでした。",
        "Type a question.": "質問を入れてください。",
        "There is no text to search for the answer.": "答えを探す文がありません。",
        "The LLM’s answer could not be read, so there is no answer.": "LLM の答えを読めなかったため、答えはありません。",
        "Answering questions needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "質問に答えるには、ローカル LLM「%@」が必要です。設定の「監査・翻訳」から取得してください。",
        "Could not answer: %@": "答えられませんでした: %@",
        "Questions and answers (.md)": "質問と答え (.md)",
        "Summary or questions": "要約か質問か",
        "Questions": "質問",
        "Ask a question about this recording. The LLM on your Mac answers only from the transcript, and each point shows the lines it comes from.": "この録音について質問できます。Mac の中の LLM が、文字起こしだけをもとに答え、どの要点にも元の行を示します。",
        "Reading %1$d/%2$d": "読んでいます %1$d/%2$d",
        "Ask about the transcript": "文字起こしについて質問する",
        "Answers can be wrong. Press a time to check the line it comes from.": "答えは間違っていることがあります。時刻を押すと、元の行を確かめられます。",
        "Question: %@": "質問: %@",
        "Copy this answer as Markdown text": "この答えを Markdown の文でコピーする",
        "Delete this answer": "この答えを削除する",
        "Answer: %@": "答え: %@",
        "This line is no longer in the transcript": "この行は、もう文字起こしにありません",
        "This answer was stopped partway. Lines not read: %d.": "途中で止めた答えです。読んでいない行: %d",
        "Stop reading and keep the points found so far": "読むのをやめて、ここまでに見つかった要点を残す",
    ]
}
