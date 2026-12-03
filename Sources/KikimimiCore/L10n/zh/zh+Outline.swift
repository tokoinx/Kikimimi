// 中国語 の表のうち、要約とチャプター (Outliner・OutlinePane・要約の仕事の知らせ) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let zhOutline: [String: String] = [
        "Summary": "摘要",
        "Summary (.md)": "摘要（.md）",
        "Key points": "要点",
        "Chapters": "章节",
        "Make a summary": "生成摘要",
        "Make again": "重新生成",
        "A summary and chapters are made by the LLM on your Mac. Each point shows the line it comes from.": "摘要和章节由 Mac 上的 LLM 生成。每个要点都标明了出处所在的行。",
        "Show a summary and chapters on the right, made by the LLM on your Mac (click a point to see the line it comes from)": "在右侧显示摘要和章节，由 Mac 上的 LLM 生成（点按要点可查看其出处所在的行）",
        "Show the line this comes from (%@)": "查看出处所在的行（%@）",
        "Show the line where this chapter starts (%@)": "查看本章开始的行（%@）",
        "Key point: %@": "要点：%@",
        "Chapter at %1$@: %2$@": "%1$@ 开始的章节：%2$@",
        "Made with %1$@ · %2$@": "由 %1$@ 生成 · %2$@",
        "Copy the summary as Markdown text": "将摘要拷贝为 Markdown 文本",
        "Summarizing…": "正在生成摘要…",
        "Summarizing… (loading the LLM)": "正在生成摘要…（正在载入 LLM）",
        "Summarizing %1$d/%2$d": "正在生成摘要 %1$d/%2$d",
        "Could not summarize: %@": "无法生成摘要：%@",
        "Making the summary was canceled. The previous summary is kept.": "已取消生成摘要。之前的摘要会保留。",
        "Making a summary needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "生成摘要需要本地 LLM“%@”。请在“设置”的“审核与翻译”标签页中下载。",
        "A summary is being made. It will be stopped, then the result is removed from the list.": "正在生成摘要。会先停止生成，然后把结果从列表中移除。",
        "A summary is being made. It will be stopped, then the result is moved to the Trash.": "正在生成摘要。会先停止生成，然后把结果移到废纸篓。",
        "The LLM’s answer could not be read in %d place, so the summary may miss a part of the recording.": "有 %d 处无法读取 LLM 的回答，因此摘要可能遗漏了录音的一部分。",
        "The LLM’s answer could not be read in %d places, so the summary may miss parts of the recording.": "有 %d 处无法读取 LLM 的回答，因此摘要可能遗漏了录音的一些部分。",
        "The LLM’s answer could not be read, so no summary was made.": "无法读取 LLM 的回答，因此未能生成摘要。",
        "There is no text to summarize.": "没有可以摘要的文字。",
    ]
}
