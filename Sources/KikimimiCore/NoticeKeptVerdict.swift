import Foundation

/// アプリの確認で、「知らせの文が出て、読むまで残る」を見る段の、合否の決め。
///
/// 知らせの窓が出ている間に、人の本物のキー (Return など) やマウスがアプリに届くと、窓が閉じて、文が消える。
/// これはアプリの不具合ではないので、消える直前に人の入力が届いていた時は、通して、その事を書く。
/// 人の入力が届いていないのに消えた時は、アプリの側が黙って消したので、今までどおり落とす
public enum NoticeKeptVerdict: Equatable, Sendable {
    /// 頼んだ直後に入っていて、見た時にも残っている
    case kept
    /// 頼んだ直後に入っていて、消えていたが、消える直前に人の入力が届いていた。
    /// input は入力の種類 (例: "a key press")、info は詳しい所 (例: "keyCode 36")
    case closedByPerson(input: String, info: String)
    /// 頼んだ直後に、知らせが入っていない
    case notSet
    /// 消えていて、その直前に人の入力が届いていない (アプリの側が黙って消した)
    case clearedSilently

    /// - Parameters:
    ///   - setRightAfter: 頼んだ直後 (待つ前) に、知らせの文が入っていたか
    ///   - stillThere: 待った後に見た時、知らせの文が残っていたか
    ///   - personInput: 消えた時、その直前に届いていた人の入力 (種類と詳しい所。無ければ nil)
    public static func judge(setRightAfter: Bool, stillThere: Bool,
                             personInput: (input: String, info: String)?) -> NoticeKeptVerdict {
        guard setRightAfter else { return .notSet }
        if stillThere { return .kept }
        if let personInput { return .closedByPerson(input: personInput.input, info: personInput.info) }
        return .clearedSilently
    }

    /// 段を通すか
    public var passed: Bool {
        switch self {
        case .kept, .closedByPerson: return true
        case .notSet, .clearedSilently: return false
        }
    }

    /// 段の詳しい所に書く文 (英語。確認の出力は L を通さない)
    public var detail: String {
        switch self {
        case .kept: return "message kept"
        case .closedByPerson(let input, let info): return "closed by \(input) from a person during the check (\(info))"
        case .notSet: return "no message right after the request"
        case .clearedSilently: return "message cleared with no input from a person (the app cleared it)"
        }
    }
}
