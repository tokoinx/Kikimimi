// ロシア語 の表のうち、話している言語の判定: 設定の言語と違うようだという知らせと、言語の詳しい表示 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ruSpokenLanguage: [String: String] = [
        "This recording sounds like %1$@. It is being transcribed as “%2$@”.": "Похоже, язык этой записи: %1$@. Сейчас она расшифровывается как «%2$@».",
        "This recording sounds like %1$@. It was transcribed as “%2$@”.": "Похоже, язык этой записи: %1$@. Она была расшифрована как «%2$@».",
        "Your language setting was not changed. You can transcribe it again in the detected language; the current result stays.": "Настройка языка не изменена. Можно расшифровать запись заново на найденном языке; текущий результат сохранится.",
        "Transcribe again in %@": "Расшифровать заново: %@",
        "Stop and transcribe again in %@": "Остановить и расшифровать заново: %@",
        "Transcribe again with Auto-detect": "Расшифровать заново с автоопределением",
        "Stop and transcribe again with Auto-detect": "Остановить и расшифровать заново с автоопределением",
        "Decided from the audio: %@": "Определено по звуку: %@",
        "Languages alternate: %@": "Языки чередуются: %@",
        "Could not decide from the audio": "Не удалось определить по звуку",
        "No speech was found": "Речь не найдена",
        "Not checked (the recording is short)": "Не проверено (запись короткая)",
        "Not checked (no VAD)": "Не проверено (без VAD)",
        "Not checked": "Не проверено",
        "Setting: %@": "Настройка: %@",
        "Transcribed as: %@": "Расшифровано как: %@",
        "Raw model probability (not a calibrated confidence)": "Необработанная вероятность модели (не откалиброванная уверенность)",
        "Parts of the audio that were checked": "Проверенные части записи",
        "%d ms": "%d мс",
        "Language details": "Сведения о языке",
    ]
}
