// 韓国語 の表のうち、結果ごとの訳す先: 結果の画面の「訳す先」のメニュー・翻訳のボタンと理由・設定の注記 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let koTarget: [String: String] = [
        "Change the usual language to translate into…": "기본 번역 언어 변경…",
        "Choose the language to translate this result into. The usual language is set in Settings.": "이 결과를 번역할 언어를 선택합니다. 기본 언어는 설정에서 정합니다.",
        "Everything is already translated into %@.": "이미 모두 %@로 번역되어 있습니다.",
        "This result is already in %@. Choose another language to translate it.": "이 결과는 이미 %@이므로 번역할 부분이 없습니다. 번역할 언어를 바꾸면 번역할 수 있습니다.",
        "Translate into: %@": "번역할 언어: %@",
        "Translate the rest to %@": "나머지를 %@로 번역",
        "Wait until the audit or translation finishes.": "검토 또는 번역이 끝날 때까지 기다려 주세요.",
        "When the download finishes, the file goes into this folder.": "다운로드가 끝나면 파일이 이 폴더에 들어갑니다.",
        "You can choose the language for each result with “Translate into” on the result screen.": "결과마다 번역할 언어는 결과 화면의 “번역할 언어”에서 선택할 수 있습니다.",
        "You cannot change the language to translate into during audit or translation. Wait until it finishes.": "검토 또는 번역 중에는 번역할 언어를 바꿀 수 없습니다. 끝날 때까지 기다려 주세요.",
    ]
}
