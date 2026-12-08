// 日本語の表: 話している言語の判定 (Decision Engine の段 1A): 結果の画面の、設定の言語と違うようだという知らせと、
// 言語の詳しい表示 ((i) のボタンとポップオーバー)。鍵 = 英語、値 = 日本語。
extension JA {
    static let spokenLanguage: [String: String] = [
        "This recording sounds like %1$@. It is being transcribed as “%2$@”.": "この音声は%1$@のようです。今は「%2$@」として文字にしています。",
        "This recording sounds like %1$@. It was transcribed as “%2$@”.": "この音声は%1$@のようです。「%2$@」として文字にしました。",
        "Your language setting was not changed. You can transcribe it again in the detected language; the current result stays.": "設定の言語は変えていません。見つけた言語で文字にし直せます。今の結果は残ります。",
        "Transcribe again in %@": "%@で文字にし直す",
        "Stop and transcribe again in %@": "止めて、%@で文字にし直す",
        "Transcribe again with Auto-detect": "自動判定で文字にし直す",
        "Stop and transcribe again with Auto-detect": "止めて、自動判定で文字にし直す",
        "Decided from the audio: %@": "音から決めた言語: %@",
        "Languages alternate: %@": "言語が入れ替わっています: %@",
        "Could not decide from the audio": "音からは決められませんでした",
        "No speech was found": "発話が見つかりませんでした",
        "Not checked (the recording is short)": "確かめていません (短い録音)",
        "Not checked (no VAD)": "確かめていません (VAD なし)",
        "Not checked": "確かめていません",
        "Setting: %@": "設定: %@",
        "Transcribed as: %@": "文字にした言語: %@",
        "Raw model probability (not a calibrated confidence)": "モデルの生の確率 (確かめた自信の値ではありません)",
        "Parts of the audio that were checked": "確かめた音の所",
        "%d ms": "%d ms",
        "Language details": "言語の詳しい表示",
    ]
}
