// スペイン語 の表のうち、文字起こしへの質問: 質問の欄 (AskPane)・答えの知らせ・書き出し (TranscriptQA・AppModel+Ask) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let esAsk: [String: String] = [
        "The transcript does not seem to say.": "La transcripción no parece decirlo.",
        "%d line could not be read.": "No se pudo leer %d línea.",
        "%d lines could not be read.": "No se pudieron leer %d líneas.",
        "Type a question.": "Escribe una pregunta.",
        "There is no text to search for the answer.": "No hay texto en el que buscar la respuesta.",
        "The LLM’s answer could not be read, so there is no answer.": "No se pudo leer la respuesta del LLM, así que no hay respuesta.",
        "Answering questions needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "Para responder preguntas se necesita el LLM local “%@”. Descárgalo en la pestaña “Auditoría y traducción” de Ajustes.",
        "Could not answer: %@": "No se pudo responder: %@",
        "Questions and answers (.md)": "Preguntas y respuestas (.md)",
        "Summary or questions": "Resumen o preguntas",
        "Questions": "Preguntas",
        "Ask a question about this recording. The LLM on your Mac answers only from the transcript, and each point shows the lines it comes from.": "Haz una pregunta sobre esta grabación. El LLM de tu Mac responde solo a partir de la transcripción, y cada punto muestra las líneas de las que procede.",
        "Reading %1$d/%2$d": "Leyendo %1$d/%2$d",
        "Ask about the transcript": "Pregunta sobre la transcripción",
        "Answers can be wrong. Press a time to check the line it comes from.": "Las respuestas pueden ser incorrectas. Pulsa una hora para comprobar la línea de la que procede.",
        "Question: %@": "Pregunta: %@",
        "Copy this answer as Markdown text": "Copiar esta respuesta como texto Markdown",
        "Delete this answer": "Eliminar esta respuesta",
        "Answer: %@": "Respuesta: %@",
        "This line is no longer in the transcript": "Esta línea ya no está en la transcripción",
        "This answer was stopped partway. Lines not read: %d.": "Esta respuesta se detuvo a medias. Líneas sin leer: %d.",
        "Stop reading and keep the points found so far": "Dejar de leer y conservar los puntos encontrados hasta ahora",
    ]
}
