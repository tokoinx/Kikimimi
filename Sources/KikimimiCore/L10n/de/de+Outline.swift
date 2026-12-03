// ドイツ語 の表のうち、要約とチャプター (Outliner・OutlinePane・要約の仕事の知らせ) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let deOutline: [String: String] = [
        "Summary": "Zusammenfassung",
        "Summary (.md)": "Zusammenfassung (.md)",
        "Key points": "Kernpunkte",
        "Chapters": "Kapitel",
        "Make a summary": "Zusammenfassung erstellen",
        "Make again": "Neu erstellen",
        "A summary and chapters are made by the LLM on your Mac. Each point shows the line it comes from.": "Zusammenfassung und Kapitel erstellt das LLM auf Ihrem Mac. Jeder Punkt zeigt die Zeile, aus der er stammt.",
        "Show a summary and chapters on the right, made by the LLM on your Mac (click a point to see the line it comes from)": "Rechts eine Zusammenfassung und Kapitel anzeigen, erstellt vom LLM auf Ihrem Mac (klicken Sie auf einen Punkt, um die Zeile zu sehen, aus der er stammt)",
        "Show the line this comes from (%@)": "Zeile anzeigen, aus der dies stammt (%@)",
        "Show the line where this chapter starts (%@)": "Zeile anzeigen, an der dieses Kapitel beginnt (%@)",
        "Key point: %@": "Kernpunkt: %@",
        "Chapter at %1$@: %2$@": "Kapitel bei %1$@: %2$@",
        "Made with %1$@ · %2$@": "Erstellt mit %1$@ · %2$@",
        "Copy the summary as Markdown text": "Zusammenfassung als Markdown-Text kopieren",
        "Summarizing…": "Zusammenfassung wird erstellt…",
        "Summarizing… (loading the LLM)": "Zusammenfassung wird erstellt… (LLM wird geladen)",
        "Summarizing %1$d/%2$d": "Zusammenfassung wird erstellt %1$d/%2$d",
        "Could not summarize: %@": "Zusammenfassung konnte nicht erstellt werden: %@",
        "Making the summary was canceled. The previous summary is kept.": "Das Erstellen der Zusammenfassung wurde abgebrochen. Die vorherige Zusammenfassung bleibt erhalten.",
        "Making a summary needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "Für eine Zusammenfassung wird das lokale LLM „%@“ benötigt. Laden Sie es im Tab „Prüfung & Übersetzung“ der Einstellungen herunter.",
        "A summary is being made. It will be stopped, then the result is removed from the list.": "Eine Zusammenfassung wird gerade erstellt. Sie wird gestoppt, dann wird das Ergebnis aus der Liste entfernt.",
        "A summary is being made. It will be stopped, then the result is moved to the Trash.": "Eine Zusammenfassung wird gerade erstellt. Sie wird gestoppt, dann wird das Ergebnis in den Papierkorb gelegt.",
        "The LLM’s answer could not be read in %d place, so the summary may miss a part of the recording.": "Die Antwort des LLM konnte an %d Stelle nicht gelesen werden, daher fehlt in der Zusammenfassung eventuell ein Teil der Aufnahme.",
        "The LLM’s answer could not be read in %d places, so the summary may miss parts of the recording.": "Die Antwort des LLM konnte an %d Stellen nicht gelesen werden, daher fehlen in der Zusammenfassung eventuell Teile der Aufnahme.",
        "The LLM’s answer could not be read, so no summary was made.": "Die Antwort des LLM konnte nicht gelesen werden, daher wurde keine Zusammenfassung erstellt.",
        "There is no text to summarize.": "Es gibt keinen Text zum Zusammenfassen.",
    ]
}
