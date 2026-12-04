// スペイン語 の表のうち、オンライン会議の音: 会議・この Mac の音の録音の入口・録音中の帯・許可と途中で止まった時の知らせの文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let esMeeting: [String: String] = [
        "Get the consent of the other people before you record them.": "Obtén el consentimiento de las otras personas antes de grabarlas.",
        "Kikimimi is not allowed to record this Mac’s sound. In System Settings › Privacy & Security › Screen & System Audio Recording, allow Kikimimi, then open Kikimimi again.": "Kikimimi no tiene permiso para grabar el sonido de este Mac. En Ajustes del Sistema › Privacidad y seguridad › Grabación de pantalla y audio del sistema, permite Kikimimi y vuelve a abrir Kikimimi.",
        "No display was found to record this Mac’s sound from.": "No se encontró ninguna pantalla desde la que grabar el sonido de este Mac.",
        "Open System Settings": "Abrir Ajustes del Sistema",
        "Record a meeting": "Grabar una reunión",
        "Record a meeting (microphone and this Mac’s sound)": "Grabar una reunión (micrófono y sonido de este Mac)",
        "Record this Mac’s sound only": "Grabar solo el sonido de este Mac",
        "Recording stopped because this Mac’s sound stopped. The recording so far will be transcribed. (%@)": "La grabación se detuvo porque el sonido de este Mac se detuvo. Se transcribirá lo grabado hasta ahora. (%@)",
        "Recording the microphone and this Mac’s sound": "Grabando el micrófono y el sonido de este Mac",
        "Recording this Mac’s sound": "Grabando el sonido de este Mac",
        "This Mac’s sound stopped partway. The microphone is still being recorded.": "El sonido de este Mac se detuvo a mitad. El micrófono se sigue grabando.",
        "This Mac’s sound stopped.": "El sonido de este Mac se detuvo.",
    ]
}
