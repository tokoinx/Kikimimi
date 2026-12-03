// ドイツ語 の表のうち、文字起こしへの質問: 質問の欄 (AskPane)・答えの知らせ・書き出し (TranscriptQA・AppModel+Ask) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let deAsk: [String: String] = [
        "The transcript does not seem to say.": "Das Transkript scheint das nicht zu sagen.",
        "%d line could not be read.": "%d Zeile konnte nicht gelesen werden.",
        "%d lines could not be read.": "%d Zeilen konnten nicht gelesen werden.",
        "Type a question.": "Geben Sie eine Frage ein.",
        "There is no text to search for the answer.": "Es gibt keinen Text, in dem die Antwort gesucht werden kann.",
        "The LLM’s answer could not be read, so there is no answer.": "Die Antwort des LLM konnte nicht gelesen werden, daher gibt es keine Antwort.",
        "Answering questions needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "Zum Beantworten von Fragen wird das lokale LLM „%@“ benötigt. Laden Sie es im Tab „Prüfung & Übersetzung“ der Einstellungen herunter.",
        "Could not answer: %@": "Konnte nicht antworten: %@",
        "Questions and answers (.md)": "Fragen und Antworten (.md)",
        "Summary or questions": "Zusammenfassung oder Fragen",
        "Questions": "Fragen",
        "Ask a question about this recording. The LLM on your Mac answers only from the transcript, and each point shows the lines it comes from.": "Stellen Sie eine Frage zu dieser Aufnahme. Das LLM auf Ihrem Mac antwortet nur anhand des Transkripts, und jeder Punkt zeigt die Zeilen, aus denen er stammt.",
        "Reading %1$d/%2$d": "Lese %1$d/%2$d",
        "Ask about the transcript": "Frage zum Transkript stellen",
        "Answers can be wrong. Press a time to check the line it comes from.": "Antworten können falsch sein. Klicken Sie auf eine Zeit, um die Zeile zu prüfen, aus der sie stammt.",
        "Question: %@": "Frage: %@",
        "Copy this answer as Markdown text": "Diese Antwort als Markdown-Text kopieren",
        "Delete this answer": "Diese Antwort löschen",
        "Answer: %@": "Antwort: %@",
        "This line is no longer in the transcript": "Diese Zeile ist nicht mehr im Transkript",
        "This answer was stopped partway. Lines not read: %d.": "Diese Antwort wurde vorzeitig beendet. Nicht gelesene Zeilen: %d.",
        "Stop reading and keep the points found so far": "Lesen beenden und die bisher gefundenen Punkte behalten",
    ]
}
