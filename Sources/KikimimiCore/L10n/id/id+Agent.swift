// インドネシア語 の表のうち、チャットが頼んだ設定をすぐ変える (agent): すぐ変えるのスイッチ・札の「元に戻した」・チャットの窓の説明 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let idAgent: [String: String] = [
        "After reading pages, changes are confirmed first.": "Setelah membaca halaman, perubahan dikonfirmasi lebih dulu.",
        "Apply requested settings right away": "Terapkan langsung pengaturan yang diminta",
        "Ask about Kikimimi, or ask it to change a setting. When you ask, settings change right away. You can undo with “Undo”.": "Tanyakan tentang Kikimimi, atau minta mengubah pengaturan. Saat Anda meminta, pengaturan langsung berubah. Anda dapat membatalkannya dengan “Urungkan”.",
        "The LLM runs on this Mac. When you ask, settings change right away. You can undo with “Undo”.": "LLM berjalan di Mac ini. Saat Anda meminta, pengaturan langsung berubah. Anda dapat membatalkannya dengan “Urungkan”.",
        "Undone": "Diurungkan",
    ]
}
