import CryptoKit
import Foundation

// MARK: 値の形

/// 設定の値を JSON に書く形: `{"bool": true}`・`{"string": "…"}`・`{"double": 320}`。
/// 種類の名前を書くのは、読む時に、真偽と数を取り違えないため
extension SettingValue: Codable {
    private enum CodingKeys: String, CodingKey { case bool, string, double }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        if let value = try c.decodeIfPresent(Bool.self, forKey: .bool) {
            self = .bool(value)
        } else if let value = try c.decodeIfPresent(String.self, forKey: .string) {
            self = .string(value)
        } else if let value = try c.decodeIfPresent(Double.self, forKey: .double) {
            self = .double(value)
        } else {
            throw DecodingError.dataCorrupted(DecodingError.Context(codingPath: decoder.codingPath,
                                                                    debugDescription: "a setting value needs bool, string or double"))
        }
    }

    public func encode(to encoder: any Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        switch self {
        case .bool(let value): try c.encode(value, forKey: .bool)
        case .string(let value): try c.encode(value, forKey: .string)
        case .double(let value): try c.encode(value, forKey: .double)
        }
    }

    /// 指紋に使う、決まった書き方の文 (種類の印 + 値)
    var canonical: String {
        switch self {
        case .bool(let value): return "b:\(value)"
        case .string(let value): return "s:" + value
        case .double(let value): return "d:" + String(value)
        }
    }
}

extension AdapterKind: Codable {}

/// 差分 (LoRA) のファイル 1 つの参照。中身は持たない (中身は `ModelVersionStore` の blobs に、SHA-256 の名前で 1 つだけ置く)
public struct AdapterReference: Codable, Hashable, Sendable {
    /// 監査用か翻訳用か
    public var kind: AdapterKind
    /// どの LLM の差分か (`AdapterFiles.url(forModelKey:kind:)` の key)
    public var modelKey: String
    /// ファイルの名前 (表示に使う)
    public var fileName: String
    /// 大きさ (バイト)
    public var size: Int64
    /// 中身の SHA-256 (16 進の小文字)
    public var sha256: String

    public init(kind: AdapterKind, modelKey: String, fileName: String, size: Int64, sha256: String) {
        self.kind = kind
        self.modelKey = modelKey
        self.fileName = fileName
        self.size = size
        self.sha256 = sha256
    }
}

/// 土台のモデルのファイル 1 つ (名前と大きさ。数 GB の中身はハッシュしない)
public struct ModelFileReference: Codable, Hashable, Sendable {
    public var fileName: String
    public var size: Int64

    public init(fileName: String, size: Int64) {
        self.fileName = fileName
        self.size = size
    }
}

/// 土台のモデルの名前。戻さない (指紋と表示にだけ使う。土台を入れ替えるのは利用者)
public struct BaseModels: Codable, Hashable, Sendable {
    /// 監査・翻訳の LLM (入っていなければ nil)
    public var llm: ModelFileReference?
    /// チャットの LLM。nil は「監査・翻訳と同じ」
    public var chatLLM: ModelFileReference?
    /// 文字起こしのモデルの id (`ModelCatalog`)
    public var whisperModelID: String?

    public init(llm: ModelFileReference? = nil, chatLLM: ModelFileReference? = nil, whisperModelID: String? = nil) {
        self.llm = llm
        self.chatLLM = chatLLM
        self.whisperModelID = whisperModelID
    }
}

/// 中身の SHA-256 を出す所 (16 進の小文字)
public enum ModelDigest {
    public static func sha256(_ data: Data) -> String {
        SHA256.hash(data: data).map { String(format: "%02x", $0) }.joined()
    }

    public static func sha256(_ text: String) -> String {
        sha256(Data(text.utf8))
    }

