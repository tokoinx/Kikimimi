// イタリア語 の表のうち、安全な起動 (前の起動が終わりまで行かなかった時の窓) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let itSafeLaunch: [String: String] = [
        "Kikimimi did not finish starting last time": "L’ultima volta Kikimimi non ha completato l’avvio",
        "Your saved results have not been loaded yet. If one of them is the cause, you can open Kikimimi without loading them and look at the files in Finder.": "I risultati salvati non sono ancora stati caricati. Se uno di essi è la causa, puoi aprire Kikimimi senza caricarli e controllare i file nel Finder.",
        "Kikimimi stopped while reading one saved result. You can set that result aside and load the rest. Its file is kept in its folder as “document.unreadable-…”.": "Kikimimi si è fermato durante la lettura di un risultato salvato. Puoi mettere da parte quel risultato e caricare gli altri. Il suo file è conservato nella sua cartella come “document.unreadable-…”.",
        "Load saved results": "Carica i risultati salvati",
        "Quit Kikimimi": "Esci da Kikimimi",
        "Open without loading": "Apri senza caricare",
        "Set that result aside and load": "Metti da parte quel risultato e carica",
        "The result that was being read when Kikimimi stopped was set aside. Its file is kept in its folder as “document.unreadable-…”.": "Il risultato che si stava leggendo quando Kikimimi si è fermato è stato messo da parte. Il suo file è conservato nella sua cartella come “document.unreadable-…”.",
        "Saved results were not loaded this time. They will be loaded the next time you open Kikimimi.": "Questa volta i risultati salvati non sono stati caricati. Verranno caricati la prossima volta che apri Kikimimi.",
    ]
}
