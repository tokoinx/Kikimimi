import Foundation

/// 区間 1 つの、文と訳の長さの上限 (字の数)。
///
/// とても長い 1 行の結果を選ぶと、文字を並べる macOS の仕事 (CoreText) が 1 行に時間を掛け、
/// メインスレッドが止まる (1 MB の 1 行で 20 秒を超えた。2026-11-29)。そこで:
/// - 保存ファイルを読む所 (`LibraryStore` の `loadAll`・`load(id:)`・`loadVersion`) は、上限を超える文の在る結果を、
///   読めないファイルと同じに扱う (`refuses(_:)`)。
/// - アプリが書く所 (行を直す・訳を直す・監査の直しを反映する・機械の訳を置く) は、上限を超える文を区間に入れない。
///
/// 長さは `String.count` (見た目の 1 字を 1 と数える。設定の欄の上限 `SettingTextRule` と同じ数え方)。
public enum SegmentTextLimit {
    /// 上限 (字の数)。`make app` のアプリで、長さ 5,000・10,000・20,000・50,000 字の 1 行を持つ結果を選んで、
    /// メインスレッドのいちばん長い止まりを測り、0.5 秒より短かった、いちばん大きい長さにした
    /// (選んだ時の止まり: 5,000 字 0.2 秒、10,000 字 0.3〜0.5 秒、20,000 字 0.8〜1.3 秒、50,000 字 3.4〜4.9 秒。2026-11-29)
    public static let maxLength = 10_000

    /// 文が上限の内か
    public static func fits(_ text: String) -> Bool {
        // UTF-16 の数は、字の数より少なくならない。だから、短い文は、字を数えずに済む
        text.utf16.count <= maxLength || text.count <= maxLength
    }

    /// 文が上限を超えていれば、上限の字の数まで切った文 (後ろの空白も除く)。上限の内なら、そのまま
    public static func clipped(_ text: String) -> String {
        guard !fits(text) else { return text }
        var cut = String(text.prefix(maxLength))
        while let last = cut.last, last.isWhitespace { cut.removeLast() }
        return cut
    }

    /// 入力の欄: 打った後の文 `new` と打つ前の文 `old` から、残す文を返す (設定の欄の `SettingTextRule.fieldValue` と同じ決まり)。
    /// 上限を超えていて、`old` より長くなる入力は受け付けない (`old` を返す)。短くなる編集は受ける
    public static func fieldValue(new: String, old: String) -> String {
        fieldResult(new: new, old: old).kept
    }

    /// 入力の欄: 残す文と、入力を断ったか (`fieldValue` と同じ決まり)。
    /// 断った時 (refused が true) は、欄の下に `refusalNotice()` の 1 行を出す
    public static func fieldResult(new: String, old: String) -> (kept: String, refused: Bool) {
        if !fits(new) && new.count > old.count { return (old, true) }
        return (new, false)
    }

    /// 入力を断った時に、欄の下に出す 1 行。数は、画面の言語の区切りで出す (日本語・英語なら 10,000)
    public static func refusalNotice() -> String {
        let locale = Locale(identifier: L10n.language.localeIdentifier)
        return L("This field takes up to %@ characters, so what you entered was not added.", maxLength.formatted(.number.locale(locale)))
    }

    /// 読んだ結果を断るか (上限を超える文が 1 つでも在れば true)。
    /// 見る文は、区間の文と訳と、元に戻す操作で区間に入る文 (行の直しの「聞き取った文」・「直した文」、
    /// 直した訳の前の機械の訳、監査の直しの前の区間の文と訳)。保存ファイルを読む 3 つの道が、これ 1 つを使う
    public static func refuses(_ transcript: Transcript) -> Bool {
        for segment in transcript.segments {
            if !fits(segment.text) { return true }
            if let translation = segment.translation, !fits(translation) { return true }
        }
        for edit in transcript.lineEdits ?? [] where !fits(edit.heard) || !fits(edit.edited) { return true }
        for note in transcript.translationReview ?? [] {
            if let machine = note.machine, !fits(machine) { return true }
        }
        for change in transcript.audit?.changes ?? [] {
            if !fits(change.original.text) { return true }
            if let translation = change.original.translation, !fits(translation) { return true }
        }
        return false
    }

    /// 断った時に投げる誤り (読めない JSON と同じ種類。版を戻す操作は、今ある失敗の知らせを出す)
    static func refusal() -> DecodingError {
        DecodingError.dataCorrupted(.init(codingPath: [],
                                          debugDescription: "a segment has a text or translation longer than \(maxLength) characters"))
    }
}
