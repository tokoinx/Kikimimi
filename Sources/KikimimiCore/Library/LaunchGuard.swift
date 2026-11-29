import Foundation

/// 起動の印 (安全な起動)。保存した結果の読み込みから、一覧に出し終えるまでの間だけ、保存先のフォルダに残す。
///
/// 保存ファイル 1 つが原因で、起動のたびにアプリが落ちる形 (2026-11-28 に 2 種類見つけて直した) が、別の原因で
/// また起きても、利用者がアプリを開けて、原因の結果を取りのけられるようにするため。
/// 印が次の起動に残っていれば「前の起動は、終わりまで行かなかった」と分かり、読み込む前に利用者に選ばせる。
///
/// 置き場は `LibraryStore.root` の中の `launch-state.json` (名前が UUID でないので、`loadAll` は見ない)。
/// 中身: 始めた時・アプリの版・段階 (`reading` = 保存ファイルを読んでいる・`showing` = 一覧に入れて画面に出している)・
/// `reading` の時は、いま読んでいる結果の ID (フォルダの名前)。
///
/// 読み書きは、呼んだスレッドでそのまま行う (中に変わる値を持たない)。書けない時は黙って飛ばす (起動は止めない)
public struct LaunchGuard: Sendable {
    public static let fileName = "launch-state.json"
    /// これより大きい印のファイルは読まない (壊れた印と同じに扱う)
    static let maxFileSize = 64 * 1024

    public let url: URL
    public let appVersion: String
    public let startedAt: Date

    public init(root: URL, appVersion: String, startedAt: Date = Date()) {
        url = root.appendingPathComponent(Self.fileName)
        self.appVersion = appVersion
        self.startedAt = startedAt
    }

    /// 印のファイルの中身
    public struct State: Codable, Equatable, Sendable {
        @frozen public enum Stage: String, Codable, Sendable {
            case reading
            case showing
        }

        public var startedAt: Date
        public var appVersion: String
        public var stage: Stage
        /// `reading` の時の、いま読んでいる結果の ID (読み終えた後と `showing` の時は nil)
        public var readingID: UUID?

        public init(startedAt: Date, appVersion: String, stage: Stage, readingID: UUID? = nil) {
            self.startedAt = startedAt
            self.appVersion = appVersion
            self.stage = stage
            self.readingID = readingID
        }
    }

    // MARK: 読む

    /// 前の起動が残した印。無ければ nil (= 前の起動は終わりまで行った)。
    /// 在るのに読めない (壊れている・大きすぎる) 時は、段階も結果も分からない `UnfinishedLaunch` を返す (落ちない)
    public func leftover() -> UnfinishedLaunch? {
        let fm = FileManager.default
        guard fm.fileExists(atPath: url.path) else { return nil }
        let size = (try? fm.attributesOfItem(atPath: url.path))?[.size] as? Int
        guard let size, size <= Self.maxFileSize,
              let data = try? Data(contentsOf: url),
              let state = try? JSONInput.decode(State.self, from: data, with: LibraryStore.decoder()) else {
            return UnfinishedLaunch(stage: nil, resultID: nil, appVersion: nil, startedAt: nil)
        }
        return UnfinishedLaunch(stage: state.stage, resultID: state.stage == .reading ? state.readingID : nil,
                                appVersion: state.appVersion, startedAt: state.startedAt)
    }

    // MARK: 書く

    /// 読み込みを始める (段階 `reading`、読んでいる結果は無し)
    public func begin() {
        write(State(startedAt: startedAt, appVersion: appVersion, stage: .reading))
    }

    /// 結果 1 つを読む直前に、その ID を書く。nil は、読み終えて一覧に入れる前 (どの結果か分からない)
    public func reading(_ id: UUID?) {
        write(State(startedAt: startedAt, appVersion: appVersion, stage: .reading, readingID: id))
    }

    /// 全部読み終えて、一覧に入れた (段階 `showing`)
    public func showing() {
        write(State(startedAt: startedAt, appVersion: appVersion, stage: .showing))
    }

    /// 印を消す (起動が終わった・ふつうに終了した)
    public func clear() {
        try? FileManager.default.removeItem(at: url)
    }

    private func write(_ state: State) {
        guard let data = try? LibraryStore.encoder().encode(state) else { return }
        try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try? data.write(to: url, options: .atomic)
    }
}

