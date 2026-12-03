// フランス語 の表のうち、要約とチャプター (Outliner・OutlinePane・要約の仕事の知らせ) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let frOutline: [String: String] = [
        "Summary": "Résumé",
        "Summary (.md)": "Résumé (.md)",
        "Key points": "Points clés",
        "Chapters": "Chapitres",
        "Make a summary": "Créer un résumé",
        "Make again": "Recréer",
        "A summary and chapters are made by the LLM on your Mac. Each point shows the line it comes from.": "Le résumé et les chapitres sont créés par le LLM de votre Mac. Chaque point indique la ligne dont il provient.",
        "Show a summary and chapters on the right, made by the LLM on your Mac (click a point to see the line it comes from)": "Afficher un résumé et des chapitres à droite, créés par le LLM de votre Mac (cliquez sur un point pour voir la ligne dont il provient)",
        "Show the line this comes from (%@)": "Afficher la ligne dont cela provient (%@)",
        "Show the line where this chapter starts (%@)": "Afficher la ligne où commence ce chapitre (%@)",
        "Key point: %@": "Point clé : %@",
        "Chapter at %1$@: %2$@": "Chapitre à %1$@ : %2$@",
        "Made with %1$@ · %2$@": "Créé avec %1$@ · %2$@",
        "Copy the summary as Markdown text": "Copier le résumé en texte Markdown",
        "Summarizing…": "Création du résumé…",
        "Summarizing… (loading the LLM)": "Création du résumé… (chargement du LLM)",
        "Summarizing %1$d/%2$d": "Création du résumé %1$d/%2$d",
        "Could not summarize: %@": "Impossible de créer le résumé : %@",
        "Making the summary was canceled. The previous summary is kept.": "La création du résumé a été annulée. Le résumé précédent est conservé.",
        "Making a summary needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "La création d’un résumé nécessite le LLM local « %@ ». Téléchargez-le dans l’onglet « Vérification et traduction » des Réglages.",
        "A summary is being made. It will be stopped, then the result is removed from the list.": "Un résumé est en cours de création. Il sera arrêté, puis le résultat sera retiré de la liste.",
        "A summary is being made. It will be stopped, then the result is moved to the Trash.": "Un résumé est en cours de création. Il sera arrêté, puis le résultat sera mis à la corbeille.",
        "The LLM’s answer could not be read in %d place, so the summary may miss a part of the recording.": "La réponse du LLM n’a pas pu être lue à %d endroit ; une partie de l’enregistrement peut donc manquer dans le résumé.",
        "The LLM’s answer could not be read in %d places, so the summary may miss parts of the recording.": "La réponse du LLM n’a pas pu être lue à %d endroits ; des parties de l’enregistrement peuvent donc manquer dans le résumé.",
        "The LLM’s answer could not be read, so no summary was made.": "La réponse du LLM n’a pas pu être lue ; aucun résumé n’a donc été créé.",
        "There is no text to summarize.": "Il n’y a pas de texte à résumer.",
    ]
}
