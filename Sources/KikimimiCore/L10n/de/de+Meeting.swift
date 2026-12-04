// ドイツ語 の表のうち、オンライン会議の音: 会議・この Mac の音の録音の入口・録音中の帯・許可と途中で止まった時の知らせの文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let deMeeting: [String: String] = [
        "Get the consent of the other people before you record them.": "Hole die Zustimmung der anderen ein, bevor du sie aufnimmst.",
        "Kikimimi is not allowed to record this Mac’s sound. In System Settings › Privacy & Security › Screen & System Audio Recording, allow Kikimimi, then open Kikimimi again.": "Kikimimi darf den Ton dieses Mac nicht aufnehmen. Erlaube Kikimimi unter Systemeinstellungen › Datenschutz & Sicherheit › Bildschirm- & System-Audioaufnahme und öffne Kikimimi dann erneut.",
        "No display was found to record this Mac’s sound from.": "Es wurde kein Bildschirm gefunden, über den der Ton dieses Mac aufgenommen werden kann.",
        "Open System Settings": "Systemeinstellungen öffnen",
        "Record a meeting": "Besprechung aufnehmen",
        "Record a meeting (microphone and this Mac’s sound)": "Besprechung aufnehmen (Mikrofon und Ton dieses Mac)",
        "Record this Mac’s sound only": "Nur den Ton dieses Mac aufnehmen",
        "Recording stopped because this Mac’s sound stopped. The recording so far will be transcribed. (%@)": "Die Aufnahme wurde beendet, weil der Ton dieses Mac gestoppt hat. Die bisherige Aufnahme wird transkribiert. (%@)",
        "Recording the microphone and this Mac’s sound": "Mikrofon und Ton dieses Mac werden aufgenommen",
        "Recording this Mac’s sound": "Ton dieses Mac wird aufgenommen",
        "This Mac’s sound stopped partway. The microphone is still being recorded.": "Der Ton dieses Mac hat unterwegs gestoppt. Das Mikrofon wird weiter aufgenommen.",
        "This Mac’s sound stopped.": "Der Ton dieses Mac hat gestoppt.",
    ]
}
