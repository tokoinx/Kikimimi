// 中国語 の表のうち、チャットが頼んだ事をすぐ行う (agent): すぐ変えるのスイッチ・札の「元に戻した」・チャットの窓の説明 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let zhAgent: [String: String] = [
        "After reading pages, changes are confirmed first.": "读取网页后，会先确认再更改。",
        "Do what I ask right away": "立即执行我的请求",
        "Undone": "已撤销",
    ]
}
