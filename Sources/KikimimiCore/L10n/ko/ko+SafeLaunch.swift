// 韓国語 の表のうち、安全な起動 (前の起動が終わりまで行かなかった時の窓) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let koSafeLaunch: [String: String] = [
        "Kikimimi did not finish starting last time": "지난번에 Kikimimi가 시작을 마치지 못했습니다",
        "Your saved results have not been loaded yet. If one of them is the cause, you can open Kikimimi without loading them and look at the files in Finder.": "저장된 결과를 아직 불러오지 않았습니다. 그중 하나가 원인이라면, 불러오지 않고 Kikimimi를 열어 Finder에서 파일을 확인할 수 있습니다.",
        "Kikimimi stopped while reading one saved result. You can set that result aside and load the rest. Its file is kept in its folder as “document.unreadable-…”.": "Kikimimi가 저장된 결과 하나를 읽는 도중에 멈췄습니다. 그 결과를 따로 두고 나머지를 불러올 수 있습니다. 그 파일은 해당 폴더에 “document.unreadable-…”로 남겨 둡니다.",
        "Load saved results": "저장된 결과 불러오기",
        "Quit Kikimimi": "Kikimimi 종료",
        "Open without loading": "불러오지 않고 열기",
        "Set that result aside and load": "그 결과를 따로 두고 불러오기",
        "The result that was being read when Kikimimi stopped was set aside. Its file is kept in its folder as “document.unreadable-…”.": "Kikimimi가 멈췄을 때 읽고 있던 결과를 따로 두었습니다. 그 파일은 해당 폴더에 “document.unreadable-…”로 남아 있습니다.",
        "Saved results were not loaded this time. They will be loaded the next time you open Kikimimi.": "이번에는 저장된 결과를 불러오지 않았습니다. 다음에 Kikimimi를 열 때 불러옵니다.",
    ]
}
