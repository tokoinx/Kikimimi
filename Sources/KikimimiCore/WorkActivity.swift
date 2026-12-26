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
/// 「仕事が在るか」と時刻は、呼ぶ側が渡す (時計は持たない)。同じ値を続けて渡しても、知らせは 1 つだけ。
/// 仕事が無くなった後も、linger 秒の間は、同じ知らせを持ったままにする。
public final class WorkActivity {
    /// macOS の一覧 (`pmset -g assertions`) に出る文。画面の文ではないので、訳さない
    public static let reason = "Kikimimi is working (recording, transcribing, downloading, or running an LLM task)"
    /// 仕事が終わった後も、知らせを持ったままにする長さ (秒) の既定。
    /// 結果の保存は、仕事が終わった 1 秒ほど後に走る。文字起こしの後の仕事が順番待ちに入るまでにも、短い間が在りうる。
    /// その間に知らせを返すと、ほかに眠りを止める物が無い Mac は、すぐ眠りうる。
    public static let defaultLinger: TimeInterval = 15

    private let host: WorkActivityHost
    private var token: AnyObject?
    /// 仕事が無くなった時刻 (知らせを持ったまま、待っている間だけ)
    private var idleSince: TimeInterval?
    /// 仕事が終わった後も、知らせを持ったままにする長さ (秒)。0 なら、すぐ終える
    public var linger: TimeInterval
    /// 知らせを始めた回数・終えた回数 (確かめ用)
    public private(set) var beginCount = 0
    public private(set) var endCount = 0
    /// いま、知らせているか
    public var isHeld: Bool { token != nil }
    /// 仕事は無くなったが、まだ知らせを持っているか
    public var isLingering: Bool { token != nil && idleSince != nil }

    public init(host: WorkActivityHost, linger: TimeInterval = WorkActivity.defaultLinger) {
        self.host = host
        self.linger = linger
    }

    /// 仕事が在るかと、今の時刻 (戻らない時計の秒) を渡す。
    /// 仕事が在れば、知らせを始める (もう持っていれば、そのまま)。
    /// 仕事が無ければ、無くなってから linger 秒たった時に、知らせを終える。
    /// まだ持ったまま待つ時は、「あと何秒で、もう一度呼んでほしいか」を返す (それ以外は nil)。
    @discardableResult
    public func update(busy: Bool, now: TimeInterval) -> TimeInterval? {
        if busy {
            idleSince = nil
            if token == nil {
                token = host.beginWorkActivity(reason: Self.reason)
                beginCount += 1
            }
            return nil
        }
        guard let held = token else { return nil }
        let since = idleSince ?? now
        idleSince = since
        // 時計が戻った時は、待った長さを 0 と見る (早く終えない)
        let left = linger - max(0, now - since)
        if left > 0 { return left }
        token = nil
        idleSince = nil
        host.endWorkActivity(held)
        endCount += 1
        return nil
    }

    deinit {
        if let held = token { host.endWorkActivity(held) }
    }
}
