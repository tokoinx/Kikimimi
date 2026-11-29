// 中国語 (簡体字) の表のうち、安全な起動 (前の起動が終わりまで行かなかった時の窓) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let zhSafeLaunch: [String: String] = [
        "Kikimimi did not finish starting last time": "Kikimimi 上次未能完成启动",
        "Your saved results have not been loaded yet. If one of them is the cause, you can open Kikimimi without loading them and look at the files in Finder.": "尚未载入已保存的结果。如果原因出在其中某个结果上，你可以不载入它们就打开 Kikimimi，并在访达中查看这些文件。",
        "Kikimimi stopped while reading one saved result. You can set that result aside and load the rest. Its file is kept in its folder as “document.unreadable-…”.": "Kikimimi 在读取一个已保存的结果时停止了。你可以把该结果放在一边，再载入其余的结果。它的文件会以“document.unreadable-…”为名保留在其文件夹中。",
        "Load saved results": "载入已保存的结果",
        "Quit Kikimimi": "退出 Kikimimi",
        "Open without loading": "打开但不载入",
        "Set that result aside and load": "把该结果放在一边并载入",
        "The result that was being read when Kikimimi stopped was set aside. Its file is kept in its folder as “document.unreadable-…”.": "已把 Kikimimi 停止时正在读取的结果放在一边。它的文件以“document.unreadable-…”为名保留在其文件夹中。",
        "Saved results were not loaded this time. They will be loaded the next time you open Kikimimi.": "本次未载入已保存的结果。下次打开 Kikimimi 时会载入它们。",
    ]
}
