import Foundation

/// 読みやすい直しの一覧 1 件 (道具 `--improve --pairs` と、試験の見本が使う):
/// 原文・原文の言語・訳す先・直す前の機械の訳・利用者の訳
public struct ImprovementSample: Codable, Hashable, Sendable {
    public var source: String
    public var sourceLanguage: String?
    public var target: String
    public var machine: String?
    public var person: String

    public init(source: String, sourceLanguage: String?, target: String, machine: String?, person: String) {
        self.source = source
        self.sourceLanguage = sourceLanguage
        self.target = target
        self.machine = machine
        self.person = person
    }

    /// 一覧の JSON (配列) を読む
    public static func decodeList(_ data: Data) throws -> [ImprovementSample] {
        try JSONDecoder().decode([ImprovementSample].self, from: data)
    }

    /// 一覧から、訳の記憶を組み立てる (`TranslationMemory.remember`。取り分けは、いつもの決まりで付く)。
    /// 日付は start から 1 分ずつ (後の物ほど新しい)
    public static func memory(_ samples: [ImprovementSample], start: Date) -> TranslationMemory {
        var memory = TranslationMemory()
        for (i, s) in samples.enumerated() {
            memory.remember(source: s.source, sourceLanguage: s.sourceLanguage, target: s.target, translation: s.person,
                            machine: s.machine, model: nil, date: start.addingTimeInterval(Double(i) * 60))
        }
        return memory
    }

    /// 見本の日付の始まり (決まった時刻。2026-01-01 00:00 UTC)
    public static let fixedStart = Date(timeIntervalSince1970: 1_767_225_600)
}
