import Foundation

/// 保存した結果の名前・フォルダ・タグ (左の一覧で、結果を整理する物)。
/// 画面に依らない中身だけを置く: 入れた文を整える関数と、左の一覧の並び (フォルダごとのまとまり) を決める関数。
/// フォルダとタグは `SavedDocument` の `folder`・`tags` に保存する (ライブラリの目録のファイルは無い。結果ごとに持つ)
public enum LibraryLabels {
    /// 結果の名前の長さの上限 (字の数)
    public static let maxTitleLength = 120
    /// フォルダの名前の長さの上限
    public static let maxFolderLength = 60
    /// タグ 1 つの長さの上限
    public static let maxTagLength = 40
    /// 1 つの結果に付けられるタグの数の上限
    public static let maxTags = 20

    // MARK: 整える

    /// 結果の名前を整えた物。空になる時は nil (名前を変えない)
    public static func title(_ text: String) -> String? {
        let out = cleaned(text, limit: maxTitleLength)
        return out.isEmpty ? nil : out
    }

    /// フォルダの名前を整えた物。nil・空になる時は nil (フォルダに入れない)
    public static func folder(_ text: String?) -> String? {
        guard let text else { return nil }
        let out = cleaned(text, limit: maxFolderLength)
        return out.isEmpty ? nil : out
    }

    /// タグ 1 つを整えた物 (頭の「#」は外す)。空になる時は nil
    public static func tag(_ text: String) -> String? {
        // 頭の空白と「#」を外してから整える (「# 会議」「##会議」も「会議」)
        let out = cleaned(String(withoutTagHead(text)), limit: maxTagLength)
        return out.isEmpty ? nil : out
    }

    /// タグの並びを整えた物: 1 つずつ整え、空の物を除き、大文字と小文字を区別せずに同じ物は初めの書き方だけを残す。
    /// 初めの `maxTags` 個までにしてから、決まった順 (`ordered`) に並べる (足した順で、後から足した物が落ちる)
    public static func tags(_ list: [String]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for raw in list {
            guard out.count < maxTags else { break }
            guard let tag = tag(raw), seen.insert(key(tag)).inserted else { continue }
            out.append(tag)
        }
        return out.sorted(by: ordered)
    }

    /// 整えると limit の字の数で切られるか (名前を入れる画面の説明に使う)。isTag なら、頭の「#」を外してから見る
    public static func wouldCut(_ text: String, limit: Int, isTag: Bool = false) -> Bool {
        let body = isTag ? String(withoutTagHead(text)) : text
        // 上限より 2 字多く整える (上限の所に空白と次の字が来ても、切られる事が分かるように)
        return cleaned(body, limit: limit + 2).count > limit
    }

    /// タグの頭の空白と「#」を外した物
    static func withoutTagHead(_ text: String) -> Substring {
        text.drop { ch in ch == "#" || isSpaceLike(ch) || ch.unicodeScalars.allSatisfy(isRemoved) }
    }

    /// 大文字と小文字を区別せずに比べる時の鍵 (タグの重なり・タグで絞る時に使う)
    public static func key(_ text: String) -> String {
        text.lowercased()
    }

    /// 決まった並べ方 (Finder に近い: 大文字と小文字・全角と半角を区別せず、数は数として比べる)。
    /// 画面の言語や Mac の地域に依らない。同じと見た物は、字の番号の順にする (いつも同じ順になるように)
    public static func ordered(_ a: String, _ b: String) -> Bool {
        let result = a.compare(b, options: [.caseInsensitive, .numeric, .widthInsensitive], range: nil, locale: nil)
        if result != .orderedSame { return result == .orderedAscending }
        return a.unicodeScalars.map(\.value).lexicographicallyPrecedes(b.unicodeScalars.map(\.value))
    }

