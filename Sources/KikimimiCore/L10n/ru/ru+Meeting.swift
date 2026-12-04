// ロシア語 の表のうち、オンライン会議の音: 会議・この Mac の音の録音の入口・録音中の帯・許可と途中で止まった時の知らせの文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let ruMeeting: [String: String] = [
        "Get the consent of the other people before you record them.": "Получите согласие других людей, прежде чем записывать их.",
        "Kikimimi is not allowed to record this Mac’s sound. In System Settings › Privacy & Security › Screen & System Audio Recording, allow Kikimimi, then open Kikimimi again.": "У Kikimimi нет разрешения записывать звук этого Mac. В Системных настройках › Конфиденциальность и безопасность › Запись экрана и системного аудио разрешите Kikimimi, затем снова откройте Kikimimi.",
        "No display was found to record this Mac’s sound from.": "Не найден дисплей, с которого можно записать звук этого Mac.",
        "Open System Settings": "Открыть Системные настройки",
        "Record a meeting": "Записать встречу",
        "Record a meeting (microphone and this Mac’s sound)": "Записать встречу (микрофон и звук этого Mac)",
        "Record this Mac’s sound only": "Записывать только звук этого Mac",
        "Recording stopped because this Mac’s sound stopped. The recording so far will be transcribed. (%@)": "Запись остановлена, потому что звук этого Mac прервался. Записанное до этого момента будет расшифровано. (%@)",
        "Recording the microphone and this Mac’s sound": "Идёт запись микрофона и звука этого Mac",
        "Recording this Mac’s sound": "Идёт запись звука этого Mac",
        "This Mac’s sound stopped partway. The microphone is still being recorded.": "Звук этого Mac прервался. Микрофон продолжает записываться.",
        "This Mac’s sound stopped.": "Звук этого Mac прервался.",
    ]
}
