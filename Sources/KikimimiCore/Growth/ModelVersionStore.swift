import Foundation

/// 版を残した訳 (結果の版の `VersionInfo.Origin` と同じ考え)。知らない値は manual と読む
@frozen public enum ModelVersionOrigin: String, Codable, Sendable, CaseIterable {
    /// 利用者が残した
    case manual
    /// 履歴から戻す前に、今の状態を残した
    case beforeRestore
    /// テストの結果を採る前に、今の状態を残した (後の段)
    case beforeAdoption
    /// 追加学習の前に、今の状態を残した (後の段)
    case beforeTraining
    /// テストを始める時に、今の状態を残した (どの状態で測ったかを、後で戻せるように)
    case exam

    public init(from decoder: any Decoder) throws {
        let raw = try decoder.singleValueContainer().decode(String.self)
        self = ModelVersionOrigin(rawValue: raw) ?? .manual
    }

    /// 自動で残した版か (自動の版は、新しい物から決まった数だけ残す)
    public var isAutomatic: Bool { self != .manual }
}

/// 版の数の要約 (一覧に出す)
public struct ModelVersionSummary: Codable, Hashable, Sendable {
    /// 台帳の直しの件数
    public var ledgerEntries: Int
    /// 記憶の文と訳語の数
    public var memorySentences: Int
    public var memoryTerms: Int
    /// 役目ごとのメモリの字数 (鍵は役目の名前。LLM に渡す形に整えた後の字数)
    public var instructionLengths: [String: Int]
    /// 差分の数
    public var adapters: Int

    public init(_ state: ModelState) {
        ledgerEntries = state.ledger.corrections.count
        memorySentences = state.memory.sentences.count
        memoryTerms = state.memory.terms.count
        var lengths: [String: Int] = [:]
        let keys: [(ModelRole, SettingKey)] = [(.chat, .chatInstructions), (.audit, .auditInstructions),
                                               (.translation, .translationInstructions)]
        for (role, key) in keys {
            lengths[role.rawValue] = UserInstructions.cleaned(state.string(key))?.count ?? 0
        }
        instructionLengths = lengths
        adapters = state.adapters.count
    }
}

/// 版 1 つの見出し (`index.json` の 1 件)
public struct ModelVersionInfo: Codable, Hashable, Sendable, Identifiable {
    public var id: String
    /// 保存した時
    public var saved: Date
    /// 利用者の札 (80 字まで。制御文字は空白にする)
    public var label: String
    public var origin: ModelVersionOrigin
    public var summary: ModelVersionSummary
    /// 役目ごとの指紋 (鍵は役目の名前)
    public var fingerprints: [String: String]
    /// この版が指す差分の中身の SHA-256 (blobs の掃除に使う)
    public var adapterHashes: [String]
    /// state.json が読めない (一覧を作る時に決める。ファイルには書かない)
    public var isUnreadable = false

    private enum CodingKeys: String, CodingKey { case id, saved, label, origin, summary, fingerprints, adapterHashes }

    public init(id: String, saved: Date, label: String, origin: ModelVersionOrigin, summary: ModelVersionSummary,
                fingerprints: [String: String], adapterHashes: [String]) {
        self.id = id
        self.saved = saved
        self.label = label
        self.origin = origin
        self.summary = summary
        self.fingerprints = fingerprints
        self.adapterHashes = adapterHashes
    }

    /// 札の長さの上限 (文字数)
    public static let labelLimit = 80

    /// 札を整える: 制御文字を空白にし、前後の空白を外し、80 字までにする
    public static func cleanedLabel(_ text: String) -> String {
        var scalars = String.UnicodeScalarView()
        for scalar in text.unicodeScalars {
            scalars.append(SettingTextRule.isControl(scalar) ? " " : scalar)
        }
        let trimmed = String(scalars).trimmingCharacters(in: .whitespacesAndNewlines)
        return String(trimmed.prefix(labelLimit)).trimmingCharacters(in: .whitespacesAndNewlines)
    }
}

