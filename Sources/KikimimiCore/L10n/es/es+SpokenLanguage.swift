// スペイン語 の表のうち、話している言語の判定: 設定の言語と違うようだという知らせと、言語の詳しい表示 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let esSpokenLanguage: [String: String] = [
        "This recording sounds like %1$@. It is being transcribed as “%2$@”.": "Esta grabación parece estar en %1$@. Se está transcribiendo como “%2$@”.",
        "This recording sounds like %1$@. It was transcribed as “%2$@”.": "Esta grabación parece estar en %1$@. Se transcribió como “%2$@”.",
        "Your language setting was not changed. You can transcribe it again in the detected language; the current result stays.": "No se cambió el idioma de la configuración. Puedes transcribirla de nuevo en el idioma detectado; el resultado actual se conserva.",
        "Transcribe again in %@": "Transcribir de nuevo en %@",
        "Stop and transcribe again in %@": "Detener y transcribir de nuevo en %@",
        "Transcribe again with Auto-detect": "Transcribir de nuevo con detección automática",
        "Stop and transcribe again with Auto-detect": "Detener y transcribir de nuevo con detección automática",
        "Decided from the audio: %@": "Decidido a partir del audio: %@",
        "Languages alternate: %@": "Los idiomas se alternan: %@",
        "Could not decide from the audio": "No se pudo decidir a partir del audio",
        "No speech was found": "No se encontró habla",
        "Not checked (the recording is short)": "No comprobado (la grabación es corta)",
        "Not checked (no VAD)": "No comprobado (sin VAD)",
        "Not checked": "No comprobado",
        "Setting: %@": "Configuración: %@",
        "Transcribed as: %@": "Transcrito como: %@",
        "Raw model probability (not a calibrated confidence)": "Probabilidad bruta del modelo (no es una confianza calibrada)",
        "Parts of the audio that were checked": "Partes del audio comprobadas",
        "%d ms": "%d ms",
        "Language details": "Detalles del idioma",
    ]
}
