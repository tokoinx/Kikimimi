// インドネシア語 の表のうち、安全な起動 (前の起動が終わりまで行かなかった時の窓) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let idSafeLaunch: [String: String] = [
        "Kikimimi did not finish starting last time": "Kikimimi tidak selesai dimulai terakhir kali",
        "Your saved results have not been loaded yet. If one of them is the cause, you can open Kikimimi without loading them and look at the files in Finder.": "Hasil tersimpan belum dimuat. Jika salah satunya penyebabnya, Anda dapat membuka Kikimimi tanpa memuatnya dan memeriksa berkasnya di Finder.",
        "Kikimimi stopped while reading one saved result. You can set that result aside and load the rest. Its file is kept in its folder as “document.unreadable-…”.": "Kikimimi berhenti saat membaca satu hasil tersimpan. Anda dapat menyisihkan hasil itu dan memuat sisanya. Berkasnya disimpan di foldernya sebagai “document.unreadable-…”.",
        "Load saved results": "Muat hasil tersimpan",
        "Quit Kikimimi": "Keluar dari Kikimimi",
        "Open without loading": "Buka tanpa memuat",
        "Set that result aside and load": "Sisihkan hasil itu lalu muat",
        "The result that was being read when Kikimimi stopped was set aside. Its file is kept in its folder as “document.unreadable-…”.": "Hasil yang sedang dibaca saat Kikimimi berhenti telah disisihkan. Berkasnya disimpan di foldernya sebagai “document.unreadable-…”.",
        "Saved results were not loaded this time. They will be loaded the next time you open Kikimimi.": "Kali ini hasil tersimpan tidak dimuat. Hasil akan dimuat saat Anda membuka Kikimimi lagi.",
    ]
}
