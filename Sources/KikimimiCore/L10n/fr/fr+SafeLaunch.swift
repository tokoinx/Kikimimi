// フランス語 の表のうち、安全な起動 (前の起動が終わりまで行かなかった時の窓) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let frSafeLaunch: [String: String] = [
        "Kikimimi did not finish starting last time": "Kikimimi n’a pas fini de démarrer la dernière fois",
        "Your saved results have not been loaded yet. If one of them is the cause, you can open Kikimimi without loading them and look at the files in Finder.": "Les résultats enregistrés n’ont pas encore été chargés. Si l’un d’eux est en cause, vous pouvez ouvrir Kikimimi sans les charger et examiner les fichiers dans le Finder.",
        "Kikimimi stopped while reading one saved result. You can set that result aside and load the rest. Its file is kept in its folder as “document.unreadable-…”.": "Kikimimi s’est arrêté pendant la lecture d’un résultat enregistré. Vous pouvez mettre ce résultat de côté et charger les autres. Son fichier est conservé dans son dossier sous le nom « document.unreadable-… ».",
        "Load saved results": "Charger les résultats enregistrés",
        "Quit Kikimimi": "Quitter Kikimimi",
        "Open without loading": "Ouvrir sans charger",
        "Set that result aside and load": "Mettre ce résultat de côté et charger",
        "The result that was being read when Kikimimi stopped was set aside. Its file is kept in its folder as “document.unreadable-…”.": "Le résultat en cours de lecture lorsque Kikimimi s’est arrêté a été mis de côté. Son fichier est conservé dans son dossier sous le nom « document.unreadable-… ».",
        "Saved results were not loaded this time. They will be loaded the next time you open Kikimimi.": "Les résultats enregistrés n’ont pas été chargés cette fois-ci. Ils le seront à la prochaine ouverture de Kikimimi.",
    ]
}
