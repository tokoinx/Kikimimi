import Foundation

/// 仕事中である事を、macOS に知らせる口。本物はアプリの側 (ProcessInfo)。試験では、数えるだけの物を渡す。
public protocol WorkActivityHost: AnyObject {
    /// 知らせを始め、終える時に渡す札を返す
    func beginWorkActivity(reason: String) -> AnyObject
    /// 知らせを終える
    func endWorkActivity(_ token: AnyObject)
}

/// 仕事が在る間だけ、仕事中である事を macOS に知らせる。
/// 知らせている間、Mac 本体は自動では眠らず (画面は消える)、アプリは App Nap に入らない。
/// 「仕事が在るか」は、呼ぶ側が決めて渡す。同じ値を続けて渡しても、知らせは 1 つだけ。
public final class WorkActivity {
    /// macOS の一覧 (`pmset -g assertions`) に出る文。画面の文ではないので、訳さない
    public static let reason = "Kikimimi is working (recording, transcribing, downloading, or running an LLM task)"

    private let host: WorkActivityHost
    private var token: AnyObject?
    /// 知らせを始めた回数・終えた回数 (確かめ用)
    public private(set) var beginCount = 0
    public private(set) var endCount = 0
    /// いま、知らせているか
    public var isHeld: Bool { token != nil }

    public init(host: WorkActivityHost) {
        self.host = host
    }

    /// 仕事が在るかを渡す。変わった時だけ、知らせを始める・終える。始めたか終えた時に true を返す
    @discardableResult
    public func update(busy: Bool) -> Bool {
        if busy, token == nil {
            token = host.beginWorkActivity(reason: Self.reason)
            beginCount += 1
            return true
        }
        if !busy, let held = token {
            token = nil
            host.endWorkActivity(held)
            endCount += 1
            return true
        }
        return false
    }

    deinit {
        if let held = token { host.endWorkActivity(held) }
    }
}
