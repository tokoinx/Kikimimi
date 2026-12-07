import Foundation

/// チャットの LLM に見せる、アプリの今の状態 (アプリが埋める、値だけの物)。
/// 文 (英語。LLM への物なので訳さない) は、ここの純粋な関数が作る。
/// 題などの外から来る文は、指示の枠を壊さない形にしてから入れる (`clean`)。文字起こしの本文は入れない
public struct ChatAppState: Sendable, Equatable {
    /// モデル 1 つ (文字起こし・LLM)
    public struct Model: Sendable, Equatable {
        public var id: String
        /// 英語の名前 (文字起こしのモデルは「Whisper 」から始まる)
        public var name: String
        public var downloaded: Bool
        public var sizeMB: Int
        /// 取っている途中なら、進み (0〜100)
        public var downloadingPercent: Int?
        /// 勧めるメモリ (GB。LLM だけ)
        public var recommendedMemoryGB: Int?

        public init(id: String, name: String, downloaded: Bool, sizeMB: Int, downloadingPercent: Int? = nil,
                    recommendedMemoryGB: Int? = nil) {
            self.id = id
            self.name = name
            self.downloaded = downloaded
            self.sizeMB = sizeMB
            self.downloadingPercent = downloadingPercent
            self.recommendedMemoryGB = recommendedMemoryGB
        }
    }

    /// 話者分離のモデル (id は speakers)
    public struct SpeakerModel: Sendable, Equatable {
        public var downloaded: Bool
        public var downloadingPercent: Int?
        public var sizeMB: Int

        public init(downloaded: Bool, downloadingPercent: Int? = nil, sizeMB: Int = DiarizerModelSpec.approximateMegabytes) {
            self.downloaded = downloaded
            self.downloadingPercent = downloadingPercent
            self.sizeMB = sizeMB
        }
    }

    /// 結果の状態
    public enum ResultStatus: Sendable, Equatable {
        case done
        case transcribing(percent: Int?)
        case waiting
        case failed
    }

    /// 結果 1 つ
    public struct Result: Sendable, Equatable {
        public var title: String
        /// 長さ (秒。分からなければ nil)
        public var durationSeconds: Double?
        /// 話されている言語 (英語の名前。分からなければ nil)
        public var language: String?
        public var lineCount: Int
        /// 訳した先の言語 (英語の名前)。訳が無ければ nil
        public var translatedInto: String?
        public var hasSummary: Bool
        public var hasMinutes: Bool
        public var status: ResultStatus
        public var isOpen: Bool

        public init(title: String, durationSeconds: Double?, language: String?, lineCount: Int, translatedInto: String?,
                    hasSummary: Bool, hasMinutes: Bool, status: ResultStatus = .done, isOpen: Bool = false) {
            self.title = title
            self.durationSeconds = durationSeconds
            self.language = language
            self.lineCount = lineCount
            self.translatedInto = translatedInto
            self.hasSummary = hasSummary
            self.hasMinutes = hasMinutes
            self.status = status
            self.isOpen = isOpen
        }
    }

    /// 今は変えられない設定と、その訳 (英語)
    public struct BlockedSetting: Sendable, Equatable {
        public var key: String
        public var reason: String

        public init(key: String, reason: String) {
            self.key = key
            self.reason = reason
        }
    }

    /// 一覧に出す結果の数 (番号 1〜8)
    public static let maxResults = 8
    /// 題などを切る長さ (字数)
    public static let maxTitleLength = 60

    public var transcriptionModels: [Model]
    /// 今使っている文字起こしのモデルの id
    public var transcriptionInUse: String
    public var llms: [Model]
    /// 取り込んだ GGUF のファイル名
    public var importedLLMs: [String]
    /// 監査・翻訳の LLM の id (取り込んだ物は `file:` から始まる)
    public var auditLLM: String
    /// チャットの LLM の id。nil なら監査・翻訳と同じ
    public var chatLLM: String?
    public var speakers: SpeakerModel
    /// この Mac のメモリ (GB)
    public var memoryGB: Int
    /// ライブラリの結果の数
    public var libraryCount: Int
    /// 新しい順の結果 (8 つまで。番号は 1 から)
    public var results: [Result]
    /// 開いている結果が、上の 8 つの中に無い時の、その結果
    public var openResultOutside: Result?
    /// 今している事 (英語の短い文。無ければ空)
    public var busy: [String]
    /// 前の回の動作の結果 (英語の短い文。3 つまで)
    public var lastTurn: [String]
    /// 今は変えられない設定
    public var blockedSettings: [BlockedSetting]

