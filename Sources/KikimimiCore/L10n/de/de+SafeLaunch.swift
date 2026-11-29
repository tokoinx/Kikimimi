// ドイツ語 の表のうち、安全な起動 (前の起動が終わりまで行かなかった時の窓) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let deSafeLaunch: [String: String] = [
        "Kikimimi did not finish starting last time": "Kikimimi wurde beim letzten Mal nicht fertig gestartet",
        "Your saved results have not been loaded yet. If one of them is the cause, you can open Kikimimi without loading them and look at the files in Finder.": "Die gespeicherten Ergebnisse wurden noch nicht geladen. Wenn eines davon die Ursache ist, kannst du Kikimimi öffnen, ohne sie zu laden, und die Dateien im Finder prüfen.",
        "Kikimimi stopped while reading one saved result. You can set that result aside and load the rest. Its file is kept in its folder as “document.unreadable-…”.": "Kikimimi wurde beim Lesen eines gespeicherten Ergebnisses beendet. Du kannst dieses Ergebnis beiseitelegen und die übrigen laden. Seine Datei bleibt in ihrem Ordner unter dem Namen „document.unreadable-…“.",
        "Load saved results": "Gespeicherte Ergebnisse laden",
        "Quit Kikimimi": "Kikimimi beenden",
        "Open without loading": "Öffnen, ohne zu laden",
        "Set that result aside and load": "Dieses Ergebnis beiseitelegen und laden",
        "The result that was being read when Kikimimi stopped was set aside. Its file is kept in its folder as “document.unreadable-…”.": "Das Ergebnis, das beim Beenden von Kikimimi gelesen wurde, wurde beiseitegelegt. Seine Datei liegt in ihrem Ordner unter dem Namen „document.unreadable-…“.",
        "Saved results were not loaded this time. They will be loaded the next time you open Kikimimi.": "Die gespeicherten Ergebnisse wurden diesmal nicht geladen. Sie werden beim nächsten Öffnen von Kikimimi geladen.",
    ]
}