    /// ファイルの SHA-256。大きいファイルでもメモリを食わないよう、少しずつ読む
    public static func sha256(fileAt url: URL) throws -> String {
        let handle = try FileHandle(forReadingFrom: url)
        defer { try? handle.close() }
        var hasher = SHA256()
        while true {
            let chunk = try autoreleasepool { try handle.read(upToCount: 4 << 20) }
            guard let chunk, !chunk.isEmpty else { break }
            hasher.update(data: chunk)
        }
        return hasher.finalize().map { String(format: "%02x", $0) }.joined()
    }
}

// MARK: 状態

/// モデルの状態の写し: 状態に入る設定の値・台帳・訳の記憶・差分の参照・土台のモデルの名前。
///
/// Core は、設定の置き場やファイルの道を自分で読まない。作るのに要る値は、アプリの側が渡す。
/// 台帳と記憶は、それぞれのファイルと同じ形で持つ (戻す時に、元の保存の道 `save(to:)` をそのまま通せる)
public struct ModelState: Codable, Sendable, Equatable {
    /// 書き方の番号
    public static let currentFormat = 1

    public var format: Int
    /// 状態に入る設定 (`SettingKey.modelRoles` が空でない物) の値。鍵は `SettingKey` の名前
    public var settings: [String: SettingValue]
    /// 学習した直しの台帳 (`learned-corrections.json` と同じ形)
    public var ledger: CorrectionLedger
    /// 訳の記憶 (`translation-memory.json` と同じ形)
    public var memory: TranslationMemory
    /// 差分の参照 (今の LLM の物だけを渡す)
    public var adapters: [AdapterReference]
    /// 土台のモデルの名前 (戻さない)
    public var base: BaseModels

    /// settings のうち、状態に入らない鍵 (`modelRoles` が空) は捨てる
    public init(settings: [SettingKey: SettingValue], ledger: CorrectionLedger = CorrectionLedger(),
                memory: TranslationMemory = TranslationMemory(), adapters: [AdapterReference] = [],
                base: BaseModels = BaseModels()) {
        format = Self.currentFormat
        var kept: [String: SettingValue] = [:]
        for (key, value) in settings where !key.modelRoles.isEmpty {
            kept[key.rawValue] = value
        }
        self.settings = kept
        self.ledger = ledger
        self.memory = memory
        self.adapters = adapters
        self.base = base
    }

    private enum CodingKeys: String, CodingKey { case format, settings, ledger, memory, adapters, base }

    public init(from decoder: any Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        format = try c.decodeIfPresent(Int.self, forKey: .format) ?? Self.currentFormat
        settings = try c.decodeIfPresent([String: SettingValue].self, forKey: .settings) ?? [:]
        ledger = try c.decodeIfPresent(CorrectionLedger.self, forKey: .ledger) ?? CorrectionLedger()
        memory = try c.decodeIfPresent(TranslationMemory.self, forKey: .memory) ?? TranslationMemory()
        adapters = try c.decodeIfPresent([AdapterReference].self, forKey: .adapters) ?? []
        base = try c.decodeIfPresent(BaseModels.self, forKey: .base) ?? BaseModels()
    }

    // MARK: 値を読む

    /// 設定の値。状態に無い時は、設定の定義の既定の値 (既定も無ければ nil)
    public func value(_ key: SettingKey) -> SettingValue? {
        settings[key.rawValue] ?? key.definition.defaultValue
    }

    public func bool(_ key: SettingKey) -> Bool {
        if case .bool(let value)? = value(key) { return value }
        return false
    }

    public func string(_ key: SettingKey) -> String {
        if case .string(let value)? = value(key) { return value }
        return ""
    }

    // MARK: 読み書き

    /// 状態を JSON にする書き方 (鍵の順を決め、日付は台帳と記憶のファイルと同じ ISO 8601)
    public static func encoder() -> JSONEncoder {
        let encoder = JSONEncoder()
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        encoder.dateEncodingStrategy = .iso8601
        return encoder
    }

