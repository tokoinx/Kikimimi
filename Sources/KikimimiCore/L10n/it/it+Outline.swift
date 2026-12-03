// イタリア語 の表のうち、要約とチャプター (Outliner・OutlinePane・要約の仕事の知らせ) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let itOutline: [String: String] = [
        "Summary": "Riepilogo",
        "Summary (.md)": "Riepilogo (.md)",
        "Key points": "Punti chiave",
        "Chapters": "Capitoli",
        "Make a summary": "Crea un riepilogo",
        "Make again": "Crea di nuovo",
        "A summary and chapters are made by the LLM on your Mac. Each point shows the line it comes from.": "Il riepilogo e i capitoli sono creati dall’LLM sul tuo Mac. Ogni punto mostra la riga da cui proviene.",
        "Show a summary and chapters on the right, made by the LLM on your Mac (click a point to see the line it comes from)": "Mostra a destra un riepilogo e i capitoli, creati dall’LLM sul tuo Mac (fai clic su un punto per vedere la riga da cui proviene)",
        "Show the line this comes from (%@)": "Mostra la riga da cui proviene (%@)",
        "Show the line where this chapter starts (%@)": "Mostra la riga in cui inizia questo capitolo (%@)",
        "Key point: %@": "Punto chiave: %@",
        "Chapter at %1$@: %2$@": "Capitolo a %1$@: %2$@",
        "Made with %1$@ · %2$@": "Creato con %1$@ · %2$@",
        "Copy the summary as Markdown text": "Copia il riepilogo come testo Markdown",
        "Summarizing…": "Creazione del riepilogo…",
        "Summarizing… (loading the LLM)": "Creazione del riepilogo… (caricamento dell’LLM)",
        "Summarizing %1$d/%2$d": "Creazione del riepilogo %1$d/%2$d",
        "Could not summarize: %@": "Impossibile creare il riepilogo: %@",
        "Making the summary was canceled. The previous summary is kept.": "La creazione del riepilogo è stata annullata. Il riepilogo precedente viene conservato.",
        "Making a summary needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "Per creare un riepilogo serve l’LLM locale “%@”. Scaricalo nella scheda “Verifica e traduzione” delle Impostazioni.",
        "A summary is being made. It will be stopped, then the result is removed from the list.": "È in corso la creazione di un riepilogo. Verrà interrotta, poi il risultato verrà rimosso dall’elenco.",
        "A summary is being made. It will be stopped, then the result is moved to the Trash.": "È in corso la creazione di un riepilogo. Verrà interrotta, poi il risultato verrà spostato nel Cestino.",
        "The LLM’s answer could not be read in %d place, so the summary may miss a part of the recording.": "Non è stato possibile leggere la risposta dell’LLM in %d punto, quindi nel riepilogo potrebbe mancare una parte della registrazione.",
        "The LLM’s answer could not be read in %d places, so the summary may miss parts of the recording.": "Non è stato possibile leggere la risposta dell’LLM in %d punti, quindi nel riepilogo potrebbero mancare parti della registrazione.",
        "The LLM’s answer could not be read, so no summary was made.": "Non è stato possibile leggere la risposta dell’LLM, quindi non è stato creato alcun riepilogo.",
        "There is no text to summarize.": "Non c’è testo da riassumere.",
    ]
}
