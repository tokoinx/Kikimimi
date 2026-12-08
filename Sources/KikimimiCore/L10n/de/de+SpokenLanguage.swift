// ドイツ語 の表のうち、話している言語の判定: 設定の言語と違うようだという知らせと、言語の詳しい表示 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let deSpokenLanguage: [String: String] = [
        "This recording sounds like %1$@. It is being transcribed as “%2$@”.": "Diese Aufnahme klingt nach %1$@. Sie wird als „%2$@“ transkribiert.",
        "This recording sounds like %1$@. It was transcribed as “%2$@”.": "Diese Aufnahme klingt nach %1$@. Sie wurde als „%2$@“ transkribiert.",
        "Your language setting was not changed. You can transcribe it again in the detected language; the current result stays.": "Deine Spracheinstellung wurde nicht geändert. Du kannst sie in der erkannten Sprache erneut transkribieren; das aktuelle Ergebnis bleibt erhalten.",
        "Transcribe again in %@": "Erneut auf %@ transkribieren",
        "Stop and transcribe again in %@": "Stoppen und erneut auf %@ transkribieren",
        "Transcribe again with Auto-detect": "Erneut mit automatischer Erkennung transkribieren",
        "Stop and transcribe again with Auto-detect": "Stoppen und erneut mit automatischer Erkennung transkribieren",
        "Decided from the audio: %@": "Aus dem Audio bestimmt: %@",
        "Languages alternate: %@": "Sprachen wechseln sich ab: %@",
        "Could not decide from the audio": "Aus dem Audio nicht bestimmbar",
        "No speech was found": "Keine Sprache gefunden",
        "Not checked (the recording is short)": "Nicht geprüft (die Aufnahme ist kurz)",
        "Not checked (no VAD)": "Nicht geprüft (ohne VAD)",
        "Not checked": "Nicht geprüft",
        "Setting: %@": "Einstellung: %@",
        "Transcribed as: %@": "Transkribiert als: %@",
        "Raw model probability (not a calibrated confidence)": "Rohe Modellwahrscheinlichkeit (keine kalibrierte Konfidenz)",
        "Parts of the audio that were checked": "Geprüfte Teile des Audios",
        "%d ms": "%d ms",
        "Language details": "Sprachdetails",
    ]
}
