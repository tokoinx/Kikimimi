// ロシア語 の表のうち、チャットが頼んだ設定をすぐ変える (agent): すぐ変えるのスイッチ・札の「元に戻した」・チャットの窓の説明 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ruAgent: [String: String] = [
        "After reading pages, changes are confirmed first.": "После чтения страниц изменения сначала подтверждаются.",
        "Apply requested settings right away": "Сразу применять запрошенные настройки",
        "Ask about Kikimimi, or ask it to change a setting. When you ask, settings change right away. You can undo with “Undo”.": "Спрашивайте о Kikimimi или просите изменить настройку. Когда вы просите, настройка меняется сразу. Вернуть можно кнопкой «Отменить».",
        "The LLM runs on this Mac. When you ask, settings change right away. You can undo with “Undo”.": "LLM работает на этом Mac. Когда вы просите, настройка меняется сразу. Вернуть можно кнопкой «Отменить».",
        "Undone": "Отменено",
    ]
}
