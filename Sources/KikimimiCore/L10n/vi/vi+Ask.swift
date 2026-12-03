// ベトナム語 の表のうち、文字起こしへの質問: 質問の欄 (AskPane)・答えの知らせ・書き出し (TranscriptQA・AppModel+Ask) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let viAsk: [String: String] = [
        "The transcript does not seem to say.": "Bản ghi lời có vẻ không nói đến điều này.",
        "%d line could not be read.": "Không đọc được %d dòng.",
        "%d lines could not be read.": "Không đọc được %d dòng.",
        "Type a question.": "Hãy nhập câu hỏi.",
        "There is no text to search for the answer.": "Không có văn bản để tìm câu trả lời.",
        "The LLM’s answer could not be read, so there is no answer.": "Không đọc được câu trả lời của LLM, nên không có câu trả lời.",
        "Answering questions needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "Để trả lời câu hỏi cần LLM cục bộ “%@”. Hãy tải xuống trong thẻ “Rà soát & dịch” của Cài đặt.",
        "Could not answer: %@": "Không thể trả lời: %@",
        "Questions and answers (.md)": "Câu hỏi và câu trả lời (.md)",
        "Summary or questions": "Tóm tắt hoặc câu hỏi",
        "Questions": "Câu hỏi",
        "Ask a question about this recording. The LLM on your Mac answers only from the transcript, and each point shows the lines it comes from.": "Hãy đặt câu hỏi về bản ghi âm này. LLM trên máy Mac chỉ trả lời dựa trên bản ghi lời, và mỗi ý đều chỉ ra các dòng gốc.",
        "Reading %1$d/%2$d": "Đang đọc %1$d/%2$d",
        "Ask about the transcript": "Hỏi về bản ghi lời",
        "Answers can be wrong. Press a time to check the line it comes from.": "Câu trả lời có thể sai. Hãy bấm vào thời gian để kiểm tra dòng gốc.",
        "Question: %@": "Câu hỏi: %@",
        "Copy this answer as Markdown text": "Sao chép câu trả lời này dưới dạng văn bản Markdown",
        "Delete this answer": "Xóa câu trả lời này",
        "Answer: %@": "Câu trả lời: %@",
        "This line is no longer in the transcript": "Dòng này không còn trong bản ghi lời",
        "This answer was stopped partway. Lines not read: %d.": "Câu trả lời này đã dừng giữa chừng. Số dòng chưa đọc: %d.",
        "Stop reading and keep the points found so far": "Dừng đọc và giữ các ý đã tìm thấy",
    ]
}
