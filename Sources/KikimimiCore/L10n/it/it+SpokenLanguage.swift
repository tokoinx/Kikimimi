// イタリア語 の表のうち、話している言語の判定: 設定の言語と違うようだという知らせと、言語の詳しい表示 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let itSpokenLanguage: [String: String] = [
        "This recording sounds like %1$@. It is being transcribed as “%2$@”.": "Questa registrazione sembra in %1$@. Viene trascritta come “%2$@”.",
        "This recording sounds like %1$@. It was transcribed as “%2$@”.": "Questa registrazione sembra in %1$@. È stata trascritta come “%2$@”.",
        "Your language setting was not changed. You can transcribe it again in the detected language; the current result stays.": "L’impostazione della lingua non è stata cambiata. Puoi trascriverla di nuovo nella lingua rilevata; il risultato attuale resta.",
        "Transcribe again in %@": "Trascrivi di nuovo in %@",
        "Stop and transcribe again in %@": "Interrompi e trascrivi di nuovo in %@",
        "Transcribe again with Auto-detect": "Trascrivi di nuovo con il rilevamento automatico",
        "Stop and transcribe again with Auto-detect": "Interrompi e trascrivi di nuovo con il rilevamento automatico",
        "Decided from the audio: %@": "Determinata dall’audio: %@",
        "Languages alternate: %@": "Le lingue si alternano: %@",
        "Could not decide from the audio": "Impossibile determinarla dall’audio",
        "No speech was found": "Nessun parlato trovato",
        "Not checked (the recording is short)": "Non controllato (la registrazione è breve)",
        "Not checked (no VAD)": "Non controllato (senza VAD)",
        "Not checked": "Non controllato",
        "Setting: %@": "Impostazione: %@",
        "Transcribed as: %@": "Trascritto come: %@",
        "Raw model probability (not a calibrated confidence)": "Probabilità grezza del modello (non una confidenza calibrata)",
        "Parts of the audio that were checked": "Parti dell’audio controllate",
        "%d ms": "%d ms",
        "Language details": "Dettagli della lingua",
    ]
}
