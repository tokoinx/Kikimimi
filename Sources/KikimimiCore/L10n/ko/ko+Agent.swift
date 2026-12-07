// 韓国語 の表のうち、チャットが頼んだ事をすぐ行う (agent): すぐ変えるのスイッチ・札の「元に戻した」・チャットの窓の説明 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let koAgent: [String: String] = [
        "After reading pages, changes are confirmed first.": "페이지를 읽은 뒤에는 바꾸기 전에 먼저 확인합니다.",
        "Do what I ask right away": "요청한 일을 바로 실행",
        "Undone": "되돌림",
    ]
}
