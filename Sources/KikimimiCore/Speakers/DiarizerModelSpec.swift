import Foundation

/// 話者分離のモデル (約 13 MB。Core ML の `.mlmodelc` のフォルダ 2 つ)。取得元は、決まった版に固定する。
/// モデルの一覧 (models.json) には入れない (README の表と合わせる試験の外に置く。取得の形も違う)
public enum DiarizerModelSpec {
    /// Hugging Face のリポジトリ
    public static let repository = "FluidInference/speaker-diarization-coreml"
    /// 取得する版 (コミット)。版を変える時は、ここだけを変える
    public static let revision = "df2625ac79a7ac6b65ad868fee6d80f320da4232"
    /// 区切りを見つけるモデル (pyannote segmentation-3.0)
    public static let segmentationFolder = "pyannote_segmentation.mlmodelc"
    /// 声の特徴を出すモデル (WeSpeaker)
    public static let embeddingFolder = "wespeaker_v2.mlmodelc"
    /// 取得するフォルダ (これ以外は取得しない)
    public static let folders = [segmentationFolder, embeddingFolder]
    /// モデルの置き場の中の、話者分離のフォルダの名前 (`Models/Diarizer/`)
    public static let directoryName = "Diarizer"
    /// 画面に出す、おおよその大きさ
    public static let approximateMegabytes = 13
    /// 取得するファイルの数の上限 (一覧が壊れていても、たくさん取りに行かない)
    public static let maxFiles = 64
    /// 1 つのファイルの大きさの上限 (バイト)
    public static let maxFileBytes: Int64 = 64 << 20

    /// フォルダの中のファイルの一覧を返す API (版を固定。下のフォルダも全部)
    public static func treeURL(folder: String) -> URL? {
        URL(string: "https://huggingface.co/api/models/\(repository)/tree/\(revision)/\(folder)?recursive=true")
    }

    /// ファイルの取得元 (path は、リポジトリの中の / で区切った場所)
    public static func downloadURL(path: String) -> URL? {
        let encoded = path.split(separator: "/").map {
            String($0).addingPercentEncoding(withAllowedCharacters: .urlPathAllowed) ?? String($0)
        }.joined(separator: "/")
        return URL(string: "https://huggingface.co/\(repository)/resolve/\(revision)/\(encoded)")
    }

    /// 一覧から、取得するファイルを選ぶ: 取得するフォルダの中のファイルだけ (フォルダの項目・ほかの場所・
    /// 「..」を含む場所・大きすぎるファイルは除く)。数が上限を超える・どちらかのフォルダが空なら nil
    public static func files(from entries: [HFFileEntry]) -> [HFFileEntry]? {
        let picked = entries.filter { entry in
            guard entry.type == "file", let top = entry.path.split(separator: "/").first, folders.contains(String(top)) else {
                return false
            }
            let parts = entry.path.split(separator: "/", omittingEmptySubsequences: false)
            guard parts.count >= 2, !parts.contains(where: { $0.isEmpty || $0 == ".." || $0 == "." }) else { return false }
            if let size = entry.fileSize, size < 0 || size > maxFileBytes { return false }
            return true
        }
        guard picked.count <= maxFiles else { return nil }
        for folder in folders where !picked.contains(where: { $0.path.hasPrefix(folder + "/") }) { return nil }
        return picked.sorted { $0.path < $1.path }
    }

    /// 使用条件の 1 行 (設定とシートに出す)
    public static var licenseLine: String {
        L("Models: pyannote segmentation-3.0 (MIT) and WeSpeaker (CC BY 4.0), converted to Core ML by Fluid Inference.")
    }
}
