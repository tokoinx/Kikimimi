// インドネシア語 の表のうち、話している言語の判定: 設定の言語と違うようだという知らせと、言語の詳しい表示 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let idSpokenLanguage: [String: String] = [
        "This recording sounds like %1$@. It is being transcribed as “%2$@”.": "Rekaman ini tampaknya berbahasa %1$@. Sedang ditranskripsikan sebagai “%2$@”.",
        "This recording sounds like %1$@. It was transcribed as “%2$@”.": "Rekaman ini tampaknya berbahasa %1$@. Sudah ditranskripsikan sebagai “%2$@”.",
        "Your language setting was not changed. You can transcribe it again in the detected language; the current result stays.": "Pengaturan bahasa tidak diubah. Anda dapat mentranskripsikannya lagi dalam bahasa yang terdeteksi; hasil saat ini tetap ada.",
        "Transcribe again in %@": "Transkripsikan lagi dalam %@",
        "Stop and transcribe again in %@": "Hentikan dan transkripsikan lagi dalam %@",
        "Transcribe again with Auto-detect": "Transkripsikan lagi dengan deteksi otomatis",
        "Stop and transcribe again with Auto-detect": "Hentikan dan transkripsikan lagi dengan deteksi otomatis",
        "Decided from the audio: %@": "Ditentukan dari audio: %@",
        "Languages alternate: %@": "Bahasa bergantian: %@",
        "Could not decide from the audio": "Tidak dapat ditentukan dari audio",
        "No speech was found": "Tidak ditemukan ucapan",
        "Not checked (the recording is short)": "Tidak diperiksa (rekamannya pendek)",
        "Not checked (no VAD)": "Tidak diperiksa (tanpa VAD)",
        "Not checked": "Tidak diperiksa",
        "Setting: %@": "Pengaturan: %@",
        "Transcribed as: %@": "Ditranskripsikan sebagai: %@",
        "Raw model probability (not a calibrated confidence)": "Probabilitas mentah model (bukan keyakinan yang dikalibrasi)",
        "Parts of the audio that were checked": "Bagian audio yang diperiksa",
        "%d ms": "%d md",
        "Language details": "Detail bahasa",
    ]
}
