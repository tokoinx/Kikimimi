// 韓国語 の表のうち、チャットが頼んだ設定をすぐ変える (agent): すぐ変えるのスイッチ・札の「元に戻した」・チャットの窓の説明 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let koAgent: [String: String] = [
        "After reading pages, changes are confirmed first.": "페이지를 읽은 뒤에는 바꾸기 전에 먼저 확인합니다.",
        "Apply requested settings right away": "요청한 설정을 바로 적용",
        "Ask about Kikimimi, or ask it to change a setting. When you ask, settings change right away. You can undo with “Undo”.": "Kikimimi에 대해 묻거나 설정 변경을 부탁할 수 있습니다. 부탁하면 설정이 바로 바뀝니다. “실행 취소”로 되돌릴 수 있습니다.",
        "The LLM runs on this Mac. When you ask, settings change right away. You can undo with “Undo”.": "LLM은 이 Mac에서 실행됩니다. 부탁하면 설정이 바로 바뀝니다. “실행 취소”로 되돌릴 수 있습니다.",
        "Undone": "되돌림",
    ]
}