/// モデルの状態の履歴の置き場。
///
/// 置き場は Core が決めない (アプリが、台帳と同じ親のフォルダーの下の `ModelVersions/` を渡す。確認用の起動は一時の場所)。
/// - `index.json`: 書き方の番号と、版の見出しの一覧 (新しい順)
/// - `<id>/state.json`: 版の状態 (`ModelState`)
/// - `<id>/info.json`: 版の見出し (`ModelVersionInfo`。index と同じ物を、版ごとにも持つ)
/// - `blobs/<sha256>.gguf`: 差分の中身 (同じ中身は 1 つだけ)
///
/// 決まり: 手で残した版 (`manual`) は自動では消さない。自動の版は新しい 20 個まで。
/// 自動の保存で、いちばん新しい版と中身が同じなら、新しく作らずにその版を返す。書き込みは atomic。
/// `index.json` が読めない時は、名前を変えてよけ、よけた場所を返す。
/// index が無い・読めない時や、index に載っていない版のフォルダー (保存の途中で止まった物) が在る時は、
/// 版のフォルダーの `info.json` から一覧を作り直す (履歴は、いつでも戻せるための物なので、index だけに頼らない)
public struct ModelVersionStore: Sendable {
    public let directory: URL

    /// 自動の版を残す数
    public static let automaticLimit = 20
    /// 書き方の番号
    public static let currentFormat = 1

    public init(directory: URL) {
        self.directory = directory
    }

    /// 置き場の誤り
    public enum StoreError: Error, Equatable {
        /// 版が無い
        case notFound(String)
        /// 状態に在る差分の中身が、渡されたファイルにも blobs にも無い
        case adapterMissing(String)
        /// 渡された差分のファイルの中身が、参照の SHA-256 と違う
        case adapterMismatch(expected: String, actual: String)
    }

    /// 保存の結果
    public struct SaveResult: Sendable {
        public var info: ModelVersionInfo
        /// 新しく作らず、いちばん新しい版を返した (自動の保存で、中身が同じだった)
        public var reused: Bool
        /// 読めなかった index.json をよけた場所 (よけた時だけ)
        public var setAside: URL?
    }

    /// 一覧の結果
    public struct Listing: Sendable {
        /// 版の見出し (新しい順)。state.json が読めない版には `isUnreadable` が付く
        public var versions: [ModelVersionInfo]
        /// 読めなかった index.json をよけた場所 (よけた時だけ)
        public var setAside: URL?
    }

    private struct Index: Codable {
        var format: Int
        var versions: [ModelVersionInfo]
    }

    // MARK: 場所

    var indexURL: URL { directory.appendingPathComponent("index.json") }
    var blobsURL: URL { directory.appendingPathComponent("blobs", isDirectory: true) }

    func versionURL(_ id: String) -> URL { directory.appendingPathComponent(id, isDirectory: true) }
    func stateURL(_ id: String) -> URL { versionURL(id).appendingPathComponent("state.json") }
    func infoURL(_ id: String) -> URL { versionURL(id).appendingPathComponent("info.json") }

