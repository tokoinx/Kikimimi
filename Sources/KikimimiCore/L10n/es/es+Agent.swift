// スペイン語 の表のうち、チャットが頼んだ設定をすぐ変える (agent): すぐ変えるのスイッチ・札の「元に戻した」・チャットの窓の説明 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let esAgent: [String: String] = [
        "After reading pages, changes are confirmed first.": "Después de leer páginas, los cambios se confirman primero.",
        "Apply requested settings right away": "Aplicar de inmediato los ajustes pedidos",
        "Ask about Kikimimi, or ask it to change a setting. When you ask, settings change right away. You can undo with “Undo”.": "Pregunta sobre Kikimimi o pídele que cambie un ajuste. Cuando lo pides, el ajuste cambia de inmediato. Puedes deshacerlo con “Deshacer”.",
        "The LLM runs on this Mac. When you ask, settings change right away. You can undo with “Undo”.": "El LLM se ejecuta en este Mac. Cuando lo pides, el ajuste cambia de inmediato. Puedes deshacerlo con “Deshacer”.",
        "Undone": "Deshecho",
    ]
}
