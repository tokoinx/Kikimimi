// インドネシア語 の表のうち、話し声が在るのに文字にならなかった所の知らせ (結果の画面の上の帯) (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let idUntranscribed: [String: String] = [
        "Speech was found in %d place, but no text was written there.": "Ucapan ditemukan di %d tempat, tetapi tidak ada teks yang ditulis di sana.",
        "Speech was found in %d places, but no text was written there.": "Ucapan ditemukan di %d tempat, tetapi tidak ada teks yang ditulis di sana.",
        "About %d seconds of speech in total. Choose a time in “Go to a time” to jump there and listen. The result was not changed.": "Total sekitar %d detik ucapan. Pilih waktu di “Ke waktu” untuk melompat ke sana dan mendengarkan. Hasilnya tidak diubah.",
        "If Japanese and English are mixed, transcribing again with “Japanese + English” may write these parts.": "Jika bahasa Jepang dan Inggris bercampur, mentranskripsikan lagi dengan “Jepang + Inggris” dapat menulis bagian ini.",
        "Go to a time": "Ke waktu",
        "%1$@ (about %2$d seconds)": "%1$@ (sekitar %2$d detik)",
        "…and %d more": "…dan %d lagi",
    ]
}
