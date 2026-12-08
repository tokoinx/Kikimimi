// フランス語 の表のうち、話している言語の判定: 設定の言語と違うようだという知らせと、言語の詳しい表示 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let frSpokenLanguage: [String: String] = [
        "This recording sounds like %1$@. It is being transcribed as “%2$@”.": "Cet enregistrement semble être en %1$@. Il est transcrit comme « %2$@ ».",
        "This recording sounds like %1$@. It was transcribed as “%2$@”.": "Cet enregistrement semble être en %1$@. Il a été transcrit comme « %2$@ ».",
        "Your language setting was not changed. You can transcribe it again in the detected language; the current result stays.": "Le réglage de langue n’a pas été modifié. Vous pouvez le transcrire à nouveau dans la langue détectée ; le résultat actuel est conservé.",
        "Transcribe again in %@": "Transcrire à nouveau en %@",
        "Stop and transcribe again in %@": "Arrêter et transcrire à nouveau en %@",
        "Transcribe again with Auto-detect": "Transcrire à nouveau avec la détection automatique",
        "Stop and transcribe again with Auto-detect": "Arrêter et transcrire à nouveau avec la détection automatique",
        "Decided from the audio: %@": "Déterminée d’après l’audio : %@",
        "Languages alternate: %@": "Les langues alternent : %@",
        "Could not decide from the audio": "Impossible de déterminer d’après l’audio",
        "No speech was found": "Aucune parole trouvée",
        "Not checked (the recording is short)": "Non vérifié (l’enregistrement est court)",
        "Not checked (no VAD)": "Non vérifié (sans VAD)",
        "Not checked": "Non vérifié",
        "Setting: %@": "Réglage : %@",
        "Transcribed as: %@": "Transcrit comme : %@",
        "Raw model probability (not a calibrated confidence)": "Probabilité brute du modèle (pas une confiance calibrée)",
        "Parts of the audio that were checked": "Parties de l’audio vérifiées",
        "%d ms": "%d ms",
        "Language details": "Détails de la langue",
    ]
}
