// ロシア語 の表のうち、要約とチャプター (Outliner・OutlinePane・要約の仕事の知らせ) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ruOutline: [String: String] = [
        "Summary": "Краткое содержание",
        "Summary (.md)": "Краткое содержание (.md)",
        "Key points": "Главное",
        "Chapters": "Главы",
        "Make a summary": "Составить краткое содержание",
        "Make again": "Составить заново",
        "A summary and chapters are made by the LLM on your Mac. Each point shows the line it comes from.": "Краткое содержание и главы составляет LLM на вашем Mac. У каждого пункта указана строка, из которой он взят.",
        "Show a summary and chapters on the right, made by the LLM on your Mac (click a point to see the line it comes from)": "Показывать справа краткое содержание и главы, составленные LLM на вашем Mac (нажмите на пункт, чтобы увидеть строку, из которой он взят)",
        "Show the line this comes from (%@)": "Показать строку, из которой это взято (%@)",
        "Show the line where this chapter starts (%@)": "Показать строку, с которой начинается эта глава (%@)",
        "Key point: %@": "Главное: %@",
        "Chapter at %1$@: %2$@": "Глава с %1$@: %2$@",
        "Made with %1$@ · %2$@": "Составлено с помощью %1$@ · %2$@",
        "Copy the summary as Markdown text": "Скопировать краткое содержание как текст Markdown",
        "Summarizing…": "Составление краткого содержания…",
        "Summarizing… (loading the LLM)": "Составление краткого содержания… (загрузка LLM)",
        "Summarizing %1$d/%2$d": "Составление краткого содержания %1$d/%2$d",
        "Could not summarize: %@": "Не удалось составить краткое содержание: %@",
        "Making the summary was canceled. The previous summary is kept.": "Составление краткого содержания отменено. Прежнее краткое содержание сохранено.",
        "Making a summary needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "Для краткого содержания нужна локальная LLM «%@». Загрузите её на вкладке «Проверка и перевод» в настройках.",
        "A summary is being made. It will be stopped, then the result is removed from the list.": "Идёт составление краткого содержания. Оно будет остановлено, затем результат будет убран из списка.",
        "A summary is being made. It will be stopped, then the result is moved to the Trash.": "Идёт составление краткого содержания. Оно будет остановлено, затем результат будет перемещён в Корзину.",
        "The LLM’s answer could not be read in %d place, so the summary may miss a part of the recording.": "Не удалось прочитать ответ LLM, мест: %d. В кратком содержании может не хватать части записи.",
        "The LLM’s answer could not be read in %d places, so the summary may miss parts of the recording.": "Не удалось прочитать ответ LLM, мест: %d. В кратком содержании может не хватать частей записи.",
        "The LLM’s answer could not be read, so no summary was made.": "Не удалось прочитать ответ LLM, поэтому краткое содержание не составлено.",
        "There is no text to summarize.": "Нет текста для краткого содержания.",
    ]
}