    /// 差分の中身の置き場 (blobs/<sha256>.gguf)。無ければ nil
    public func adapterURL(sha256: String) -> URL? {
        guard Self.isHash(sha256) else { return nil }
        let url = blobsURL.appendingPathComponent(sha256 + ".gguf")
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    /// 版の id として受ける形か (道を外へ出さないため。英数字と - だけ)
    static func isSafeID(_ id: String) -> Bool {
        !id.isEmpty && id.count <= 64 && id.allSatisfy { ($0.isASCII && ($0.isLetter || $0.isNumber)) || $0 == "-" }
    }

    static func isHash(_ text: String) -> Bool {
        text.count == 64 && text.allSatisfy { $0.isHexDigit && ($0.isNumber || $0.isLowercase) }
    }

    // MARK: index

    /// index.json を読む。読めなければ、名前を変えてよける。
    /// その上で、index に載っていない版のフォルダーを、フォルダーの中身から一覧に足す (無い・読めない index は、全部をここで作り直す)
    private func readIndex(date: Date = Date()) -> (Index, URL?) {
        var index = Index(format: Self.currentFormat, versions: [])
        var aside: URL?
        if let data = try? Data(contentsOf: indexURL), !data.isEmpty {
            if let read = try? JSONInput.decode(Index.self, from: data, with: ModelState.decoder()) {
                index = read
            } else {
                let url = directory.appendingPathComponent("index.unreadable-\(Self.stamp(date)).json")
                if (try? FileManager.default.moveItem(at: indexURL, to: url)) != nil { aside = url }
            }
        }
        let known = Set(index.versions.map(\.id))
        let found = versionFolderIDs().filter { !known.contains($0) }.map(recoveredInfo)
        if !found.isEmpty {
            index.versions += found
            index.versions.sort { $0.saved > $1.saved }
        }
        return (index, aside)
    }

    /// 置き場の中の、版のフォルダーの id (blobs と、id の形でない物は除く)
    private func versionFolderIDs() -> [String] {
        let fm = FileManager.default
        let entries = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        return entries.compactMap { entry in
            let name = entry.lastPathComponent
            guard name != "blobs", Self.isSafeID(name),
                  (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true else { return nil }
            return name
        }
    }

    /// index に無い版のフォルダーから、見出しを作る。
    /// info.json が読めればそれを使う。無ければ (前の形)、state.json から作る (日付 = ファイルの日付、出どころ = manual、札 = 空)。
    /// state.json も読めなければ、空の要約で入れる (一覧では「読めない」の印が付く)
    private func recoveredInfo(_ id: String) -> ModelVersionInfo {
        if let data = try? Data(contentsOf: infoURL(id)),
           var info = try? JSONInput.decode(ModelVersionInfo.self, from: data, with: ModelState.decoder()) {
            info.id = id
            return info
        }
        let fm = FileManager.default
        let attributes = (try? fm.attributesOfItem(atPath: stateURL(id).path))
            ?? (try? fm.attributesOfItem(atPath: versionURL(id).path))
        let saved = (attributes?[.modificationDate] as? Date) ?? Date(timeIntervalSince1970: 0)
        let state = try? load(id)
        let summaryState = state ?? ModelState(settings: [:])
        return ModelVersionInfo(id: id, saved: saved, label: "", origin: .manual, summary: ModelVersionSummary(summaryState),
                                fingerprints: state?.fingerprints ?? [:],
                                adapterHashes: Array(Set((state?.adapters ?? []).map(\.sha256))).sorted())
    }

    /// 版の見出しを、版のフォルダーにも書く
    private func writeInfo(_ info: ModelVersionInfo) throws {
        try ModelState.encoder().encode(info).write(to: infoURL(info.id), options: .atomic)
    }

    private func writeIndex(_ index: Index) throws {
        try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        try ModelState.encoder().encode(index).write(to: indexURL, options: .atomic)
    }

    static func stamp(_ date: Date) -> String {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.timeZone = TimeZone(identifier: "UTC")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f.string(from: date)
    }

    // MARK: 口

    /// 一覧 (新しい順)。state.json が読めない版は、印を付けて残す
    public func list() -> Listing {
        let (index, aside) = readIndex()
        let versions = index.versions.map { info -> ModelVersionInfo in
            var info = info
            info.isUnreadable = (try? load(info.id)) == nil
            return info
        }
        return Listing(versions: versions, setAside: aside)
    }

    /// 版の状態を読む
    public func load(_ id: String) throws -> ModelState {
        guard Self.isSafeID(id) else { throw StoreError.notFound(id) }
        let data = try Data(contentsOf: stateURL(id))
        return try JSONInput.decode(ModelState.self, from: data, with: ModelState.decoder())
    }

    /// 状態を保存する。adapterFiles は、差分の SHA-256 → 今のファイルの道 (blobs に無い物だけを写す。写す前に中身を確かめる)。
    /// 自動の保存 (origin が manual でない) で、いちばん新しい版と中身が同じなら、新しく作らずにその版を返す
    @discardableResult
    public func save(_ state: ModelState, label: String = "", origin: ModelVersionOrigin,
                     adapterFiles: [String: URL] = [:], date: Date = Date()) throws -> SaveResult {
        var (index, aside) = readIndex(date: date)
        let canonical = try state.canonicalData()
        if origin.isAutomatic, let latest = index.versions.first,
           let old = try? load(latest.id), (try? old.canonicalData()) == canonical {
            return SaveResult(info: latest, reused: true, setAside: aside)
        }
        // 差分の中身を blobs に置く (同じ中身は 1 つだけ)
        let fm = FileManager.default
        for adapter in state.adapters where adapterURL(sha256: adapter.sha256) == nil {
            guard Self.isHash(adapter.sha256), let source = adapterFiles[adapter.sha256] else {
                throw StoreError.adapterMissing(adapter.sha256)
            }
            try fm.createDirectory(at: blobsURL, withIntermediateDirectories: true)
            let part = blobsURL.appendingPathComponent(".copy-\(UUID().uuidString).part")
            do {
                try fm.copyItem(at: source, to: part)
                let actual = try ModelDigest.sha256(fileAt: part)
                guard actual == adapter.sha256 else {
                    throw StoreError.adapterMismatch(expected: adapter.sha256, actual: actual)
                }
                let dest = blobsURL.appendingPathComponent(adapter.sha256 + ".gguf")
                if fm.fileExists(atPath: dest.path) {
                    try? fm.removeItem(at: part)
                } else {
                    try fm.moveItem(at: part, to: dest)
                }
            } catch {
                try? fm.removeItem(at: part)
                throw error
            }
        }
        let id = UUID().uuidString.lowercased()
        let info = ModelVersionInfo(id: id, saved: date, label: ModelVersionInfo.cleanedLabel(label), origin: origin,
                                    summary: ModelVersionSummary(state), fingerprints: state.fingerprints,
                                    adapterHashes: Array(Set(state.adapters.map(\.sha256))).sorted())
        try fm.createDirectory(at: versionURL(id), withIntermediateDirectories: true)
        try canonical.write(to: stateURL(id), options: .atomic)
        try writeInfo(info)
        index.versions.insert(info, at: 0)
        index.versions.sort { $0.saved > $1.saved }
        // 自動の版は、新しい物から決まった数だけ残す (手で残した版は数えない・消さない)
        var automatic = 0
        var dropped: [String] = []
        index.versions.removeAll { version in
            guard version.origin.isAutomatic else { return false }
            automatic += 1
            if automatic > Self.automaticLimit {
                dropped.append(version.id)
                return true
            }
            return false
        }
        try writeIndex(index)
        for old in dropped { try? fm.removeItem(at: versionURL(old)) }
        if !dropped.isEmpty { cleanBlobs(index) }
        return SaveResult(info: info, reused: false, setAside: aside)
    }

    /// 版を消す (どの版も指していない差分の中身も消す)
    public func delete(_ id: String) throws {
        var (index, _) = readIndex()
        guard Self.isSafeID(id), index.versions.contains(where: { $0.id == id }) else { throw StoreError.notFound(id) }
        index.versions.removeAll { $0.id == id }
        try writeIndex(index)
        let url = versionURL(id)
        if FileManager.default.fileExists(atPath: url.path) { try FileManager.default.removeItem(at: url) }
        cleanBlobs(index)
    }

    /// 札を変える (80 字まで。制御文字は空白に)。変えた見出しを返す
    @discardableResult
    public func rename(_ id: String, label: String) throws -> ModelVersionInfo {
        var (index, _) = readIndex()
        guard let i = index.versions.firstIndex(where: { $0.id == id }) else { throw StoreError.notFound(id) }
        index.versions[i].label = ModelVersionInfo.cleanedLabel(label)
        if FileManager.default.fileExists(atPath: versionURL(id).path) { try writeInfo(index.versions[i]) }
        try writeIndex(index)
        return index.versions[i]
    }

    /// どの版も指していない差分の中身を消す。指しているかは、一覧の見出しと、置き場に在る全部の state.json から決める。
    /// 読めない state.json が 1 つでも在れば、何も消さない (その版が指す中身かもしれないため)
    private func cleanBlobs(_ index: Index) {
        let fm = FileManager.default
        guard let blobs = try? fm.contentsOfDirectory(at: blobsURL, includingPropertiesForKeys: nil) else { return }
        var used = Set(index.versions.flatMap(\.adapterHashes))
        let entries = (try? fm.contentsOfDirectory(at: directory, includingPropertiesForKeys: [.isDirectoryKey])) ?? []
        for entry in entries where entry.lastPathComponent != "blobs"
            && (try? entry.resourceValues(forKeys: [.isDirectoryKey]).isDirectory) == true {
            let state = entry.appendingPathComponent("state.json")
            guard fm.fileExists(atPath: state.path) else { continue }
            guard let data = try? Data(contentsOf: state),
                  let decoded = try? JSONInput.decode(ModelState.self, from: data, with: ModelState.decoder()) else { return }
            used.formUnion(decoded.adapters.map(\.sha256))
        }
        for blob in blobs where blob.pathExtension == "gguf" {
            let hash = blob.deletingPathExtension().lastPathComponent
            if !used.contains(hash) { try? fm.removeItem(at: blob) }
        }
    }
}

// MARK: 戻す時の案

/// 履歴から戻す時の案: 何が変わるかと、当てられない物。実際に当てるのはアプリの側
public struct RestorePlan: Equatable, Sendable {
    /// 当てられない物 1 つ
    @frozen public enum Blocked: Equatable, Sendable {
        /// 戻す先のモデルが、今は入っていない (その設定は今のままにする)。key は `SettingKey` の名前
        case modelNotInstalled(key: String, value: String)
        /// 戻す先の差分の中身が、置き場に無い (その差分は戻さない)
        case adapterMissing(AdapterReference)
    }

    /// 今の状態から、戻す先の状態への違い (当てられない物も含む)
    public var diff: ModelStateDiff
    /// 当てられない物
    public var blocked: [Blocked]
    /// 当てる設定 (戻す先の値。当てられない物と、状態に入らない設定は入らない)
    public var settings: [String: SettingValue]
    /// 戻す差分 (中身が置き場に在る物)
    public var adapters: [AdapterReference]

    /// current: 今の状態。target: 戻す先の状態。
    /// installedLLMs: 入っている LLM の設定の値 (`llmModelID`・`chatLLMModelID` に書く値)。
    /// installedWhisperModels: 入っている文字起こしのモデルの id。availableAdapters: 置き場に中身が在る差分の SHA-256
    public init(current: ModelState, target: ModelState, installedLLMs: Set<String>, installedWhisperModels: Set<String>,
                availableAdapters: Set<String>) {
        diff = ModelState.diff(from: current, to: target)
        var blocked: [Blocked] = []
        var settings: [String: SettingValue] = [:]
        for change in diff.settings {
            guard let key = SettingKey(rawValue: change.key), !key.modelRoles.isEmpty, let value = change.after else { continue }
            if case .string(let id) = value {
                let missing: Bool
                switch key {
                case .llmModelID: missing = !installedLLMs.contains(id)
                // 空の文は「監査・翻訳と同じ」なので、いつでも戻せる
                case .chatLLMModelID: missing = !id.isEmpty && !installedLLMs.contains(id)
                case .modelID: missing = !installedWhisperModels.contains(id)
                default: missing = false
                }
                if missing {
                    blocked.append(.modelNotInstalled(key: key.rawValue, value: id))
                    continue
                }
            }
            settings[key.rawValue] = value
        }
        var adapters: [AdapterReference] = []
        for adapter in target.adapters {
            if availableAdapters.contains(adapter.sha256) {
                adapters.append(adapter)
            } else if !current.adapters.contains(adapter) {
                blocked.append(.adapterMissing(adapter))
            } else {
                adapters.append(adapter)
            }
        }
        self.blocked = blocked
        self.settings = settings
        self.adapters = adapters
    }

    /// 当てられない物が無い
    public var isComplete: Bool { blocked.isEmpty }
}

extension ModelVersionStore {
    /// 戻す時の案 (置き場に中身が在る差分を、この置き場から決める)
    public func restorePlan(current: ModelState, target: ModelState, installedLLMs: Set<String>,
                            installedWhisperModels: Set<String>) -> RestorePlan {
        let available = Set(target.adapters.map(\.sha256).filter { adapterURL(sha256: $0) != nil })
        return RestorePlan(current: current, target: target, installedLLMs: installedLLMs,
                           installedWhisperModels: installedWhisperModels, availableAdapters: available)
    }
}
