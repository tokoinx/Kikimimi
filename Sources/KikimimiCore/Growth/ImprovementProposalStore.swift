import Foundation

/// 案の置き場。1 案 = 1 ファイル (`<id>.json`)。見送った案のハッシュは、別の小さなファイル (`dismissed.json`) に持ち、
/// 案を消しても残す (同じ案を、また出さないため)。
/// 案は 200 個まで (超えたら、決め終わった物の古い順に消す。それでも超える時は、決めていない物の古い順)。
/// 見送ったハッシュは 500 個まで (古い物から消す)。読めない案のファイルは、数えて飛ばす (消さない)。
/// 読めない `dismissed.json` は、`dismissed.unreadable-<日時>.json` の名前によけて残し (黙って空として読み、
/// 次の見送りで上書きすると、それまでの見送りを全部失うため)、一覧の「脇に置いた数」に入れる
public struct ImprovementProposalStore: Sendable {
    public let directory: URL
    /// 残す案の数
    public static let limit = 200
    /// 残す、見送ったハッシュの数
    public static let dismissedLimit = 500
    public static let currentFormat = 1

    public init(directory: URL) {
        self.directory = directory
    }

    public enum StoreError: Error, Equatable {
        case notFound(String)
    }

    /// 一覧の結果
    public struct Listing: Sendable {
        /// 案 (新しい順)
        public var proposals: [ImprovementProposal]
        /// 読めなかった案のファイルの数 (消さずに残す)
        public var setAside: Int
    }

    /// 見送ったハッシュ 1 つ
    public struct DismissedHash: Codable, Hashable, Sendable {
        public var hash: String
        public var date: Date
    }

    private struct DismissedFile: Codable {
        var format: Int
        var entries: [DismissedHash]
    }

    static let dismissedFileName = "dismissed.json"

    var dismissedURL: URL { directory.appendingPathComponent(Self.dismissedFileName) }

    func proposalURL(_ id: String) -> URL { directory.appendingPathComponent(id + ".json") }

    // MARK: 口

    /// 案を保存する (同じ id は上書き)。見送った案なら、そのハッシュも残す。上限を超えた分を消す
    public func save(_ proposal: ImprovementProposal) throws {
        // id が "dismissed" の案は、見送りの控えのファイルを上書きするので断る
        guard ModelVersionStore.isSafeID(proposal.id), proposal.id + ".json" != Self.dismissedFileName else {
            throw StoreError.notFound(proposal.id)
        }
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try ImprovementProposal.encoder().encode(proposal).write(to: proposalURL(proposal.id), options: .atomic)
        if proposal.status == .dismissed {
            try recordDismissed(proposal.contentHash, date: proposal.decided ?? Date())
        }
        try prune()
    }

    /// 案を読む
    public func load(_ id: String) throws -> ImprovementProposal {
        guard ModelVersionStore.isSafeID(id), id != "dismissed" else { throw StoreError.notFound(id) }
        return try JSONInput.decode(ImprovementProposal.self, from: Data(contentsOf: proposalURL(id)), with: ImprovementProposal.decoder())
    }

    /// 案の一覧 (新しい順)。読めないファイルは数えて飛ばす (よけた見送りの控えも、読めないファイルに数える)
    public func list() -> Listing {
        _ = readDismissed()
        let entries = (try? FileManager.default.contentsOfDirectory(at: directory, includingPropertiesForKeys: nil)) ?? []
        var proposals: [ImprovementProposal] = []
        var unreadable = 0
        for url in entries where url.pathExtension == "json" {
            let id = url.deletingPathExtension().lastPathComponent
            guard id + ".json" != Self.dismissedFileName else { continue }
            if ModelVersionStore.isSafeID(id), let p = try? load(id), p.id == id {
                proposals.append(p)
            } else {
                unreadable += 1
            }
        }
        proposals.sort { ($0.created, $0.id) > ($1.created, $1.id) }
        return Listing(proposals: proposals, setAside: unreadable)
    }

    /// 案を消す (見送ったハッシュは残る)
    public func delete(_ id: String) throws {
        let url = proposalURL(id)
        guard ModelVersionStore.isSafeID(id), id != "dismissed", FileManager.default.fileExists(atPath: url.path) else {
            throw StoreError.notFound(id)
        }
        try FileManager.default.removeItem(at: url)
    }

    /// 見送った案のハッシュ
    public func dismissedHashes() -> Set<String> {
        Set(readDismissed().map(\.hash))
    }

    /// 見送ったハッシュを残す (同じハッシュは日付を新しくする)。古い物から、500 個を超えた分を消す
    public func recordDismissed(_ hash: String, date: Date = Date()) throws {
        var entries = readDismissed().filter { $0.hash != hash }
        entries.append(DismissedHash(hash: hash, date: date))
        entries.sort { ($0.date, $0.hash) > ($1.date, $1.hash) }
        entries = Array(entries.prefix(Self.dismissedLimit))
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try ImprovementProposal.encoder().encode(DismissedFile(format: Self.currentFormat, entries: entries))
            .write(to: dismissedURL, options: .atomic)
    }

    // MARK: 中のしくみ

    /// 見送ったハッシュの一覧 (無い時は空)。在るのに読めない時は、別の名前によけて残し、空として返す
    /// (よけた後の見送りは、新しいファイルに残る。よけたファイルは、一覧の「脇に置いた数」に入る)
    private func readDismissed() -> [DismissedHash] {
        guard FileManager.default.fileExists(atPath: dismissedURL.path) else { return [] }
        if let data = try? Data(contentsOf: dismissedURL),
           let file = try? JSONInput.decode(DismissedFile.self, from: data, with: ImprovementProposal.decoder()) {
            return file.entries
        }
        // 同じ秒に 2 回よける時も、前によけたファイルを上書きしない
        var aside = directory.appendingPathComponent("dismissed.unreadable-\(ModelVersionStore.stamp(Date())).json")
        if FileManager.default.fileExists(atPath: aside.path) {
            aside = directory.appendingPathComponent("dismissed.unreadable-\(ModelVersionStore.stamp(Date()))-"
                                                     + UUID().uuidString.lowercased().prefix(8) + ".json")
        }
        try? FileManager.default.moveItem(at: dismissedURL, to: aside)
        return []
    }

    /// 案の数が上限を超えたら、決め終わった物の古い順に消し、それでも超える時は、決めていない物の古い順に消す
    private func prune() throws {
        // ファイルの数だけを先に数える (上限に届かない間は、中身を読まない)
        let names = (try? FileManager.default.contentsOfDirectory(atPath: directory.path)) ?? []
        guard names.filter({ $0.hasSuffix(".json") && $0 != Self.dismissedFileName }).count > Self.limit else { return }
        let all = list().proposals
        guard all.count > Self.limit else { return }
        let oldestFirst = all.reversed()
        let order = oldestFirst.filter(\.isDecided) + oldestFirst.filter { !$0.isDecided }
        for p in order.prefix(all.count - Self.limit) {
            try? FileManager.default.removeItem(at: proposalURL(p.id))
        }
    }
}
