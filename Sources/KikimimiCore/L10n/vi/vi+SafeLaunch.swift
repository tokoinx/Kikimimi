// ベトナム語 の表のうち、安全な起動 (前の起動が終わりまで行かなかった時の窓) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let viSafeLaunch: [String: String] = [
        "Kikimimi did not finish starting last time": "Lần trước Kikimimi chưa khởi động xong",
        "Your saved results have not been loaded yet. If one of them is the cause, you can open Kikimimi without loading them and look at the files in Finder.": "Các kết quả đã lưu chưa được tải. Nếu một trong số đó là nguyên nhân, bạn có thể mở Kikimimi mà không tải chúng và xem các tệp trong Finder.",
        "Kikimimi stopped while reading one saved result. You can set that result aside and load the rest. Its file is kept in its folder as “document.unreadable-…”.": "Kikimimi đã dừng khi đang đọc một kết quả đã lưu. Bạn có thể để riêng kết quả đó và tải các kết quả còn lại. Tệp của nó được giữ trong thư mục của nó với tên “document.unreadable-…”.",
        "Load saved results": "Tải các kết quả đã lưu",
        "Quit Kikimimi": "Thoát Kikimimi",
        "Open without loading": "Mở mà không tải",
        "Set that result aside and load": "Để riêng kết quả đó và tải",
        "The result that was being read when Kikimimi stopped was set aside. Its file is kept in its folder as “document.unreadable-…”.": "Kết quả đang được đọc khi Kikimimi dừng đã được để riêng. Tệp của nó được giữ trong thư mục của nó với tên “document.unreadable-…”.",
        "Saved results were not loaded this time. They will be loaded the next time you open Kikimimi.": "Lần này các kết quả đã lưu chưa được tải. Chúng sẽ được tải vào lần tới bạn mở Kikimimi.",
    ]
}
