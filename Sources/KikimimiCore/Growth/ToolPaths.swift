import Foundation

/// 道具 (`--improve`・`--exam`) が書く先の守り: アプリの置き場 (`~/Library/Application Support/Kikimimi/`) の中には書かない
public enum ToolPaths {
    /// アプリの置き場 (リンクをたどった先)
    public static var appFolder: String {
        FileManager.default.urls(for: .applicationSupportDirectory, in: .userDomainMask).first?
            .appendingPathComponent("Kikimimi").resolvingSymlinksInPath().standardizedFileURL.path ?? ""
    }

    /// リンクをたどった先の道。まだ無いファイルは、在るフォルダーまでたどって、名前を足す
    public static func resolved(_ path: String) -> String {
        var url = URL(fileURLWithPath: path).standardizedFileURL
        var tail: [String] = []
        // 在る所まで上に戻る (無いファイル・フォルダーは、リンクをたどれないので)
        while !FileManager.default.fileExists(atPath: url.path), url.path != "/" {
            tail.insert(url.lastPathComponent, at: 0)
            url = url.deletingLastPathComponent()
        }
        var out = url.resolvingSymlinksInPath().standardizedFileURL
        for name in tail { out.appendPathComponent(name) }
        return out.standardizedFileURL.path
    }

    /// path (リンクをたどった先) が、folder (リンクをたどった先) そのものか、その中か。
    /// 大文字・小文字は区別しない (Mac の既定のディスクは、区別せずに同じ所を指すため)
    public static func isInside(_ path: String, folder: String) -> Bool {
        let f = resolved(folder).lowercased()
        guard !f.isEmpty, f != "/" else { return false }
        let p = resolved(path).lowercased()
        return p == f || p.hasPrefix(f + "/")
    }

    /// アプリの置き場の中か
    public static func isInsideAppFolder(_ path: String) -> Bool {
        let folder = appFolder
        return !folder.isEmpty && isInside(path, folder: folder)
    }
}