    public static func decoder() -> JSONDecoder {
        let decoder = JSONDecoder()
        decoder.dateDecodingStrategy = .iso8601
        return decoder
    }

    /// 決まった書き方の JSON。中身が同じなら、同じバイト列になる (日付は秒まで。保存して読み直した物とも比べられる)
    public func canonicalData() throws -> Data {
        try Self.encoder().encode(self)
    }

    // MARK: 指紋

    /// 役目の出力を変える物だけから作る指紋 (SHA-256 の 16 進)。並びの順に依らない
    public func fingerprint(for role: ModelRole) -> String {
        ModelDigest.sha256(fingerprintLines(for: role).joined(separator: "\n"))
    }

    /// 全部の役目の指紋 (鍵は役目の名前)
    public var fingerprints: [String: String] {
        Dictionary(uniqueKeysWithValues: ModelRole.allCases.map { ($0.rawValue, fingerprint(for: $0)) })
    }

    /// 指紋の元の行 (並べ替えてから使う)
    func fingerprintLines(for role: ModelRole) -> [String] {
        var lines = ["role|" + role.rawValue]
        // 設定
        for key in SettingKey.modelStateKeys where key.modelRoles.contains(role) {
            // チャットは、チャットの LLM が「監査・翻訳と同じ」(空) の時だけ、監査・翻訳の LLM を見る
            if role == .chat, key == .llmModelID, !string(.chatLLMModelID).isEmpty { continue }
            lines.append("setting|" + key.rawValue + "|" + fingerprintValue(key))
        }
        // 台帳 (使う設定が入の時だけ。監査の規則・語彙のヒントの両方に効く)
        if SettingKey.useLedger.modelRoles.contains(role), bool(.useLedger) {
            lines += Self.ledgerLines(ledger)
        }
        // 訳の記憶 (翻訳だけ)
        if role == .translation {
            lines += Self.memoryLines(memory, reuse: bool(.reuseTranslationMemory))
        }
        // 差分 (使う設定が入の時だけ。その役目の種類の物)
        if SettingKey.useAdapter.modelRoles.contains(role), bool(.useAdapter) {
            let kind: AdapterKind = role == .audit ? .audit : .translation
            for adapter in adapters where adapter.kind == kind {
                lines.append("adapter|" + adapter.kind.rawValue + "|" + adapter.modelKey + "|" + adapter.sha256)
            }
        }
        // 土台
        switch role {
        case .transcription:
            lines.append("base|whisper|" + (base.whisperModelID ?? ""))
        case .audit, .translation:
            lines.append("base|llm|" + Self.fileLine(base.llm))
        case .chat:
            lines.append("base|chat|" + Self.fileLine(base.chatLLM ?? base.llm))
        }
        return lines.sorted()
    }

    /// 設定の値の、指紋に使う書き方。役目への指示は、LLM に渡す形に整えた文で見る (前後の空白だけの違いでは変わらない)
    private func fingerprintValue(_ key: SettingKey) -> String {
        switch key {
        case .chatInstructions, .auditInstructions, .translationInstructions:
            return "s:" + (UserInstructions.cleaned(string(key)) ?? "")
        default:
            return value(key)?.canonical ?? "-"
        }
    }

    private static func fileLine(_ file: ModelFileReference?) -> String {
        file.map { $0.fileName + "|" + String($0.size) } ?? "-"
    }

    /// 台帳の、出力を変える所だけ (誤り・正しい形・言語・効いているか・止められているか・自動で当てるか・自分で書いたか)。
    /// 数えた回数・日付・例の行は入れない (それだけの変化では、監査の出力は変わらない)。
    /// 効いても止めてもいない直し (反映と元に戻すが同じ数) は、どの出力も変えないので入れない
    static func ledgerLines(_ ledger: CorrectionLedger) -> [String] {
        ledger.corrections.filter { $0.isActive || $0.isBlocked }.map { c in
            ["ledger", c.wrong, c.right, c.language ?? "", c.isActive ? "active" : "-", c.isBlocked ? "blocked" : "-",
             c.isAutomatic ? "auto" : "-", c.taught ? "taught" : "-"].joined(separator: "|")
        }
    }

