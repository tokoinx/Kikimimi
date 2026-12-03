// ポルトガル語 の表のうち、文字起こしへの質問: 質問の欄 (AskPane)・答えの知らせ・書き出し (TranscriptQA・AppModel+Ask) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ptAsk: [String: String] = [
        "The transcript does not seem to say.": "A transcrição não parece dizer isso.",
        "%d line could not be read.": "Não foi possível ler %d linha.",
        "%d lines could not be read.": "Não foi possível ler %d linhas.",
        "Type a question.": "Digite uma pergunta.",
        "There is no text to search for the answer.": "Não há texto em que procurar a resposta.",
        "The LLM’s answer could not be read, so there is no answer.": "Não foi possível ler a resposta do LLM, então não há resposta.",
        "Answering questions needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "Para responder a perguntas é necessário o LLM local “%@”. Baixe-o na aba “Auditoria e tradução” dos Ajustes.",
        "Could not answer: %@": "Não foi possível responder: %@",
        "Questions and answers (.md)": "Perguntas e respostas (.md)",
        "Summary or questions": "Resumo ou perguntas",
        "Questions": "Perguntas",
        "Ask a question about this recording. The LLM on your Mac answers only from the transcript, and each point shows the lines it comes from.": "Faça uma pergunta sobre esta gravação. O LLM do seu Mac responde apenas com base na transcrição, e cada ponto mostra as linhas de onde vem.",
        "Reading %1$d/%2$d": "Lendo %1$d/%2$d",
        "Ask about the transcript": "Perguntar sobre a transcrição",
        "Answers can be wrong. Press a time to check the line it comes from.": "As respostas podem estar erradas. Clique em um horário para conferir a linha de onde vem.",
        "Question: %@": "Pergunta: %@",
        "Copy this answer as Markdown text": "Copiar esta resposta como texto Markdown",
        "Delete this answer": "Apagar esta resposta",
        "Answer: %@": "Resposta: %@",
        "This line is no longer in the transcript": "Esta linha não está mais na transcrição",
        "This answer was stopped partway. Lines not read: %d.": "Esta resposta foi interrompida no meio. Linhas não lidas: %d.",
        "Stop reading and keep the points found so far": "Parar de ler e manter os pontos encontrados até agora",
    ]
}
