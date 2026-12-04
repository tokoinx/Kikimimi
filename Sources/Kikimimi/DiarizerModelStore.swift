import Foundation
import KikimimiCore
import KikimimiWhisper

/// 話者分離のモデルの置き場 (`<モデルの置き場>/Diarizer/`)。中に `.mlmodelc` のフォルダが 2 つ。
/// 取得は、一時のフォルダに全部を落として確かめてから、置き場へ動かす (途中で止まっても、半端な物は置き場に残らない)
struct DiarizerModelStore: Sendable {
    /// 置き場 (`Models/Diarizer`)
    let directory: URL

    init(root: URL) {
        directory = root.appendingPathComponent(DiarizerModelSpec.directoryName, isDirectory: true)
    }

    var segmentationURL: URL { directory.appendingPathComponent(DiarizerModelSpec.segmentationFolder, isDirectory: true) }
    var embeddingURL: URL { directory.appendingPathComponent(DiarizerModelSpec.embeddingFolder, isDirectory: true) }

    /// Core ML のモデルとして要るファイル (どちらのフォルダにも在る事を見る)
    static let requiredFiles = ["coremldata.bin", "model.mil", "weights/weight.bin"]

    /// 2 つのモデルが入っている (要るファイルが全部在る)
    var isInstalled: Bool {
        let fm = FileManager.default
        for folder in [segmentationURL, embeddingURL] {
            for file in Self.requiredFiles where !fm.fileExists(atPath: folder.appendingPathComponent(file).path) {
                return false
            }
        }
        return true
    }

    /// 置き場を消す (設定の「削除」)
    func delete() throws {
        let fm = FileManager.default
        if fm.fileExists(atPath: directory.path) { try fm.removeItem(at: directory) }
    }

    enum Failure: LocalizedError {
        case badList
        case badFile(String)

        var errorDescription: String? {
            switch self {
            case .badList: return L("The list of model files could not be read.")
            case .badFile(let name): return L("A downloaded file did not match: %@", name)
            }
        }
    }

    /// 決まった版のモデルを取得して置く。progress は 0〜1 (どのスレッドからでも)。中止は Task の中止
    func download(session: URLSession = .shared, progress: @escaping @Sendable (Double) -> Void) async throws {
        // 1) ファイルの一覧 (2 つのフォルダの木)
        var entries: [HFFileEntry] = []
        for folder in DiarizerModelSpec.folders {
            guard let url = DiarizerModelSpec.treeURL(folder: folder) else { throw Failure.badList }
            var request = URLRequest(url: url)
            request.setValue("Kikimimi/1.0", forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = 60
            let (data, response) = try await session.data(for: request)
            if let http = response as? HTTPURLResponse, !(200..<300).contains(http.statusCode) {
                throw DownloadError.http(http.statusCode)
            }
            guard let list = HFFileEntry.entries(fromTreeResponse: data) else { throw Failure.badList }
            entries += list
        }
        guard let files = DiarizerModelSpec.files(from: entries) else { throw Failure.badList }
        let total = max(1, files.reduce(Int64(0)) { $0 + max($1.fileSize ?? 0, 0) })
        // 2) 一時のフォルダ (置き場の隣。動かす時に、同じ入れ物の中で済むように) に全部を落とす
        let fm = FileManager.default
        let parent = directory.deletingLastPathComponent()
        try fm.createDirectory(at: parent, withIntermediateDirectories: true)
        let staging = parent.appendingPathComponent(".\(DiarizerModelSpec.directoryName)-partial-\(UUID().uuidString)", isDirectory: true)
        defer { try? fm.removeItem(at: staging) }
        var done: Int64 = 0
        for file in files {
            try Task.checkCancellation()
            guard let url = DiarizerModelSpec.downloadURL(path: file.path) else { throw Failure.badList }
            let target = staging.appendingPathComponent(file.path)
            let size = file.fileSize
            let sha = file.sha256
            let base = done
            try await ModelDownloader.download(
                from: url,
                to: target,
                validate: { Self.matches($0, size: size, sha256: sha) },
                onProgress: { _, received, _ in
                    progress(min(1, Double(base + received) / Double(total)))
                }
            )
            done += max(size ?? 0, 0)
            progress(min(1, Double(done) / Double(total)))
        }
        try Task.checkCancellation()
        // 3) 全部そろった: 2 つのフォルダを置き場へ動かす (前の物は置き換える)
        let staged = DiarizerModelStore(root: staging)
        try fm.createDirectory(at: staged.directory, withIntermediateDirectories: true)
        for folder in DiarizerModelSpec.folders {
            try fm.moveItem(at: staging.appendingPathComponent(folder), to: staged.directory.appendingPathComponent(folder))
        }
        guard staged.isInstalled else { throw Failure.badFile(DiarizerModelSpec.segmentationFolder) }
        try fm.createDirectory(at: directory, withIntermediateDirectories: true)
        for folder in DiarizerModelSpec.folders {
            let destination = directory.appendingPathComponent(folder)
            if fm.fileExists(atPath: destination.path) { try fm.removeItem(at: destination) }
            try fm.moveItem(at: staged.directory.appendingPathComponent(folder), to: destination)
        }
    }

    /// 落としたファイルが、一覧の大きさ (と、在れば sha256) に合うか
    static func matches(_ url: URL, size: Int64?, sha256: String?) -> Bool {
        let actual = (try? FileManager.default.attributesOfItem(atPath: url.path)[.size] as? NSNumber)?.int64Value
        if let size, actual != size { return false }
        if size == nil, actual == nil { return false }
        if let sha256, let hash = FileHash.sha256(of: url) { return hash == sha256.lowercased() }
        return true
    }
}
