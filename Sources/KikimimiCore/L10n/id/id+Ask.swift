// インドネシア語 の表のうち、文字起こしへの質問: 質問の欄 (AskPane)・答えの知らせ・書き出し (TranscriptQA・AppModel+Ask) の文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let idAsk: [String: String] = [
        "The transcript does not seem to say.": "Transkrip tampaknya tidak menyebutkannya.",
        "%d line could not be read.": "%d baris tidak dapat dibaca.",
        "%d lines could not be read.": "%d baris tidak dapat dibaca.",
        "Type a question.": "Ketik pertanyaan.",
        "There is no text to search for the answer.": "Tidak ada teks untuk mencari jawabannya.",
        "The LLM’s answer could not be read, so there is no answer.": "Jawaban LLM tidak dapat dibaca, jadi tidak ada jawaban.",
        "Answering questions needs the local LLM “%@”. Download it in the “Audit & translation” tab of Settings.": "Menjawab pertanyaan memerlukan LLM lokal “%@”. Unduh di tab “Audit & terjemahan” di Pengaturan.",
        "Could not answer: %@": "Tidak dapat menjawab: %@",
        "Questions and answers (.md)": "Pertanyaan dan jawaban (.md)",
        "Summary or questions": "Ringkasan atau pertanyaan",
        "Questions": "Pertanyaan",
        "Ask a question about this recording. The LLM on your Mac answers only from the transcript, and each point shows the lines it comes from.": "Ajukan pertanyaan tentang rekaman ini. LLM di Mac Anda hanya menjawab dari transkrip, dan setiap poin menunjukkan baris asalnya.",
        "Reading %1$d/%2$d": "Membaca %1$d/%2$d",
        "Ask about the transcript": "Tanyakan tentang transkrip",
        "Answers can be wrong. Press a time to check the line it comes from.": "Jawaban bisa salah. Tekan waktu untuk memeriksa baris asalnya.",
        "Question: %@": "Pertanyaan: %@",
        "Copy this answer as Markdown text": "Salin jawaban ini sebagai teks Markdown",
        "Delete this answer": "Hapus jawaban ini",
        "Answer: %@": "Jawaban: %@",
        "This line is no longer in the transcript": "Baris ini sudah tidak ada di transkrip",
        "This answer was stopped partway. Lines not read: %d.": "Jawaban ini dihentikan di tengah jalan. Baris yang belum dibaca: %d.",
        "Stop reading and keep the points found so far": "Berhenti membaca dan simpan poin yang ditemukan sejauh ini",
    ]
}