    public init(transcriptionModels: [Model], transcriptionInUse: String, llms: [Model], importedLLMs: [String] = [],
                auditLLM: String, chatLLM: String? = nil, speakers: SpeakerModel, memoryGB: Int, libraryCount: Int,
                results: [Result], openResultOutside: Result? = nil, busy: [String] = [], lastTurn: [String] = [],
                blockedSettings: [BlockedSetting] = []) {
        self.transcriptionModels = transcriptionModels
        self.transcriptionInUse = transcriptionInUse
        self.llms = llms
        self.importedLLMs = importedLLMs
        self.auditLLM = auditLLM
        self.chatLLM = chatLLM
        self.speakers = speakers
        self.memoryGB = memoryGB
        self.libraryCount = libraryCount
        self.results = Array(results.prefix(Self.maxResults))
        self.openResultOutside = openResultOutside
        self.busy = busy
        self.lastTurn = Array(lastTurn.suffix(3))
        self.blockedSettings = blockedSettings
    }

    // MARK: - 文

    /// 状況の文 (枠の `<app_state>` は付けない)。設定の今の値は `access` から読む。
    /// モデルは名前で書く (id のままだと、LLM が id のまま答える)。id と大きさは、system の文の一覧に在る
    public func text(catalog: [ChatSettingItem], access: ChatSettingsAccess) -> String {
        var lines = modelLines()
        lines += resultLines()
        lines += Self.settingsLines(catalog: catalog, access: access, blocked: blockedSettings)
        lines.append("Busy with: " + (busy.isEmpty ? "nothing" : busy.map { Self.clean($0, limit: 120) }.joined(separator: "; ")) + ".")
        lines.append("Last turn: " + (lastTurn.isEmpty ? "none" : lastTurn.map { Self.clean($0, limit: 120) }.joined(separator: "; ")) + ".")
        return lines.joined(separator: "\n")
    }

    /// 話者分離のモデルの、状況の文での名前
    static let speakerModelName = "the speaker model"

    /// モデルの 4 行 (使っている物・手元に在る物・無い物・取っている途中とメモリ)
    func modelLines() -> [String] {
        let transcription = transcriptionModels.first { $0.id == transcriptionInUse }.map { Self.clean($0.name) }
            ?? Self.clean(transcriptionInUse)
        let audit = llmName(auditLLM)
        // チャットの LLM が「監査と同じ」の時も、その名前を書く
        let chat = chatLLM.map(llmName) ?? audit
        var lines = ["Models in use: " + transcription + " for transcription; " + audit + " for audit and translation; "
                     + chat + " for this chat."]
        // 種類ごとに、手元に在る数と名前を書く (小さい LLM に数えさせない・表から拾わせない)
        let whisperHave = transcriptionModels.filter(\.downloaded).map { Self.clean($0.name) }
        let whisperMissing = transcriptionModels.filter { !$0.downloaded }.map { Self.clean($0.name) }
        lines.append("Transcription models downloaded (\(whisperHave.count)): " + Self.list(whisperHave) + ". Not downloaded: "
                     + Self.list(whisperMissing) + ".")
        // 取り込んだ GGUF も、手元の LLM に数える
        let llmHave = llms.filter(\.downloaded).map { Self.clean($0.name) } + importedLLMs.map { "file:" + Self.clean($0) }
        let llmMissing = llms.filter { !$0.downloaded }.map { Self.clean($0.name) }
        lines.append("LLMs downloaded (\(llmHave.count)): " + Self.list(llmHave) + ". Not downloaded: " + Self.list(llmMissing) + ".")
        let speakerState: String
        if let percent = speakers.downloadingPercent {
            speakerState = "downloading \(percent)%"
        } else {
            speakerState = speakers.downloaded ? "downloaded" : "not downloaded"
        }
        var downloading = (transcriptionModels + llms).compactMap { model in
            model.downloadingPercent.map { Self.clean(model.name) + " \($0)%" }
        }
        if let percent = speakers.downloadingPercent { downloading.append(Self.speakerModelName + " \(percent)%") }
        lines.append("Speaker model: " + speakerState + ". Downloading now: " + Self.list(downloading)
                     + ". Memory of this Mac: \(memoryGB) GB.")
        return lines
    }