    /// 記憶の、出力を変える所 (文・訳・訳す先・取り分けの印・訳語・覚えた決まり・止めた検査)。
    /// 文と訳語と決まりは、次の翻訳に使う設定 (reuse) が入の時だけ。止めた検査は、reuse に関わらず効く (`TranslationMemory.lookup(target:reuse:)`)
    static func memoryLines(_ memory: TranslationMemory, reuse: Bool) -> [String] {
        var lines: [String] = []
        if reuse {
            // 同じ文が 2 つ在れば、新しく直した方が使われる (`TranslationMemoryLookup`)
            var sentences: [String: RememberedTranslation] = [:]
            for entry in memory.sentences {
                let key = TranslationMemory.normalizedTarget(entry.target) + "|" + TranslationMemory.normalizedSource(entry.source)
                if let old = sentences[key], old.updated > entry.updated { continue }
                sentences[key] = entry
            }
            for (key, entry) in sentences {
                lines.append("memory|sentence|" + key + "|" + entry.translation.trimmingCharacters(in: .whitespacesAndNewlines)
                             + "|" + (entry.heldOut ? "heldOut" : "-"))
            }
            // 同じ原語が 2 つ在れば、新しく決めた方が使われる
            var terms: [String: TermPair] = [:]
            for pair in memory.terms {
                let key = TranslationMemory.normalizedTarget(pair.target) + "|" + pair.source.lowercased()
                if let old = terms[key], old.updated > pair.updated { continue }
                terms[key] = pair
            }
            for (key, pair) in terms {
                lines.append("memory|term|" + key + "|" + pair.source + "|" + pair.translation)
            }
            // 覚えた決まり (訳す先・そろえた文・例)。並びは指紋の行を並べ替えるので、入れた順には依らない。
            // 例は依頼の文に入るので含める (例が無い時は、例を足す前の行と同じ)。出どころは訳を変えないので含めない
            for rule in memory.rules {
                lines.append("memory|rule|" + TranslationMemory.normalizedTarget(rule.target) + "|"
                             + TranslationRule.normalized(rule.text) + rule.examplesKey)
            }
        }
        for count in memory.suppressedGate {
            lines.append("memory|gate|" + TranslationMemory.normalizedTarget(count.target) + "|" + count.check)
        }
        return lines
    }
}

// MARK: 違いの要約

/// 2 つの状態の違いの要約 (履歴の画面と、戻す時の案に使う)
public struct ModelStateDiff: Equatable, Sendable {
    /// 足された・消えた・変わった
    @frozen public enum Change: String, Codable, Sendable {
        case added, removed, changed
    }

    /// 変わった設定 1 つ
    public struct SettingChange: Equatable, Sendable {
        /// `SettingKey` の名前
        public var key: String
        public var before: SettingValue?
        public var after: SettingValue?
    }

    /// 台帳の違いの見本 1 つ
    public struct LedgerSample: Equatable, Sendable {
        public var wrong: String
        public var right: String
        public var language: String?
        public var change: Change
    }

    /// 差分の違い 1 つ (種類とモデルの鍵が同じ物を、同じ場所と見る。中身が違えば `changed` = 入れ替わった)
    public struct AdapterChange: Equatable, Sendable {
        public var kind: AdapterKind
        public var modelKey: String
        public var before: AdapterReference?
        public var after: AdapterReference?
        public var change: Change
    }

    /// 見本の数の上限
    public static let sampleLimit = 5

