// インドネシア語 の表のうち、要約とチャプター (Outliner・OutlinePane・要約の仕事の知らせ) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let idOutline: [String: String] = [
        "Summary": "Ringkasan",
        "Summary (.md)": "Ringkasan (.md)",
        "Key points": "Poin utama",
        "Chapters": "Bab",
        "Make a summary": "Buat ringkasan",
        "Make again": "Buat ulang",
        "A summary and chapters are made by the LLM on your Mac. Each point shows the line it comes from.": "Ringkasan dan bab dibuat oleh LLM di Mac Anda. Setiap poin menunjukkan baris asalnya.",
        "Show a summary and chapters on the right, made by the LLM on your Mac (click a point to see the line it comes from)": "Tampilkan ringkasan dan bab di sebelah kanan, dibuat oleh LLM di Mac Anda (klik poin untuk melihat baris asalnya)",
        "Show the line this comes from (%@)": "Tampilkan baris asal poin ini (%@)",
        "Show the line where this chapter starts (%@)": "Tampilkan baris awal bab ini (%@)",
        "Key point: %@": "Poin utama: %@",
        "Chapter at %1$@: %2$@": "Bab pada %1$@: %2$@",
        "Made with %1$@ · %2$@": "Dibuat dengan %1$@ · %2$@",
        "Copy the summary as Markdown text": "Salin ringkasan sebagai teks Markdown",
        "Summarizing…": "Membuat ringkasan…",
        "Summarizing… (loading the LLM)": "Membuat ringkasan… (memuat LLM)",
        "Summarizing %1$d/%2$d": "Membuat ringkasan %1$d/%2$d",
        "Could not summarize: %@": "Tidak dapat membuat ringkasan: %@",
        "Making the summary was canceled. The previous summary is kept.": "Pembuatan ringkasan dibatalkan. Ringkasan sebelumnya tetap disimpan.",
        "Making a summary needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "Membuat ringkasan memerlukan LLM lokal “%@”. Unduh di tab “Audit & terjemahan” di Pengaturan.",
        "A summary is being made. It will be stopped, then the result is removed from the list.": "Ringkasan sedang dibuat. Pembuatan akan dihentikan, lalu hasilnya dihapus dari daftar.",
        "A summary is being made. It will be stopped, then the result is moved to the Trash.": "Ringkasan sedang dibuat. Pembuatan akan dihentikan, lalu hasilnya dipindahkan ke Sampah.",
        "The LLM’s answer could not be read in %d place, so the summary may miss a part of the recording.": "Jawaban LLM tidak dapat dibaca di %d tempat, jadi ringkasan mungkin tidak memuat sebagian rekaman.",
        "The LLM’s answer could not be read in %d places, so the summary may miss parts of the recording.": "Jawaban LLM tidak dapat dibaca di %d tempat, jadi ringkasan mungkin tidak memuat beberapa bagian rekaman.",
        "The LLM’s answer could not be read, so no summary was made.": "Jawaban LLM tidak dapat dibaca, jadi ringkasan tidak dibuat.",
        "There is no text to summarize.": "Tidak ada teks untuk diringkas.",
    ]
}
