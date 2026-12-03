// ベトナム語 の表のうち、要約とチャプター (Outliner・OutlinePane・要約の仕事の知らせ) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let viOutline: [String: String] = [
        "Summary": "Tóm tắt",
        "Summary (.md)": "Tóm tắt (.md)",
        "Key points": "Ý chính",
        "Chapters": "Chương",
        "Make a summary": "Tạo tóm tắt",
        "Make again": "Tạo lại",
        "A summary and chapters are made by the LLM on your Mac. Each point shows the line it comes from.": "Tóm tắt và các chương do LLM trên máy Mac của bạn tạo. Mỗi ý đều ghi dòng mà nó dựa vào.",
        "Show a summary and chapters on the right, made by the LLM on your Mac (click a point to see the line it comes from)": "Hiện tóm tắt và các chương ở bên phải, do LLM trên máy Mac của bạn tạo (bấm vào một ý để xem dòng mà nó dựa vào)",
        "Show the line this comes from (%@)": "Xem dòng mà ý này dựa vào (%@)",
        "Show the line where this chapter starts (%@)": "Xem dòng bắt đầu chương này (%@)",
        "Key point: %@": "Ý chính: %@",
        "Chapter at %1$@: %2$@": "Chương tại %1$@: %2$@",
        "Made with %1$@ · %2$@": "Tạo bằng %1$@ · %2$@",
        "Copy the summary as Markdown text": "Sao chép tóm tắt dưới dạng văn bản Markdown",
        "Summarizing…": "Đang tạo tóm tắt…",
        "Summarizing… (loading the LLM)": "Đang tạo tóm tắt… (đang nạp LLM)",
        "Summarizing %1$d/%2$d": "Đang tạo tóm tắt %1$d/%2$d",
        "Could not summarize: %@": "Không tạo được tóm tắt: %@",
        "Making the summary was canceled. The previous summary is kept.": "Đã hủy việc tạo tóm tắt. Tóm tắt trước đó được giữ lại.",
        "Making a summary needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "Tạo tóm tắt cần LLM cục bộ “%@”. Hãy tải nó trong thẻ “Rà soát & dịch” của Cài đặt.",
        "A summary is being made. It will be stopped, then the result is removed from the list.": "Đang tạo tóm tắt. Việc này sẽ bị dừng, rồi kết quả được gỡ khỏi danh sách.",
        "A summary is being made. It will be stopped, then the result is moved to the Trash.": "Đang tạo tóm tắt. Việc này sẽ bị dừng, rồi kết quả được chuyển vào thùng rác.",
        "The LLM’s answer could not be read in %d place, so the summary may miss a part of the recording.": "Không đọc được câu trả lời của LLM ở %d chỗ, nên tóm tắt có thể thiếu một phần của bản ghi.",
        "The LLM’s answer could not be read in %d places, so the summary may miss parts of the recording.": "Không đọc được câu trả lời của LLM ở %d chỗ, nên tóm tắt có thể thiếu một số phần của bản ghi.",
        "The LLM’s answer could not be read, so no summary was made.": "Không đọc được câu trả lời của LLM, nên chưa tạo được tóm tắt.",
        "There is no text to summarize.": "Không có văn bản để tóm tắt.",
    ]
}
