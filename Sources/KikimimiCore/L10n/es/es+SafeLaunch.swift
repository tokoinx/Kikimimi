// スペイン語 の表のうち、安全な起動 (前の起動が終わりまで行かなかった時の窓) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let esSafeLaunch: [String: String] = [
        "Kikimimi did not finish starting last time": "Kikimimi no terminó de iniciarse la última vez",
        "Your saved results have not been loaded yet. If one of them is the cause, you can open Kikimimi without loading them and look at the files in Finder.": "Los resultados guardados aún no se han cargado. Si uno de ellos es la causa, puedes abrir Kikimimi sin cargarlos y revisar los archivos en el Finder.",
        "Kikimimi stopped while reading one saved result. You can set that result aside and load the rest. Its file is kept in its folder as “document.unreadable-…”.": "Kikimimi se detuvo mientras leía un resultado guardado. Puedes apartar ese resultado y cargar el resto. Su archivo se conserva en su carpeta como “document.unreadable-…”.",
        "Load saved results": "Cargar resultados guardados",
        "Quit Kikimimi": "Salir de Kikimimi",
        "Open without loading": "Abrir sin cargar",
        "Set that result aside and load": "Apartar ese resultado y cargar",
        "The result that was being read when Kikimimi stopped was set aside. Its file is kept in its folder as “document.unreadable-…”.": "Se apartó el resultado que se estaba leyendo cuando Kikimimi se detuvo. Su archivo se conserva en su carpeta como “document.unreadable-…”.",
        "Saved results were not loaded this time. They will be loaded the next time you open Kikimimi.": "Esta vez no se cargaron los resultados guardados. Se cargarán la próxima vez que abras Kikimimi.",
    ]
}
