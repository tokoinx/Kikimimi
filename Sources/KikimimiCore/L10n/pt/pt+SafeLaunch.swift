// ポルトガル語 の表のうち、安全な起動 (前の起動が終わりまで行かなかった時の窓) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ptSafeLaunch: [String: String] = [
        "Kikimimi did not finish starting last time": "O Kikimimi não terminou de iniciar da última vez",
        "Your saved results have not been loaded yet. If one of them is the cause, you can open Kikimimi without loading them and look at the files in Finder.": "Os resultados salvos ainda não foram carregados. Se um deles for a causa, você pode abrir o Kikimimi sem carregá-los e verificar os arquivos no Finder.",
        "Kikimimi stopped while reading one saved result. You can set that result aside and load the rest. Its file is kept in its folder as “document.unreadable-…”.": "O Kikimimi parou enquanto lia um resultado salvo. Você pode deixar esse resultado de lado e carregar o restante. O arquivo dele é mantido na pasta dele como “document.unreadable-…”.",
        "Load saved results": "Carregar resultados salvos",
        "Quit Kikimimi": "Sair do Kikimimi",
        "Open without loading": "Abrir sem carregar",
        "Set that result aside and load": "Deixar esse resultado de lado e carregar",
        "The result that was being read when Kikimimi stopped was set aside. Its file is kept in its folder as “document.unreadable-…”.": "O resultado que estava sendo lido quando o Kikimimi parou foi deixado de lado. O arquivo dele é mantido na pasta dele como “document.unreadable-…”.",
        "Saved results were not loaded this time. They will be loaded the next time you open Kikimimi.": "Desta vez, os resultados salvos não foram carregados. Eles serão carregados na próxima vez que você abrir o Kikimimi.",
    ]
}
