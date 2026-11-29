// 知らせ (AppModel.errorMessage) の変わり方の、小さい履歴。確認用の起動 (--selftest-…) の時だけ記録する。
// アプリの確認で、知らせが黙って消えた時 (2026-11-28 に 16 回に 1 回起きた「message none」) に、誰が消したかを、
// その回の出力に残すため。ふつうの起動では、何も記録しない (呼び出しの並びも取らない)。
// 同じ時だけ、人の本物の入力 (キーを押した・マウスのボタンを押した) がアプリに届いた事も数える (SelfTestInput)。

import AppKit
import Foundation
import KikimimiCore

@MainActor
final class NoticeHistory {
    static let shared = NoticeHistory()

    /// 残す件数 (新しい物から)
    static let limit = 20
    /// 呼び出しの並びの、残す行の数 (この型の中の行を除いた頭から)
    static let stackLines = 6
    /// 知らせが消えた時、この秒数の内に届いた人の入力を、消えた事と結びつける
    static let personInputWindow = 0.3

    private var entries: [String] = []
    private var started = false
    private let start = ProcessInfo.processInfo.systemUptime
    private var observers: [NSObjectProtocol] = []
    /// 知らせが消えた (nil になった) 時刻 (systemUptime) と、その直前に届いた人の入力 (新しい物から limit 件)
    private var clears: [(uptime: TimeInterval, person: SelfTestInput.Press?)] = []

    /// 確認用の起動の時だけ、アプリが前に出た・後ろに回った時も記録し始める (AppModel の init から呼ぶ)。
    /// 人の入力の見張り (SelfTestInput) も、ここで始める
    func startIfSelfTest() {
        guard LaunchMode.current.isSelfTest, !started else { return }
        started = true
        let center = NotificationCenter.default
        for (name, text) in [(NSApplication.didBecomeActiveNotification, "app became active"),
                             (NSApplication.didResignActiveNotification, "app resigned active")] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { NoticeHistory.shared.add(text) }
            })
        }
        SelfTestInput.shared.start()
    }

    /// 知らせが変わった (AppModel.errorMessage の didSet から)。確認用の起動の時だけ、値と呼び出しの並びを残す。
    /// 消えた (nil) 時は、その直前 (personInputWindow 秒の内) に届いた人の入力も書く
    func noteMessage(_ message: String?) {
        guard started else { return }
        // 頭の 2 行は、ここと didSet の中なので除く
        let stack = Thread.callStackSymbols.dropFirst(2).prefix(Self.stackLines).map { line in
            line.split(separator: " ", omittingEmptySubsequences: true).dropFirst(3).prefix(1).joined()
        }
        let value = message.map { "\"\($0.prefix(40))\"" } ?? "nil"
        var text = "message = \(value) from [\(stack.joined(separator: " < "))]"
        if message == nil {
            let now = ProcessInfo.processInfo.systemUptime
            let person = SelfTestInput.shared.latest(within: Self.personInputWindow, before: now)
            clears.append((now, person))
            if clears.count > Self.limit { clears.removeFirst(clears.count - Self.limit) }
            if let person {
                text += " after \(person.kind) " + String(format: "%.2f", now - person.uptime) + " s before (\(person.info))"
            }
        }
        add(text)
    }

    /// since (systemUptime) の後に知らせが消えていれば、その最後の時の、直前に届いた人の入力。
    /// 消えていない時と、消えた直前に人の入力が無い時は nil
    func personInputBeforeLastClear(since: TimeInterval) -> SelfTestInput.Press? {
        guard let last = clears.last, last.uptime >= since else { return nil }
        return last.person
    }

    private func add(_ text: String) {
        let seconds = ProcessInfo.processInfo.systemUptime - start
        entries.append(String(format: "%.3f s ", seconds) + text)
        if entries.count > Self.limit { entries.removeFirst(entries.count - Self.limit) }
    }

    /// 履歴の全部を 1 行に (古い順)
    var line: String {
        entries.isEmpty ? "(empty)" : entries.joined(separator: " | ")
    }
}