/// 前の起動が、終わりまで行かなかった事 (印が残っていた)
public struct UnfinishedLaunch: Equatable, Sendable {
    /// 残っていた段階。印が読めなかった時は nil
    public var stage: LaunchGuard.State.Stage?
    /// 読んでいる途中だった結果の ID (段階 `reading` で、ID が書いてあった時だけ)
    public var resultID: UUID?
    public var appVersion: String?
    public var startedAt: Date?

    public init(stage: LaunchGuard.State.Stage?, resultID: UUID?, appVersion: String?, startedAt: Date?) {
        self.stage = stage
        self.resultID = resultID
        self.appVersion = appVersion
        self.startedAt = startedAt
    }
}

/// 前の起動が終わりまで行かなかった時の窓で、利用者が選べる事
/// (`@frozen`: アプリの側の `switch` に `@unknown default` を要らなくするため)
@frozen public enum SafeLaunchChoice: String, CaseIterable, Sendable {
    /// 今までどおり読み込む
    case load
    /// この回は、保存した結果を読み込まない
    case skip
    /// 読んでいる途中だった結果をとっておいて (名前を変えて)、ほかを読み込む
    case setAside = "set-aside"
}

/// 前の起動が終わりまで行かなかった時の窓に出す選び (結果が分かる・分からない)
public struct SafeLaunchPrompt: Equatable, Sendable {
    public let unfinished: UnfinishedLaunch
    /// とっておける結果 (読んでいる途中だった結果で、その document.json が今も在る時だけ)
    public let setAsideID: UUID?

    /// documentExists: その ID の結果の document.json が在るか (とっておけるのは、在る時だけ)
    public init(_ unfinished: UnfinishedLaunch, documentExists: (UUID) -> Bool) {
        self.unfinished = unfinished
        setAsideID = unfinished.resultID.flatMap { documentExists($0) ? $0 : nil }
    }

    /// 読んでいる途中だった結果が分かるか (「その結果をとっておいて、読み込む」を出すか)
    public var knowsResult: Bool { setAsideID != nil }

    /// 窓に出す選び (左から右の順)。結果が分かる時だけ「その結果をとっておいて、読み込む」が在る
    public var choices: [SafeLaunchChoice] { knowsResult ? [.skip, .load, .setAside] : [.skip, .load] }

    /// 既定 (Return で押される物): 結果が分かる時は「その結果をとっておいて、読み込む」、分からない時は「保存した結果を読み込む」
    public var defaultChoice: SafeLaunchChoice { knowsResult ? .setAside : .load }

    /// 選べない選び (結果が分からないのに set-aside) は、「読み込む」にする
    public func resolve(_ choice: SafeLaunchChoice) -> SafeLaunchChoice {
        choices.contains(choice) ? choice : .load
    }

    /// 確認用の起動の報告の 1 行
    public func reportLine(choice: SafeLaunchChoice) -> String {
        let stage = unfinished.stage?.rawValue ?? "unknown"
        let result = unfinished.resultID?.uuidString ?? "unknown"
        return "SAFE LAUNCH: the last launch did not finish (stage \(stage), result \(result)); choice \(choice.rawValue)"
    }
}

/// 確認用の起動だけが見る、安全な起動の環境変数。ふつうの起動では、環境変数を見ずに、何もしない値になる
public struct SafeLaunchSelfTestHooks: Equatable, Sendable {
    /// 窓で選んだ事にする選び (`KIKIMIMI_SAFE_LAUNCH_CHOICE`: load・skip・set-aside。無い・知らない値なら load)
    public var choice: SafeLaunchChoice = .load
    /// この結果を読む直前 (印に ID を書いた後) に落ちる (`KIKIMIMI_SELFTEST_CRASH_ON_READ=<結果の ID>`)
    public var crashOnRead: UUID?
    /// 一覧に入れた直後 (印の段階が showing になった後、消す前) に落ちる (`KIKIMIMI_SELFTEST_CRASH_AFTER_LOAD=1`)
    public var crashAfterLoad = false

    public init(mode: LaunchMode = LaunchMode.current,
                environment: [String: String] = ProcessInfo.processInfo.environment) {
        guard mode.isSelfTest else { return }
        choice = environment["KIKIMIMI_SAFE_LAUNCH_CHOICE"].flatMap { SafeLaunchChoice(rawValue: $0) } ?? .load
        crashOnRead = environment["KIKIMIMI_SELFTEST_CRASH_ON_READ"].flatMap { UUID(uuidString: $0) }
        crashAfterLoad = environment["KIKIMIMI_SELFTEST_CRASH_AFTER_LOAD"] == "1"
    }
}