    public var settings: [SettingChange] = []
    public var ledgerAdded = 0
    public var ledgerRemoved = 0
    public var ledgerChanged = 0
    /// 台帳の違いの見本 (多くて 5 つ。足された・消えた・変わったの順)
    public var ledgerSamples: [LedgerSample] = []
    public var memorySentencesAdded = 0
    public var memorySentencesRemoved = 0
    public var memorySentencesChanged = 0
    public var memoryTermsAdded = 0
    public var memoryTermsRemoved = 0
    public var memoryTermsChanged = 0
    /// 覚えた決まり (同じ決まり = 訳す先とそろえた文。文が変われば、消えて足された物と数える)
    public var memoryRulesAdded = 0
    public var memoryRulesRemoved = 0
    /// 止めた検査の組が変わった
    public var gateChanged = false
    public var adapters: [AdapterChange] = []
    public var baseBefore = BaseModels()
    public var baseAfter = BaseModels()
    /// 指紋が変わった役目 (`ModelRole.allCases` の順)
    public var roles: [ModelRole] = []

    public init() {}

    public var baseChanged: Bool { baseBefore != baseAfter }

    /// 違いが 1 つも無い
    public var isEmpty: Bool {
        settings.isEmpty && ledgerAdded == 0 && ledgerRemoved == 0 && ledgerChanged == 0
            && memorySentencesAdded == 0 && memorySentencesRemoved == 0 && memorySentencesChanged == 0
            && memoryTermsAdded == 0 && memoryTermsRemoved == 0 && memoryTermsChanged == 0
            && memoryRulesAdded == 0 && memoryRulesRemoved == 0 && !gateChanged
            && adapters.isEmpty && !baseChanged
    }
}