    /// 文を 1 行に整える: 改行・タブ・制御文字は空白にし、続く空白は 1 つにし、前後の空白を除く。
    /// 文字の向きを変える印・幅の無い空白は除く (名前の見た目と中身が食い違わないように)。limit の字の数までにする
    static func cleaned(_ text: String, limit: Int) -> String {
        var out = ""
        var count = 0
        var pendingSpace = false
        for ch in text {
            // 除く印を抜いた字 (字の全部が除く印なら、その字は無い物とする)
            let kept: Character
            if ch.unicodeScalars.contains(where: isRemoved) {
                var scalars = String.UnicodeScalarView()
                scalars.append(contentsOf: ch.unicodeScalars.filter { !isRemoved($0) })
                guard let first = String(scalars).first else { continue }
                kept = first
            } else {
                kept = ch
            }
            if isSpaceLike(kept) {
                pendingSpace = count > 0
                continue
            }
            guard count < limit else { break }
            if pendingSpace {
                // 空白を入れると上限に届く時は、空白の後の字が入らないので、そこで終える (終わりに空白を残さない)
                guard count + 1 < limit else { break }
                out.append(" ")
                count += 1
                pendingSpace = false
            }
            out.append(kept)
            count += 1
        }
        return out
    }

    /// 空白として扱う字 (空白・改行の仲間・制御文字だけから成る字)
    static func isSpaceLike(_ ch: Character) -> Bool {
        ch.unicodeScalars.allSatisfy { scalar in
            CharacterSet.whitespacesAndNewlines.contains(scalar) || scalar.properties.generalCategory == .control
                || scalar.properties.generalCategory == .lineSeparator || scalar.properties.generalCategory == .paragraphSeparator
        }
    }

    /// 除く印: 文字の向きを変える印 (U+061C・U+200E・U+200F・U+202A〜U+202E・U+2066〜U+2069)、
    /// 幅の無い空白 (U+200B)、BOM (U+FEFF)。絵文字をつなぐ印 (U+200D) は残す
    static func isRemoved(_ scalar: Unicode.Scalar) -> Bool {
        switch scalar.value {
        case 0x061C, 0x200B, 0x200E, 0x200F, 0x202A...0x202E, 0x2066...0x2069, 0xFEFF:
            return true
        default:
            return false
        }
    }

    // MARK: 左の一覧の並び

    /// 一覧の結果 1 つ (id と、フォルダとタグ)
    public struct Entry: Hashable, Sendable {
        public var id: UUID
        public var folder: String?
        public var tags: [String]

        public init(id: UUID, folder: String?, tags: [String]) {
            self.id = id
            self.folder = folder
            self.tags = tags
        }
    }

    /// 一覧のまとまり 1 つ。folder が nil なら、フォルダに入っていない結果 (見出しを出さない)
    public struct Group: Hashable, Sendable, Identifiable {
        public var folder: String?
        /// 結果の id (一覧の順のまま)
        public var ids: [UUID]

        public init(folder: String?, ids: [UUID]) {
            self.folder = folder
            self.ids = ids
        }

        public var id: String { folder.map { "folder:" + $0 } ?? "none" }
    }

    /// 一覧に出すまとまり (出す順): 初めにフォルダに入っていない結果、次にフォルダごと (名前の `ordered` の順)。
    /// どのまとまりの中も、渡した順 (一覧の順) のまま。tagFilter が在れば、そのタグ (大文字と小文字を区別しない) の
    /// 付いた結果だけを残し、空になったまとまりは出さない
    public static func groups(_ entries: [Entry], tagFilter: String? = nil) -> [Group] {
        let filterKey = tagFilter.map(key)
        var loose: [UUID] = []
        var byFolder: [String: [UUID]] = [:]
        var seen = Set<UUID>()
        for entry in entries {
            guard seen.insert(entry.id).inserted else { continue }
            if let filterKey, !entry.tags.contains(where: { key($0) == filterKey }) { continue }
            if let folder = entry.folder {
                byFolder[folder, default: []].append(entry.id)
            } else {
                loose.append(entry.id)
            }
        }
        var out: [Group] = []
        if !loose.isEmpty { out.append(Group(folder: nil, ids: loose)) }
        for folder in byFolder.keys.sorted(by: ordered) {
            out.append(Group(folder: folder, ids: byFolder[folder] ?? []))
        }
        return out
    }

    /// 使われているタグの全部 (大文字と小文字を区別せずに同じ物は、一覧の順で初めの書き方)。`ordered` の順
    public static func allTags(_ entries: [Entry]) -> [String] {
        var seen = Set<String>()
        var out: [String] = []
        for entry in entries {
            for tag in entry.tags where seen.insert(key(tag)).inserted {
                out.append(tag)
            }
        }
        return out.sorted(by: ordered)
    }

    /// 使われているフォルダの全部。`ordered` の順
    public static func allFolders(_ entries: [Entry]) -> [String] {
        Array(Set(entries.compactMap(\.folder))).sorted(by: ordered)
    }
}