    func resultLines() -> [String] {
        var lines: [String] = []
        if libraryCount == 0 && results.isEmpty {
            lines.append("Results: none in the library.")
        } else if libraryCount > results.count {
            lines.append("Results (\(libraryCount) in the library; the newest \(results.count)):")
        } else {
            lines.append("Results (\(libraryCount) in the library):")
        }
        for (index, result) in results.enumerated() {
            lines.append("\(index + 1). " + Self.describe(result))
        }
        if let outside = openResultOutside {
            lines.append("Open result (not in the list above, no number): " + Self.describe(outside))
        } else if !results.contains(where: \.isOpen) {
            lines.append("No result is open.")
        }
        if let summary = summaryLine() { lines.append(summary) }
        return lines
    }

    /// 結果のまとめの 1 行 (訳・要約・議事録の在る結果を、番号で)。結果が 1 つも無い時は nil。
    /// 一覧の外の開いている結果は `the open result` と書く
    func summaryLine() -> String? {
        var listed: [(name: String, result: Result)] = results.enumerated().map { ("\($0.offset + 1)", $0.element) }
        if let outside = openResultOutside { listed.append(("the open result", outside)) }
        guard !listed.isEmpty else { return nil }
        let done = listed.filter { $0.result.status == .done }
        func names(_ items: [(name: String, result: Result)]) -> String {
            items.isEmpty ? "none" : items.map(\.name).joined(separator: ", ")
        }
        let translated = done.compactMap { item in
            item.result.translatedInto.map { item.name + " (into " + Self.clean($0, limit: 40) + ")" }
        }
        return "Results with a translation: " + Self.list(translated) + ". Results with a summary: "
            + names(done.filter { $0.result.hasSummary }) + ". Results with minutes: " + names(done.filter { $0.result.hasMinutes }) + "."
    }

    /// 結果 1 つの文。訳・要約・議事録は、無い時も書く (省くと、LLM が読み落とす)。
    /// 文字起こしの途中・待ち・失敗は、長さの後ろに、その語だけ。長さ・言語が分からない時は、その項目を書かない
    static func describe(_ result: Result) -> String {
        var parts = ["\"" + clean(result.title) + "\"" + (result.isOpen ? " (open)" : "")]
        if let seconds = result.durationSeconds { parts.append(duration(seconds)) }
        switch result.status {
        case .transcribing(let percent):
            parts.append(percent.map { "transcribing (\($0)%)" } ?? "transcribing")
        case .waiting:
            parts.append("waiting to be transcribed")
        case .failed:
            parts.append("failed")
        case .done:
            if let language = result.language { parts.append("spoken: " + clean(language, limit: 40)) }
            parts.append("translation: " + (result.translatedInto.map { clean($0, limit: 40) } ?? "none"))
            parts.append("summary: " + (result.hasSummary ? "yes" : "no"))
            parts.append("minutes: " + (result.hasMinutes ? "yes" : "no"))
        }
        return parts.joined(separator: " | ")
    }

    /// 設定の今の値と、今は変えられない設定。入・切の設定は 2 行にまとめ、ほかの値は 1 行に詰める
    /// (入・切の値が読めない物は、ほかの値の行に `鍵=unknown` で書く)
    static func settingsLines(catalog: [ChatSettingItem], access: ChatSettingsAccess, blocked: [BlockedSetting]) -> [String] {
        var on: [String] = []
        var off: [String] = []
        var other: [String] = []
        for item in catalog {
            let value = ChatPromptBuilder.currentText(item, access)
            if case .toggle = item.kind, value == "on" {
                on.append(item.key)
            } else if case .toggle = item.kind, value == "off" {
                off.append(item.key)
            } else {
                other.append("\(item.key)=" + value)
            }
        }
        var lines = ["Settings on: " + list(on) + ".",
                     "Settings off: " + list(off) + ".",
                     "Other settings: " + list(other) + "."]
        if !blocked.isEmpty {
            lines.append("Cannot change now: " + blocked.map { "\($0.key) (" + clean($0.reason, limit: 80) + ")" }.joined(separator: ", ") + ".")
        }
        return lines
    }

    /// LLM の名前 (一覧に無い物は id。取り込んだ物は `file:名前`)
    func llmName(_ id: String) -> String {
        if let model = llms.first(where: { $0.id == id }) { return Self.clean(model.name) }
        if id.hasPrefix("file:") { return "file:" + Self.clean(String(id.dropFirst(5))) }
        return Self.clean(id)
    }

    static func list(_ items: [String]) -> String {
        items.isEmpty ? "none" : items.joined(separator: ", ")
    }

