// 韓国語 の表のうち、オンライン会議の音: 会議・この Mac の音の録音の入口・録音中の帯・許可と途中で止まった時の知らせの文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let koMeeting: [String: String] = [
        "Get the consent of the other people before you record them.": "녹음하기 전에 상대방의 동의를 받으세요.",
        "Kikimimi is not allowed to record this Mac’s sound. In System Settings › Privacy & Security › Screen & System Audio Recording, allow Kikimimi, then open Kikimimi again.": "Kikimimi에 이 Mac의 소리를 녹음할 권한이 없습니다. 시스템 설정 › 개인정보 보호 및 보안 › 화면 및 시스템 오디오 녹음에서 Kikimimi를 허용한 다음 Kikimimi를 다시 여세요.",
        "No display was found to record this Mac’s sound from.": "이 Mac의 소리를 녹음할 디스플레이를 찾지 못했습니다.",
        "Open System Settings": "시스템 설정 열기",
        "Record a meeting": "회의 녹음",
        "Record a meeting (microphone and this Mac’s sound)": "회의 녹음(마이크와 이 Mac의 소리)",
        "Record this Mac’s sound only": "이 Mac의 소리만 녹음",
        "Recording stopped because this Mac’s sound stopped. The recording so far will be transcribed. (%@)": "이 Mac의 소리가 멈춰서 녹음을 중지했습니다. 지금까지의 녹음을 받아씁니다. (%@)",
        "Recording the microphone and this Mac’s sound": "마이크와 이 Mac의 소리를 녹음하는 중",
        "Recording this Mac’s sound": "이 Mac의 소리를 녹음하는 중",
        "This Mac’s sound stopped partway. The microphone is still being recorded.": "이 Mac의 소리가 도중에 멈췄습니다. 마이크는 계속 녹음하고 있습니다.",
        "This Mac’s sound stopped.": "이 Mac의 소리가 멈췄습니다.",
    ]
}
