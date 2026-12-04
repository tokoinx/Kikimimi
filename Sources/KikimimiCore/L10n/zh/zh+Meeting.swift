// 中国語 の表のうち、オンライン会議の音: 会議・この Mac の音の録音の入口・録音中の帯・許可と途中で止まった時の知らせの文 (鍵 = 英語、値 = 訳)。
// AI が訳した物で、その言語を話す人の確認は無い。直す時は、値を書き換える (鍵は変えない)。
extension L10nTables {
    static let zhMeeting: [String: String] = [
        "Get the consent of the other people before you record them.": "录音前请先征得对方同意。",
        "Kikimimi is not allowed to record this Mac’s sound. In System Settings › Privacy & Security › Screen & System Audio Recording, allow Kikimimi, then open Kikimimi again.": "Kikimimi 没有录制这台 Mac 声音的权限。请在“系统设置”›“隐私与安全性”›“录屏与系统录音”中允许 Kikimimi，然后重新打开 Kikimimi。",
        "No display was found to record this Mac’s sound from.": "找不到用于录制这台 Mac 声音的显示器。",
        "Open System Settings": "打开系统设置",
        "Record a meeting": "录制会议",
        "Record a meeting (microphone and this Mac’s sound)": "录制会议（麦克风和这台 Mac 的声音）",
        "Record this Mac’s sound only": "只录制这台 Mac 的声音",
        "Recording stopped because this Mac’s sound stopped. The recording so far will be transcribed. (%@)": "这台 Mac 的声音已停止，因此录音已停止。将转写到目前为止的录音。（%@）",
        "Recording the microphone and this Mac’s sound": "正在录制麦克风和这台 Mac 的声音",
        "Recording this Mac’s sound": "正在录制这台 Mac 的声音",
        "This Mac’s sound stopped partway. The microphone is still being recorded.": "这台 Mac 的声音中途停止了。麦克风仍在录制。",
        "This Mac’s sound stopped.": "这台 Mac 的声音已停止。",
    ]
}
