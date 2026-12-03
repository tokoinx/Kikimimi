// イタリア語 の表のうち、文字起こしへの質問: 質問の欄 (AskPane)・答えの知らせ・書き出し (TranscriptQA・AppModel+Ask) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let itAsk: [String: String] = [
        "The transcript does not seem to say.": "La trascrizione non sembra dirlo.",
        "%d line could not be read.": "Non è stato possibile leggere %d riga.",
        "%d lines could not be read.": "Non è stato possibile leggere %d righe.",
        "Type a question.": "Scrivi una domanda.",
        "There is no text to search for the answer.": "Non c’è testo in cui cercare la risposta.",
        "The LLM’s answer could not be read, so there is no answer.": "Non è stato possibile leggere la risposta dell’LLM, quindi non c’è risposta.",
        "Answering questions needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "Per rispondere alle domande serve l’LLM locale “%@”. Scaricalo nella scheda “Verifica e traduzione” delle Impostazioni.",
        "Could not answer: %@": "Impossibile rispondere: %@",
        "Questions and answers (.md)": "Domande e risposte (.md)",
        "Summary or questions": "Riepilogo o domande",
        "Questions": "Domande",
        "Ask a question about this recording. The LLM on your Mac answers only from the transcript, and each point shows the lines it comes from.": "Fai una domanda su questa registrazione. L’LLM del tuo Mac risponde solo in base alla trascrizione, e ogni punto mostra le righe da cui proviene.",
        "Reading %1$d/%2$d": "Lettura %1$d/%2$d",
        "Ask about the transcript": "Fai una domanda sulla trascrizione",
        "Answers can be wrong. Press a time to check the line it comes from.": "Le risposte possono essere sbagliate. Premi un orario per controllare la riga da cui proviene.",
        "Question: %@": "Domanda: %@",
        "Copy this answer as Markdown text": "Copia questa risposta come testo Markdown",
        "Delete this answer": "Elimina questa risposta",
        "Answer: %@": "Risposta: %@",
        "This line is no longer in the transcript": "Questa riga non è più nella trascrizione",
        "This answer was stopped partway. Lines not read: %d.": "Questa risposta è stata interrotta a metà. Righe non lette: %d.",
        "Stop reading and keep the points found so far": "Interrompi la lettura e mantieni i punti trovati finora",
    ]
}