/// 確認用の起動の間に、人の本物の入力 (キーを押した・マウスのボタンを押した) がアプリに届いた事を数える。
/// 確認の結果が人の入力で変わった (知らせの窓が閉じた など) かを、出力から読めるようにするため。
/// 覚えるのは、種類と時刻と keyCode だけ (打った文字の中身は、覚えない・出さない)。
/// 確認が自分で作って送るキー (SelfTestUI.send) は、送る間だけ `bySelfTest` の中に入れて、数えない。
/// ボタンを押す (performClick) と文を入れる (insertText) は、入力の出来事 (NSEvent) を作らないので、元から数えない
@MainActor
final class SelfTestInput {
    static let shared = SelfTestInput()

    /// 届いた人の入力 1 つ
    struct Press {
        /// 届いた時刻 (ProcessInfo の systemUptime)
        let uptime: TimeInterval
        /// キーなら keyCode、マウスなら nil
        let keyCode: UInt16?
        /// マウスのボタンの名前 (left・right・other)。キーなら nil
        let button: String?

        /// 入力の種類 ("a key press"・"a mouse click")
        var kind: String { keyCode == nil ? "a mouse click" : "a key press" }
        /// 詳しい所 (例: "keyCode 36"・"left button")
        var info: String { keyCode.map { "keyCode \($0)" } ?? "\(button ?? "other") button" }
    }

    private(set) var keyPresses = 0
    private(set) var mouseClicks = 0
    private(set) var latest: Press?
    private var monitor: Any?
    /// 確認が自分で入力を送っている間 (入れ子の数)。0 でない間に届いた入力は、人の入力と数えない
    private var selfTestSending = 0

    /// 見張りを始める (NoticeHistory.startIfSelfTest から。確認用の起動の時だけ)。入力は、そのまま先へ渡す
    func start() {
        guard LaunchMode.current.isSelfTest, monitor == nil else { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .leftMouseDown, .rightMouseDown, .otherMouseDown],
                                                   handler: Self.handler())
    }

    nonisolated private static func handler() -> (NSEvent) -> NSEvent? {
        return { event in
            let type = event.type
            let keyCode = type == .keyDown ? event.keyCode : nil
            let isRepeat = type == .keyDown && event.isARepeat
            MainActor.assumeIsolated {
                SelfTestInput.shared.note(type: type, keyCode: keyCode, isRepeat: isRepeat)
            }
            return event
        }
    }

    private func note(type: NSEvent.EventType, keyCode: UInt16?, isRepeat: Bool) {
        guard selfTestSending == 0, !isRepeat else { return }
        let now = ProcessInfo.processInfo.systemUptime
        switch type {
        case .keyDown:
            keyPresses += 1
            latest = Press(uptime: now, keyCode: keyCode, button: nil)
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            mouseClicks += 1
            let button = type == .leftMouseDown ? "left" : type == .rightMouseDown ? "right" : "other"
            latest = Press(uptime: now, keyCode: nil, button: button)
        default:
            return
        }
    }

    /// 確認が自分で入力を送る間、body を、この中で行う (届いても、人の入力と数えない)
    func bySelfTest<T>(_ body: () -> T) -> T {
        selfTestSending += 1
        defer { selfTestSending -= 1 }
        return body()
    }

    /// time (systemUptime) の前、seconds 秒の内に届いた、いちばん新しい人の入力 (無ければ nil)
    func latest(within seconds: Double, before time: TimeInterval) -> Press? {
        guard let latest, latest.uptime <= time, time - latest.uptime <= seconds else { return nil }
        return latest
    }

    /// アプリの確認の終わりに出す 1 行。人の入力が 1 つも届いていなければ nil
    var summaryLine: String? {
        guard keyPresses + mouseClicks > 0 else { return nil }
        return "UI LOAD: note: \(keyPresses) key press(es) and \(mouseClicks) mouse click(s) from a person "
            + "reached the app during the self-test (the results can be affected)"
    }
}
