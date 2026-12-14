/// 確認 (--selftest-ui-load) が、画面から読んだ題と、訳の表から作った文を比べる時の比べ方。
/// AppKit は、メニューの項目の題 (NSMenuItem.title・NSPopUpButton.title など) を返す時に、
/// 改行しない空白 (U+00A0) を、ふつうの空白 (U+0020) に変える (macOS 14 で確かめた)。
/// フランス語の訳 (「Votre fichier : %@」など) には、改行しない空白が入るので、そのまま比べると、いつも食い違う。
/// そこで、両方の改行しない空白をふつうの空白にそろえてから比べる。数だけの計算なので、ここに置いて試験する。
public enum UITextMatch {
    /// ふつうの空白にそろえる字: 改行しない空白 (U+00A0) と、狭い改行しない空白 (U+202F)
    public static let noBreakSpaces: Set<Character> = ["\u{00A0}", "\u{202F}"]

    /// 改行しない空白を、ふつうの空白に替えた文 (空白の数は変えない。ほかの字は、そのまま)
    public static func plainSpaces(_ text: String) -> String {
        String(text.map { noBreakSpaces.contains($0) ? " " : $0 })
    }

    /// 改行しない空白とふつうの空白の違いだけなら、同じとみなす (大文字と小文字は区別する)
    public static func same(_ a: String, _ b: String) -> Bool {
        plainSpaces(a) == plainSpaces(b)
    }
}
