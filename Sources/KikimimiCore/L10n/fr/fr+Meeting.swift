// フランス語 の表のうち、オンライン会議の音: 会議・この Mac の音の録音の入口・録音中の帯・許可と途中で止まった時の知らせの文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let frMeeting: [String: String] = [
        "Get the consent of the other people before you record them.": "Obtenez le consentement des autres personnes avant de les enregistrer.",
        "Kikimimi is not allowed to record this Mac’s sound. In System Settings › Privacy & Security › Screen & System Audio Recording, allow Kikimimi, then open Kikimimi again.": "Kikimimi n’est pas autorisé à enregistrer le son de ce Mac. Dans Réglages Système › Confidentialité et sécurité › Enregistrement de l’écran et de l’audio du système, autorisez Kikimimi, puis rouvrez Kikimimi.",
        "No display was found to record this Mac’s sound from.": "Aucun écran n’a été trouvé pour enregistrer le son de ce Mac.",
        "Open System Settings": "Ouvrir Réglages Système",
        "Record a meeting": "Enregistrer une réunion",
        "Record a meeting (microphone and this Mac’s sound)": "Enregistrer une réunion (micro et son de ce Mac)",
        "Record this Mac’s sound only": "Enregistrer uniquement le son de ce Mac",
        "Recording stopped because this Mac’s sound stopped. The recording so far will be transcribed. (%@)": "L’enregistrement s’est arrêté, car le son de ce Mac s’est arrêté. L’enregistrement jusqu’ici sera transcrit. (%@)",
        "Recording the microphone and this Mac’s sound": "Enregistrement du micro et du son de ce Mac",
        "Recording this Mac’s sound": "Enregistrement du son de ce Mac",
        "This Mac’s sound stopped partway. The microphone is still being recorded.": "Le son de ce Mac s’est arrêté en cours de route. Le micro est toujours enregistré.",
        "This Mac’s sound stopped.": "Le son de ce Mac s’est arrêté.",
    ]
}
