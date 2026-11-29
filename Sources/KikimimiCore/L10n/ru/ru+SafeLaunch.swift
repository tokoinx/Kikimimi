// ロシア語 の表のうち、安全な起動 (前の起動が終わりまで行かなかった時の窓) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ruSafeLaunch: [String: String] = [
        "Kikimimi did not finish starting last time": "В прошлый раз Kikimimi не завершил запуск",
        "Your saved results have not been loaded yet. If one of them is the cause, you can open Kikimimi without loading them and look at the files in Finder.": "Сохранённые результаты ещё не загружены. Если причина в одном из них, можно открыть Kikimimi, не загружая их, и посмотреть файлы в Finder.",
        "Kikimimi stopped while reading one saved result. You can set that result aside and load the rest. Its file is kept in its folder as “document.unreadable-…”.": "Kikimimi остановился во время чтения одного сохранённого результата. Можно отложить этот результат и загрузить остальные. Его файл сохранится в его папке как «document.unreadable-…».",
        "Load saved results": "Загрузить сохранённые результаты",
        "Quit Kikimimi": "Завершить Kikimimi",
        "Open without loading": "Открыть без загрузки",
        "Set that result aside and load": "Отложить этот результат и загрузить",
        "The result that was being read when Kikimimi stopped was set aside. Its file is kept in its folder as “document.unreadable-…”.": "Результат, который читался, когда Kikimimi остановился, отложен. Его файл сохранён в его папке как «document.unreadable-…».",
        "Saved results were not loaded this time. They will be loaded the next time you open Kikimimi.": "В этот раз сохранённые результаты не загружены. Они загрузятся при следующем открытии Kikimimi.",
    ]
}
