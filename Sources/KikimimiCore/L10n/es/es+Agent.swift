// スペイン語 の表のうち、チャットが頼んだ事をすぐ行う (agent): すぐ変えるのスイッチ・札の「元に戻した」・チャットの窓の説明 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let esAgent: [String: String] = [
        "After reading pages, changes are confirmed first.": "Después de leer páginas, los cambios se confirman primero.",
        "Do what I ask right away": "Hacer de inmediato lo que pido",
        "Undone": "Deshecho",
    ]
}
