// 中国語 の表のうち、チャットが頼んだ設定をすぐ変える (agent): すぐ変えるのスイッチ・札の「元に戻した」・チャットの窓の説明 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let zhAgent: [String: String] = [
        "After reading pages, changes are confirmed first.": "读取网页后，会先确认再更改。",
        "Apply requested settings right away": "立即应用请求的设置",
        "Ask about Kikimimi, or ask it to change a setting. When you ask, settings change right away. You can undo with “Undo”.": "可以询问 Kikimimi 的相关问题，或请它更改设置。提出请求后，设置会立即更改。可以用“撤销”恢复。",
        "The LLM runs on this Mac. When you ask, settings change right away. You can undo with “Undo”.": "LLM 在这台 Mac 上运行。提出请求后，设置会立即更改。可以用“撤销”恢复。",
        "Undone": "已撤销",
    ]
}