    /// 大きさ (1000 MB からは GB で、小数 1 桁)
    static func size(_ megabytes: Int) -> String {
        megabytes < 1000 ? "\(megabytes) MB" : String(format: "%.1f GB", Double(megabytes) / 1000)
    }

    /// 長さ (32:10・1:05:00)
    static func duration(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.rounded()))
        let h = total / 3600
        let m = (total % 3600) / 60
        let s = total % 60
        return h > 0 ? String(format: "%d:%02d:%02d", h, m, s) : String(format: "%d:%02d", m, s)
    }

    /// 外から来た文 (題など) を、指示の枠を壊さない 1 行にする:
    /// 制御の字・改行・動作の印・会話の制御トークン・山かっこ・引用符を除き、`limit` 字で切る
    public static func clean(_ text: String, limit: Int = maxTitleLength) -> String {
        var s = ChatPromptBuilder.sanitizePageText(text)
        s = s.replacingOccurrences(of: "\n", with: " ").replacingOccurrences(of: "\t", with: " ")
        // 印の括弧は、1 つずつでも残さない (ほかの物と並んで印に見えないように)
        s = s.replacingOccurrences(of: "[", with: "(").replacingOccurrences(of: "]", with: ")")
        s = s.replacingOccurrences(of: "<", with: "‹").replacingOccurrences(of: ">", with: "›")
        s = s.replacingOccurrences(of: "\"", with: "'")
        // 依頼の区切りの語に見える物 (「User message:」「User request (…」「User message, not a request (…」など) を崩す
        let separators = [#"(user\s+(?:message|request))(\s*,\s*not\s+a\s+request)?(\s*\([^()]*\))?\s*[:(]"#,
                          #"(app\s+state|internet)(\s*\([^()]*\))?\s*:"#]
        for pattern in separators {
            guard let regex = try? NSRegularExpression(pattern: pattern, options: [.caseInsensitive]) else { continue }
            s = regex.stringByReplacingMatches(in: s, range: NSRange(location: 0, length: (s as NSString).length),
                                               withTemplate: "$1 -")
        }
        while s.contains("  ") { s = s.replacingOccurrences(of: "  ", with: " ") }
        s = s.trimmingCharacters(in: .whitespaces)
        if s.count > limit { s = String(s.prefix(limit)) + "…" }
        return s
    }

    // MARK: - 確認用

    /// 測りと試験が使う、決まった状況 (結果は 3 つ。LLM は 4B だけ手元に在る。ライブラリは 14)
    public static var selfTest: ChatAppState {
        let whisperHave: Set<String> = ["large-v3-turbo-q5_0", "large-v3-q5_0"]
        let whisper = ModelCatalog.all.map { spec in
            Model(id: spec.id, name: spec.englishProductName, downloaded: whisperHave.contains(spec.id),
                  sizeMB: spec.approxMB)
        }
        let llms = LLMCatalog.all.map { spec in
            Model(id: spec.id, name: spec.englishName, downloaded: spec.id == "qwen3.5-4b", sizeMB: spec.approxMB,
                  recommendedMemoryGB: spec.recommendedMemoryGB)
        }
        let results = [
            Result(title: "週次定例 12-05", durationSeconds: 1930, language: "Japanese", lineCount: 412, translatedInto: nil, // l10n: keep (LLM への確認用の題)
                   hasSummary: false, hasMinutes: false, isOpen: true),
            Result(title: "Interview with Sato", durationSeconds: 723, language: "English", lineCount: 168,
                   translatedInto: "Japanese", hasSummary: false, hasMinutes: false),
            Result(title: "統計の講義", durationSeconds: 5400, language: "Japanese", lineCount: 1210, translatedInto: nil, // l10n: keep (LLM への確認用の題)
                   hasSummary: true, hasMinutes: false),
        ]
        return ChatAppState(transcriptionModels: whisper, transcriptionInUse: "large-v3-turbo-q5_0", llms: llms,
                            auditLLM: "qwen3.5-4b", chatLLM: nil, speakers: SpeakerModel(downloaded: false), memoryGB: 16,
                            libraryCount: 14, results: results)
    }
}

/// 状況の文の置き場 (速さの為に、変わらない system の文と、変わる状況の文を分ける)
public enum ChatStatePlacement: String, Sendable, CaseIterable {
    /// 今の回の利用者の発言の前 (user の番の中)。既定
    case userTurn = "user"
    /// system の文の終わり (`Internet:` の段落の前)
    case systemEnd = "system"
}
