import Foundation

/// 知らせの窓の中身: 知らせの文と、その知らせに関わるファイルの並び (「Finder で見せる」で見せる物)。
///
/// 文とファイルは、いつも一緒に入れる。文だけを入れた時 (ほかの知らせ・知らせを消した時) は、
/// 前の知らせのファイルを残さない (別の知らせの窓に、前のファイルの「Finder で見せる」が出ないように)
public struct Notice: Equatable, Sendable {
    public private(set) var message: String?
    public private(set) var files: [URL] = []

    public init() {}

    /// 文だけを入れる (nil は、知らせを消す)。ファイルの並びは空にする
    public mutating func set(_ message: String?) {
        self.message = message
        files = []
    }

    /// 今の知らせ (在れば) の後ろに、段を分けて文を足し、その文に関わるファイルも足す。
    /// 足す文が無ければ、何も変えない
    public mutating func append(_ text: String, files more: [URL]) {
        guard !text.isEmpty else { return }
        if let message {
            self.message = message + "\n\n" + text
        } else {
            self.message = text
            files = []
        }
        files += more
    }
}
