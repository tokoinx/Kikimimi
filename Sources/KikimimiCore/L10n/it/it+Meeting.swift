// イタリア語 の表のうち、オンライン会議の音: 会議・この Mac の音の録音の入口・録音中の帯・許可と途中で止まった時の知らせの文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let itMeeting: [String: String] = [
        "Get the consent of the other people before you record them.": "Ottieni il consenso delle altre persone prima di registrarle.",
        "Kikimimi is not allowed to record this Mac’s sound. In System Settings › Privacy & Security › Screen & System Audio Recording, allow Kikimimi, then open Kikimimi again.": "Kikimimi non ha il permesso di registrare il suono di questo Mac. In Impostazioni di Sistema › Privacy e sicurezza › Registrazione schermo e audio di sistema, consenti Kikimimi, poi riapri Kikimimi.",
        "No display was found to record this Mac’s sound from.": "Non è stato trovato alcuno schermo da cui registrare il suono di questo Mac.",
        "Open System Settings": "Apri Impostazioni di Sistema",
        "Record a meeting": "Registra una riunione",
        "Record a meeting (microphone and this Mac’s sound)": "Registra una riunione (microfono e suono di questo Mac)",
        "Record this Mac’s sound only": "Registra solo il suono di questo Mac",
        "Recording stopped because this Mac’s sound stopped. The recording so far will be transcribed. (%@)": "La registrazione si è interrotta perché il suono di questo Mac si è fermato. Verrà trascritta la registrazione fin qui. (%@)",
        "Recording the microphone and this Mac’s sound": "Registrazione del microfono e del suono di questo Mac",
        "Recording this Mac’s sound": "Registrazione del suono di questo Mac",
        "This Mac’s sound stopped partway. The microphone is still being recorded.": "Il suono di questo Mac si è fermato a metà. Il microfono continua a essere registrato.",
        "This Mac’s sound stopped.": "Il suono di questo Mac si è fermato.",
    ]
}
