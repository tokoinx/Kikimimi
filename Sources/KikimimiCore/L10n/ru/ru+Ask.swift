// ロシア語 の表のうち、文字起こしへの質問: 質問の欄 (AskPane)・答えの知らせ・書き出し (TranscriptQA・AppModel+Ask) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ruAsk: [String: String] = [
        "The transcript does not seem to say.": "Похоже, в расшифровке об этом не говорится.",
        "%d line could not be read.": "Не удалось прочитать строк: %d.",
        "%d lines could not be read.": "Не удалось прочитать строк: %d.",
        "Type a question.": "Введите вопрос.",
        "There is no text to search for the answer.": "Нет текста, в котором можно искать ответ.",
        "The LLM’s answer could not be read, so there is no answer.": "Не удалось прочитать ответ LLM, поэтому ответа нет.",
        "Answering questions needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "Чтобы отвечать на вопросы, нужна локальная LLM «%@». Загрузите её на вкладке «Проверка и перевод» в настройках.",
        "Could not answer: %@": "Не удалось ответить: %@",
        "Questions and answers (.md)": "Вопросы и ответы (.md)",
        "Summary or questions": "Краткое содержание или вопросы",
        "Questions": "Вопросы",
        "Ask a question about this recording. The LLM on your Mac answers only from the transcript, and each point shows the lines it comes from.": "Задайте вопрос об этой записи. LLM на вашем Mac отвечает только по расшифровке, и у каждого пункта указаны строки, из которых он взят.",
        "Reading %1$d/%2$d": "Чтение %1$d/%2$d",
        "Ask about the transcript": "Задать вопрос о расшифровке",
        "Answers can be wrong. Press a time to check the line it comes from.": "Ответы могут быть неверными. Нажмите на время, чтобы проверить строку, из которой взят ответ.",
        "Question: %@": "Вопрос: %@",
        "Copy this answer as Markdown text": "Скопировать этот ответ как текст Markdown",
        "Delete this answer": "Удалить этот ответ",
        "Answer: %@": "Ответ: %@",
        "This line is no longer in the transcript": "Этой строки больше нет в расшифровке",
        "This answer was stopped partway. Lines not read: %d.": "Ответ остановлен на полпути. Непрочитанных строк: %d.",
        "Stop reading and keep the points found so far": "Прекратить чтение и сохранить найденные пункты",
    ]
}
