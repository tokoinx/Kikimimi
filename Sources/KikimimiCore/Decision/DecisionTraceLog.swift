import Foundation

/// 来歴の 1 件: いつ・何を・どう判定し・次に何をしたか
public struct DecisionTraceEntry: Codable, Hashable, Sendable {
    public var date: Date
    public var result: DecisionResult
    /// 対象の短い札 (アプリは結果の id の頭 8 字、診断は "selftest-1" など)。
    /// **ファイルの名前・本文・音は入れない**
    public var target: String
    /// 次にした事の符号 ("TRANSCRIBE_AS:ko"・"KEEP_SETTING"・"NOTICE_MISMATCH" など)
    public var next: String

    public init(date: Date = Date(), result: DecisionResult, target: String, next: String) {
        self.date = date
        self.result = result
        self.target = target
        self.next = next
    }

    /// 診断の 1 行 (`DECISION: kind=… status=… selected=… provider=… ms=… next=… target=…`)。
    /// 形が正しくない結果には `problems=…` を足す (DecisionValidator が見つけた物)
    public var line: String {
        let selected = result.selected.isEmpty ? "-" : result.selected.joined(separator: ",")
        var text = "DECISION: kind=\(result.kind.rawValue) status=\(result.status.rawValue) selected=\(selected)"
            + " provider=\(result.provider) ms=\(result.elapsedMs) next=\(next) target=\(target)"
        let problems = DecisionValidator.check(result, candidates: nil)
        if !problems.isEmpty {
            text += " problems=" + problems.map(DecisionValidator.code).joined(separator: ",")
        }
        return text
    }
}

/// 判定の来歴。新しい物から `capacity` 件まで持つ輪 (古い物から捨てる)。ロックで守るので、どのスレッドからも書ける。
/// アプリ全体で 1 つ (`shared`)。この段では、読む口は診断の出力と試験だけ (画面は後の段)
public final class DecisionTraceLog: @unchecked Sendable {
    public static let shared = DecisionTraceLog()
    public static let defaultCapacity = 300

    public let capacity: Int
    private let lock = NSLock()
    /// 古い順。capacity を超えたら先頭から捨てる
    private var stored: [DecisionTraceEntry] = []

    public init(capacity: Int = DecisionTraceLog.defaultCapacity) {
        self.capacity = max(1, capacity)
    }

    public func record(_ entry: DecisionTraceEntry) {
        lock.lock()
        defer { lock.unlock() }
        stored.append(entry)
        if stored.count > capacity { stored.removeFirst(stored.count - capacity) }
    }

    public func record(_ result: DecisionResult, target: String, next: String, date: Date = Date()) {
        record(DecisionTraceEntry(date: date, result: result, target: target, next: next))
    }

    /// 新しい順
    public func entries() -> [DecisionTraceEntry] {
        lock.lock()
        defer { lock.unlock() }
        return stored.reversed()
    }

    public func clear() {
        lock.lock()
        defer { lock.unlock() }
        stored.removeAll()
    }
}