extension ModelState {
    /// before から after への違い
    public static func diff(from before: ModelState, to after: ModelState) -> ModelStateDiff {
        var d = ModelStateDiff()
        // 設定 (どちらかに在る鍵。無い方は既定の値と比べる)
        let keys = Set(before.settings.keys).union(after.settings.keys)
        let order = SettingKey.allCases.map(\.rawValue)
        for key in keys.sorted(by: { (order.firstIndex(of: $0) ?? 999, $0) < (order.firstIndex(of: $1) ?? 999, $1) }) {
            let known = SettingKey(rawValue: key)
            let a = before.settings[key] ?? known?.definition.defaultValue
            let b = after.settings[key] ?? known?.definition.defaultValue
            if a != b { d.settings.append(ModelStateDiff.SettingChange(key: key, before: a, after: b)) }
        }
        // 台帳 (同じ組 = `CorrectionLedger.key`。変わった = 言語・回数・自分で書いたか・例の行のどれかが違う)
        func ledgerMap(_ ledger: CorrectionLedger) -> [String: LearnedCorrection] {
            var map: [String: LearnedCorrection] = [:]
            for c in ledger.corrections { map[CorrectionLedger.key(c.wrong, c.right)] = c }
            return map
        }
        let la = ledgerMap(before.ledger), lb = ledgerMap(after.ledger)
        var added: [ModelStateDiff.LedgerSample] = [], removed: [ModelStateDiff.LedgerSample] = []
        var changed: [ModelStateDiff.LedgerSample] = []
        for key in Set(la.keys).union(lb.keys).sorted() {
            switch (la[key], lb[key]) {
            case (nil, let c?):
                added.append(ModelStateDiff.LedgerSample(wrong: c.wrong, right: c.right, language: c.language, change: .added))
            case (let c?, nil):
                removed.append(ModelStateDiff.LedgerSample(wrong: c.wrong, right: c.right, language: c.language, change: .removed))
            case (let x?, let y?):
                if x.wrong != y.wrong || x.right != y.right || x.language != y.language || x.accepted != y.accepted
                    || x.rejected != y.rejected || x.taught != y.taught || x.example != y.example {
                    changed.append(ModelStateDiff.LedgerSample(wrong: y.wrong, right: y.right, language: y.language, change: .changed))
                }
            case (nil, nil):
                break
            }
        }
        d.ledgerAdded = added.count
        d.ledgerRemoved = removed.count
        d.ledgerChanged = changed.count
        d.ledgerSamples = Array((added + removed + changed).prefix(ModelStateDiff.sampleLimit))
        // 記憶の文 (同じ文 = 訳す先とそろえた原文。変わった = 訳か取り分けの印が違う)
        func sentenceMap(_ memory: TranslationMemory) -> [String: RememberedTranslation] {
            var map: [String: RememberedTranslation] = [:]
            for e in memory.sentences {
                map[TranslationMemory.normalizedTarget(e.target) + "\u{1}" + TranslationMemory.normalizedSource(e.source)] = e
            }
            return map
        }
        let sa = sentenceMap(before.memory), sb = sentenceMap(after.memory)
        d.memorySentencesAdded = Set(sb.keys).subtracting(sa.keys).count
        d.memorySentencesRemoved = Set(sa.keys).subtracting(sb.keys).count
        d.memorySentencesChanged = Set(sa.keys).intersection(sb.keys).filter { key in
            guard let x = sa[key], let y = sb[key] else { return false }
            return x.translation != y.translation || x.heldOut != y.heldOut
        }.count
        // 訳語の対 (同じ対 = 訳す先と原語 (大文字小文字を区別しない))
        func termMap(_ memory: TranslationMemory) -> [String: TermPair] {
            var map: [String: TermPair] = [:]
            for t in memory.terms { map[TranslationMemory.normalizedTarget(t.target) + "\u{1}" + t.source.lowercased()] = t }
            return map
        }
        let ta = termMap(before.memory), tb = termMap(after.memory)
        d.memoryTermsAdded = Set(tb.keys).subtracting(ta.keys).count
        d.memoryTermsRemoved = Set(ta.keys).subtracting(tb.keys).count
        d.memoryTermsChanged = Set(ta.keys).intersection(tb.keys).filter { ta[$0]?.translation != tb[$0]?.translation }.count
        func ruleKeys(_ memory: TranslationMemory) -> Set<String> {
            // 例が違えば、別の決まりとして数える (消した 1 つと足した 1 つ)
            Set(memory.rules.map { TranslationMemory.normalizedTarget($0.target) + "\u{1}" + TranslationRule.normalized($0.text)
                + $0.examplesKey })
        }
        let ra = ruleKeys(before.memory), rb = ruleKeys(after.memory)
        d.memoryRulesAdded = rb.subtracting(ra).count
        d.memoryRulesRemoved = ra.subtracting(rb).count
        func suppressed(_ memory: TranslationMemory) -> Set<String> {
            Set(memory.suppressedGate.map { TranslationMemory.normalizedTarget($0.target) + "|" + $0.check })
        }
        d.gateChanged = suppressed(before.memory) != suppressed(after.memory)
        // 差分
        func adapterMap(_ list: [AdapterReference]) -> [String: AdapterReference] {
            var map: [String: AdapterReference] = [:]
            for a in list { map[a.kind.rawValue + "\u{1}" + a.modelKey] = a }
            return map
        }
        let aa = adapterMap(before.adapters), ab = adapterMap(after.adapters)
        for key in Set(aa.keys).union(ab.keys).sorted() {
            let x = aa[key], y = ab[key]
            guard let any = y ?? x else { continue }
            let change: ModelStateDiff.Change
            if x == nil {
                change = .added
            } else if y == nil {
                change = .removed
            } else if x?.sha256 != y?.sha256 {
                change = .changed
            } else {
                continue
            }
            d.adapters.append(ModelStateDiff.AdapterChange(kind: any.kind, modelKey: any.modelKey, before: x, after: y,
                                                           change: change))
        }
        d.baseBefore = before.base
        d.baseAfter = after.base
        d.roles = ModelRole.allCases.filter { before.fingerprint(for: $0) != after.fingerprint(for: $0) }
        return d
    }
}
