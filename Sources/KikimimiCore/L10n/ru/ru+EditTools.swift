// ロシア語 の表のうち、すべて置き換える・行の色の印 (ハイライト)・ハイライトの書き出し (ReplaceSheet・EditToolsMenu・行の右クリック・LineMark) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ruEditTools: [String: String] = [
        "Yellow": "Жёлтый",
        "Green": "Зелёный",
        "Blue": "Синий",
        "Pink": "Розовый",
        "Replace all": "Заменить все",
        "Replace all…": "Заменить все…",
        "Find": "Найти",
        "Replace with": "Заменить на",
        "Match case": "С учетом регистра",
        "%d line is left as it is: replacing would make it empty or too long.": "Строк оставлено без изменений: %d — после замены они стали бы пустыми или слишком длинными.",
        "%d lines are left as they are: replacing would make them empty or too long.": "Строк оставлено без изменений: %d — после замены они стали бы пустыми или слишком длинными.",
        "Replacing removes the translations of the changed lines. To translate them again, use “%@”.": "Замена удаляет переводы измененных строк. Чтобы перевести их снова, используйте «%@».",
        "Replace": "Заменить",
        "%1$@ in %2$@": "%1$@, %2$@",
        "%d place": "Мест: %d",
        "%d places": "Мест: %d",
        "%d line": "Строк: %d",
        "%d lines": "Строк: %d",
        "Replaced %1$@ in %2$@.": "Замена выполнена — %1$@, %2$@.",
        "Undo the last replace": "Отменить последнюю замену",
        "Show only highlighted lines": "Показывать только выделенные строки",
        "Edit tools": "Инструменты правки",
        "Replace all, and show only highlighted lines": "Заменить все и показывать только выделенные строки",
        "No highlighted lines. Right-click a line and choose “Highlight” to mark it.": "Нет выделенных строк. Щелкните строку правой кнопкой мыши и выберите «Выделить», чтобы отметить ее.",
        "Highlighted: %@": "Выделено: %@",
        "Highlight": "Выделить",
        "Remove highlight": "Снять выделение",
        "Highlights (.md)": "Выделенное (.md)",
    ]
}
