// ポルトガル語 (ブラジル) の表のうち、話している言語の判定: 設定の言語と違うようだという知らせと、言語の詳しい表示 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ptSpokenLanguage: [String: String] = [
        "This recording sounds like %1$@. It is being transcribed as “%2$@”.": "Esta gravação parece estar em %1$@. Ela está sendo transcrita como “%2$@”.",
        "This recording sounds like %1$@. It was transcribed as “%2$@”.": "Esta gravação parece estar em %1$@. Ela foi transcrita como “%2$@”.",
        "Your language setting was not changed. You can transcribe it again in the detected language; the current result stays.": "A configuração de idioma não foi alterada. Você pode transcrevê-la novamente no idioma detectado; o resultado atual é mantido.",
        "Transcribe again in %@": "Transcrever novamente em %@",
        "Stop and transcribe again in %@": "Parar e transcrever novamente em %@",
        "Transcribe again with Auto-detect": "Transcrever novamente com detecção automática",
        "Stop and transcribe again with Auto-detect": "Parar e transcrever novamente com detecção automática",
        "Decided from the audio: %@": "Determinado pelo áudio: %@",
        "Languages alternate: %@": "Os idiomas se alternam: %@",
        "Could not decide from the audio": "Não foi possível determinar pelo áudio",
        "No speech was found": "Nenhuma fala encontrada",
        "Not checked (the recording is short)": "Não verificado (a gravação é curta)",
        "Not checked (no VAD)": "Não verificado (sem VAD)",
        "Not checked": "Não verificado",
        "Setting: %@": "Configuração: %@",
        "Transcribed as: %@": "Transcrito como: %@",
        "Raw model probability (not a calibrated confidence)": "Probabilidade bruta do modelo (não é uma confiança calibrada)",
        "Parts of the audio that were checked": "Partes do áudio verificadas",
        "%d ms": "%d ms",
        "Language details": "Detalhes do idioma",
    ]
}
