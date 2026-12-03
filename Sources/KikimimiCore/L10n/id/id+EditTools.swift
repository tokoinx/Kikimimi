// インドネシア語 の表のうち、すべて置き換える・行の色の印 (ハイライト)・ハイライトの書き出し (ReplaceSheet・EditToolsMenu・行の右クリック・LineMark) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let idEditTools: [String: String] = [
        "Yellow": "Kuning",
        "Green": "Hijau",
        "Blue": "Biru",
        "Pink": "Merah muda",
        "Replace all": "Ganti semua",
        "Replace all…": "Ganti semua…",
        "Find": "Cari",
        "Replace with": "Ganti dengan",
        "Match case": "Cocokkan huruf besar/kecil",
        "%d line is left as it is: replacing would make it empty or too long.": "%d baris dibiarkan apa adanya: penggantian akan membuatnya kosong atau terlalu panjang.",
        "%d lines are left as they are: replacing would make them empty or too long.": "%d baris dibiarkan apa adanya: penggantian akan membuatnya kosong atau terlalu panjang.",
        "Replacing removes the translations of the changed lines. To translate them again, use “%@”.": "Penggantian menghapus terjemahan baris yang diubah. Untuk menerjemahkannya lagi, gunakan “%@”.",
        "Replace": "Ganti",
        "%1$@ in %2$@": "%1$@ dalam %2$@",
        "%d place": "%d tempat",
        "%d places": "%d tempat",
        "%d line": "%d baris",
        "%d lines": "%d baris",
        "Replaced %1$@ in %2$@.": "%1$@ dalam %2$@ telah diganti.",
        "Undo the last replace": "Urungkan penggantian terakhir",
        "Show only highlighted lines": "Tampilkan hanya baris yang disorot",
        "Edit tools": "Alat pengeditan",
        "Replace all, and show only highlighted lines": "Ganti semua, dan tampilkan hanya baris yang disorot",
        "No highlighted lines. Right-click a line and choose “Highlight” to mark it.": "Tidak ada baris yang disorot. Klik kanan sebuah baris dan pilih “Sorot” untuk menandainya.",
        "Highlighted: %@": "Disorot: %@",
        "Highlight": "Sorot",
        "Remove highlight": "Hapus sorotan",
        "Highlights (.md)": "Sorotan (.md)",
    ]
}
