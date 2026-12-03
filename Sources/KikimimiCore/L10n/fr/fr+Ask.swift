// フランス語 の表のうち、文字起こしへの質問: 質問の欄 (AskPane)・答えの知らせ・書き出し (TranscriptQA・AppModel+Ask) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let frAsk: [String: String] = [
        "The transcript does not seem to say.": "La transcription ne semble pas le dire.",
        "%d line could not be read.": "%d ligne n’a pas pu être lue.",
        "%d lines could not be read.": "%d lignes n’ont pas pu être lues.",
        "Type a question.": "Saisissez une question.",
        "There is no text to search for the answer.": "Il n’y a pas de texte dans lequel chercher la réponse.",
        "The LLM’s answer could not be read, so there is no answer.": "La réponse du LLM n’a pas pu être lue, il n’y a donc pas de réponse.",
        "Answering questions needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "Pour répondre aux questions, le LLM local « %@ » est nécessaire. Téléchargez-le dans l’onglet « Vérification et traduction » des Réglages.",
        "Could not answer: %@": "Impossible de répondre : %@",
        "Questions and answers (.md)": "Questions et réponses (.md)",
        "Summary or questions": "Résumé ou questions",
        "Questions": "Questions",
        "Ask a question about this recording. The LLM on your Mac answers only from the transcript, and each point shows the lines it comes from.": "Posez une question sur cet enregistrement. Le LLM de votre Mac répond uniquement à partir de la transcription, et chaque point indique les lignes d’où il vient.",
        "Reading %1$d/%2$d": "Lecture %1$d/%2$d",
        "Ask about the transcript": "Poser une question sur la transcription",
        "Answers can be wrong. Press a time to check the line it comes from.": "Les réponses peuvent être fausses. Cliquez sur une heure pour vérifier la ligne d’où elle vient.",
        "Question: %@": "Question : %@",
        "Copy this answer as Markdown text": "Copier cette réponse en texte Markdown",
        "Delete this answer": "Supprimer cette réponse",
        "Answer: %@": "Réponse : %@",
        "This line is no longer in the transcript": "Cette ligne n’est plus dans la transcription",
        "This answer was stopped partway. Lines not read: %d.": "Cette réponse a été arrêtée en cours de route. Lignes non lues : %d.",
        "Stop reading and keep the points found so far": "Arrêter la lecture et garder les points trouvés jusqu’ici",
    ]
}
