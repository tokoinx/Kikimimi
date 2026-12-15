import Foundation

/// 走らせる段
@frozen public enum ImprovementStage: String, Codable, Sendable, CaseIterable {
    /// 材料を選ぶ
    case material
    /// 材料を、今の状態で訳し直す
    case retranslate
    /// 決まりの案を書かせる
    case rules
    /// 訳語の案を数える (原語を軸に。LLM は使わない)
    case terms
    /// 元になった文での確かめ (案を当てて、材料の文を訳し直す)
    case materialCheck
    /// 前 (今の状態) の結果を走らせる
    case baseline
    /// 案を当てた仮の状態で走らせる
    case proposal
}

/// 進み具合
public struct ImprovementProgress: Equatable, Sendable {
    public var stage: ImprovementStage
    /// 何番目の案か (1 始まり) と、案の数 (案を測る段だけ)
    public var proposalIndex: Int?
    public var proposalCount: Int?
    /// 済んだ行の数・全部の数 (テストを走らせる段だけ。ほかは 0)
    public var linesDone: Int
    public var linesTotal: Int
}

/// 知らせ (測れなかった事を、「変わらない」と混ぜずに返す)
@frozen public enum ImprovementNotice: Codable, Hashable, Sendable {
    /// 材料が足りない (在る数・要る数)
    case notEnoughMaterial(have: Int, need: Int)
    /// 今の訳は、直しとほぼ同じ (違った組の数。3 組に満たない)
    case nearlySame(pairs: Int)
    /// 訳し直しで訳が付かなかった行が在る (その数・訳し直した行の数)。組から外れるので、組が 3 つに足りない時の訳は
    /// nearlySame (直しとほぼ同じ) だけではない
    case untranslated(lines: Int, of: Int)
    /// 決まりの答えが、字数の上限で途中で切れた (最後の行は読まなかった)
    case answerTruncated
    /// 答えは在ったが、検査で全部落ちた (落とした数)
    case allRulesFiltered(count: Int)
    /// 例を減らしても、依頼が文脈の長さに入らない
    case promptTooLong
    /// 覚えた決まりが、その訳す先の上限に届いていて、決まりの案を当てられなかった (今の数・今の合計の字数)
    case rulesFull(count: Int, characters: Int)
    /// 覚えた訳を使う設定が切なので、訳語の案は作らなかった
    case termsNeedReuse
    /// 中止した (測り終えた案だけを残した)
    case cancelled
}

/// 自己改善を 1 回走らせる時に渡す物。
/// 案を作る口は、設定・記憶・版の置き場を受け取らない (書けない形)。書くのは、案の置き場と、案のテストの結果の置き場だけ
public struct ImprovementRequest {
    /// 今の状態 (値。ここから仮の状態を作る)
    public var state: ModelState
    /// 測る問題集 (呼ぶ側が渡す: 自分の問題集 (在れば) と、標準・短い)。
    /// 測る時は、案の訳す先へ訳す問題だけに絞る (`ExamSet.translationOnly(target:)`)
    public var exams: [ExamSet]
    /// 画面の言語 (決まりを書く言語)
    public var language: UILanguage
    public var generator: any TextGenerating
    /// LLM の名前 (結果に残し、前の結果を探す時に比べる)
    public var modelName: String
    /// 案の置き場
    public var proposals: ImprovementProposalStore
    /// 案のテストの結果の置き場 (本物のテストの結果とは別のフォルダー)
    public var results: ExamResultStore
    /// 前の結果を探すための、本物のテストの結果の置き場 (読むだけ。ファイルを直接読み、`ExamResultStore` の口は呼ばない)
    public var previousResults: ExamResultStore?
    /// 案を測るか (false なら、案を作るだけで、置き場に何も書かない)
    public var measure: Bool
    /// 案の作った日
    public var date: Date
    public var detector: LanguageDetector?

    public init(state: ModelState, exams: [ExamSet], language: UILanguage, generator: any TextGenerating, modelName: String,
                proposals: ImprovementProposalStore, results: ExamResultStore, previousResults: ExamResultStore? = nil,
                measure: Bool = true, date: Date = Date(), detector: LanguageDetector? = LLMEval.defaultLanguageDetector) {
        self.state = state
        self.exams = exams
        self.language = language
        self.generator = generator
        self.modelName = modelName
        self.proposals = proposals
        self.results = results
        self.previousResults = previousResults
        self.measure = measure
        self.date = date
        self.detector = detector
    }
}

/// 1 回の結果
public struct ImprovementRun: Codable, Sendable {
    /// 選んだ訳す先 (材料が足りない時は nil)
    public var target: String?
    /// 材料の数: 記憶の全部・取り分けで外した数・選んだ訳す先の数・使った数
    public var materialTotal = 0
    public var heldOutExcluded = 0
    public var materialAvailable = 0
    public var materialUsed = 0
    /// 訳し直した組 (近さの低い順。そろえた文が同じ組は入れない)
    public var retranslated: [ImprovementPair] = []
    /// 訳し直しで、訳が付かなかった行の数
    public var untranslatedLines = 0
    /// LLM に見せた組
    public var shownPairs: [ImprovementPair] = []
    /// 決まりの案を書かせた依頼の文と、LLM の生の答え。道具は、`--show-prompt` の時だけ印刷し、報告のファイルに残す
    /// (それ以外の時は、道具が報告に書く前に消す)
    public var ruleSystem: String?
    public var ruleUser: String?
    public var rawAnswer: String?
    /// 原語を軸に数えて見つけた訳語 (落とした物も含む。C の多い順)
    public var termFindings: [ImprovementTerms.Finding] = []
    /// 同じ長さの訳語の候補が残り、見送った原語
    public var termSkipped: [ImprovementTerms.Skipped] = []
    /// 案 (測った物。測らない時は、作った物)
    public var proposals: [ImprovementProposal] = []
    /// 落とした案と訳
    public var rejected: [ImprovementRejected] = []
    public var notices: [ImprovementNotice] = []
    /// 段ごとの秒 (鍵は段の名前)
    public var seconds: [String: Double] = [:]
    public var cancelled = false

    public init() {}
}

/// 自己改善の 1 回: 材料 → 訳し直し → 決まりの案 → 訳語の案 → 検査 → 案ごとに測る
public enum ImprovementRunner {
    /// かかる時間の見積もり (純粋な関数): (訳し直す行 + (前 + 案の数) × 問題集の翻訳の行) × 秒/行 (`ExamEstimate`)
    public static func estimatedSeconds(materialLines: Int, proposals: Int, exams: [ExamSet], modelBytes: Int64?,
                                        measured: Double?) -> Double {
        let perLine = ExamEstimate.secondsPerLine(.translation, modelBytes: modelBytes, measured: measured)
        let examLines = exams.reduce(0) { $0 + $1.lines(for: .translation) }
        return perLine * Double(materialLines + (1 + proposals) * examLines)
    }

    /// 走らせる。中止した時は、測り終えた案だけを残して返す (`cancelled`)。LLM のほかの失敗は投げる
    public static func run(_ request: ImprovementRequest, shouldCancel: () -> Bool = { false },
                           onProgress: (ImprovementProgress) -> Void = { _ in }) throws -> ImprovementRun {
        var out = ImprovementRun()
        let clock = Clock()
        do {
            try build(request, into: &out, clock: clock, shouldCancel: shouldCancel, onProgress: onProgress)
        } catch LLMError.cancelled {
            // 案は、測り終えた物だけが out.proposals に入っている (測り終えた案は、もう置き場に在る)
            out.cancelled = true
            out.notices.append(.cancelled)
        }
        out.seconds = clock.seconds
        return out
    }

    /// 段ごとの秒を足していく所 (結果の値とは別に持つ。結果を書き換える処理の中からも測れるように)
    final class Clock {
        var seconds: [String: Double] = [:]

        func timed<T>(_ stage: ImprovementStage, _ body: () throws -> T) rethrows -> T {
            let started = Date()
            defer { seconds[stage.rawValue, default: 0] += Date().timeIntervalSince(started) }
            return try body()
        }
    }

    private static func build(_ request: ImprovementRequest, into out: inout ImprovementRun, clock: Clock,
                              shouldCancel: () -> Bool, onProgress: (ImprovementProgress) -> Void) throws {
        let state = request.state
        let generator = request.generator
        func progress(_ stage: ImprovementStage, _ p: ExamRunner.Progress? = nil, index: Int? = nil, count: Int? = nil) {
            onProgress(ImprovementProgress(stage: stage, proposalIndex: index, proposalCount: count,
                                           linesDone: p?.linesDone ?? 0, linesTotal: p?.linesTotal ?? 0))
        }

        // 材料
        progress(.material)
        let selected = clock.timed(.material) { ImprovementMaterial.select(from: state.memory) }
        out.materialTotal = state.memory.sentences.count
        out.heldOutExcluded = state.memory.sentences.filter(\.heldOut).count
        let material: ImprovementMaterial
        switch selected {
        case .failure(.notEnough(let have, let need)):
            out.materialAvailable = have
            out.notices.append(.notEnoughMaterial(have: have, need: need))
            return
        case .success(let m):
            material = m
        }
        let target = material.target
        out.target = target
        out.materialAvailable = material.available
        out.materialUsed = material.entries.count
        if shouldCancel() { throw LLMError.cancelled }

        // 訳し直し (今の状態。問題の行と同じ文は、走らせる側が記憶から抜くので、LLM が訳し直す)
        // 台帳から抜く物は、自分の問題集と同じ (取り分けた台帳の直しが、語彙のヒントとして入らないように)
        progress(.retranslate)
        let exclusions = OwnExamBuilder.build(ledger: state.ledger, memory: TranslationMemory(), cleanLines: [],
                                              detector: request.detector).ledgerExclusions
        let materialExam = material.exam(detector: request.detector, ledgerExclusions: exclusions)
        let retranslated = try clock.timed(.retranslate) {
            try ExamRunner.runTranslation(materialExam, conditions: ExamConditions(state: state),
                                          generator: generator, detector: request.detector, shouldCancel: shouldCancel,
                                          onProgress: { progress(.retranslate, $0) })
        }
        let pairs = ImprovementPrompt.pairs(from: retranslated)
        out.retranslated = pairs
        out.untranslatedLines = ImprovementPrompt.untranslatedCount(retranslated)
        if out.untranslatedLines > 0 {
            out.notices.append(.untranslated(lines: out.untranslatedLines, of: retranslated.lines.count))
        }

        let dismissed = request.proposals.dismissedHashes()
        let fingerprint = state.fingerprint(for: .translation)
        var made: [ImprovementProposal] = []

        // 決まりの案
        progress(.rules)
        try clock.timed(.rules) {
            guard pairs.count >= ImprovementPrompt.pairMinimum else {
                // 訳せなかった行が在る時は、その知らせ (untranslated) を先に出してある
                out.notices.append(.nearlySame(pairs: pairs.count))
                return
            }
            let shown = ImprovementPrompt.shownPairs(pairs, language: request.language, target: target, generator: generator)
            out.shownPairs = shown
            guard shown.count >= ImprovementPrompt.pairMinimum else {
                out.notices.append(.promptTooLong)
                return
            }
            let prompt = ImprovementPrompt.prompt(language: request.language, target: target, pairs: shown)
            out.ruleSystem = prompt.system
            out.ruleUser = prompt.user
            let answer = try generator.generate(prompt, shouldCancel: shouldCancel)
            out.rawAnswer = answer
            if ImprovementPrompt.isTruncated(answer) { out.notices.append(.answerTruncated) }
            // 例の長い引用は、見せた組だけでなく、訳し直した材料の全部 (原文・今の訳・利用者の訳) と比べる
            let examples = retranslated.lines.map {
                ImprovementEvidence(source: $0.source, machine: $0.output ?? "", person: $0.reference ?? "")
            }
            // もう在る物: メモリ (翻訳) と、その訳す先の覚えた決まり
            let current = ([state.string(.translationInstructions)] + state.memory.ruleList(target: target).map(\.text))
                .joined(separator: "\n")
            let parsed = ImprovementPrompt.parse(answer)
            let checked = ImprovementFilter.check(parsed, examples: examples, instructions: current, dismissed: dismissed,
                                                  target: target)
            out.rejected += checked.rejected
            if !parsed.isEmpty, checked.kept.isEmpty { out.notices.append(.allRulesFiltered(count: checked.rejected.count)) }
            for rule in checked.kept {
                var p = ImprovementProposal.rule(rule, target: target, created: request.date)
                p.evidence = Array(shown.prefix(ImprovementProposal.evidenceLimit).map(\.evidence))
                // 決まりの案の support は、LLM に見せた組の数 (支えた直しの数ではない)
                p.support = shown.count
                p.stateFingerprint = fingerprint
                made.append(p)
            }
        }
        if shouldCancel() { throw LLMError.cancelled }

        // 訳語の案 (原語を軸に数える。LLM は使わない)
        progress(.terms)
        clock.timed(.terms) {
            guard state.bool(.reuseTranslationMemory) else {
                out.notices.append(.termsNeedReuse)
                return
            }
            let counted = ImprovementTerms.find(state.memory.sentences, target: target)
            out.termFindings = counted.found
            out.termSkipped = counted.skipped
            for s in counted.skipped {
                out.rejected.append(ImprovementRejected(kind: .term, text: s.source + " => " + s.candidates.joined(separator: " | "),
                                                        reason: .ambiguous))
            }
            let glossary = state.string(.initialPrompt)
            var accepted = 0
            for finding in counted.found {
                guard accepted < ImprovementTerms.maxProposals else { break }
                let text = finding.source + " => " + finding.translation
                let existing = state.memory.terms.first { $0.matches(source: finding.source, target: target) }
                if let existing, ImprovementProposal.normalizedTerm(existing.translation)
                    == ImprovementProposal.normalizedTerm(finding.translation) {
                    out.rejected.append(ImprovementRejected(kind: .term, text: text, reason: .alreadyInDictionary))
                    continue
                }
                // 用語集 (語彙のヒント) に、その訳語がもう在る
                if glossary.range(of: finding.translation, options: .caseInsensitive) != nil {
                    out.rejected.append(ImprovementRejected(kind: .term, text: text, reason: .alreadyInDictionary))
                    continue
                }
                let term = ImprovementTerm(source: finding.source, translation: finding.translation, target: target,
                                           replacing: existing.map(\.translation))
                var p = ImprovementProposal.term(term, created: request.date)
                if p.wasDismissed(in: dismissed) {
                    out.rejected.append(ImprovementRejected(kind: .term, text: text, reason: .dismissedBefore))
                    continue
                }
                if made.contains(where: { $0.contentHash == p.contentHash }) {
                    out.rejected.append(ImprovementRejected(kind: .term, text: text, reason: .duplicate))
                    continue
                }
                // 元になった直し = C の新しい 3 件。支えた数 = C の件数
                p.evidence = finding.corrections.prefix(ImprovementProposal.evidenceLimit).map {
                    ImprovementEvidence(source: $0.source, machine: $0.machine ?? "", person: $0.translation)
                }
                p.support = finding.support
                p.stateFingerprint = fingerprint
                made.append(p)
                accepted += 1
            }
        }
        // 測らない時は、作った案を返す (置き場には書かない)
        guard request.measure else {
            out.proposals = made
            return
        }
        if shouldCancel() { throw LLMError.cancelled }

        // 案ごとに測る (測り終えた案だけを、置き場に書き、out.proposals に足す)。
        // 同じ中身の案が、決めていないまま置き場に在る時は、新しく作らず、その案の測りを新しくする (id と作った日はそのまま)
        let waiting = request.proposals.list().proposals.filter { !$0.isDecided }
        var baselines: [String: ExamResult] = [:]
        for (index, original) in made.enumerated() {
            var p = original
            if let same = waiting.first(where: { $0.contentHash == p.contentHash }) {
                p.id = same.id
                p.created = same.created
            }
            progress(.proposal, index: index + 1, count: made.count)
            switch state.applying(p) {
            case .notApplied(let reason):
                p.notApplied = reason
                if case .rulesFull(let count, let characters) = reason,
                   !out.notices.contains(.rulesFull(count: count, characters: characters)) {
                    out.notices.append(.rulesFull(count: count, characters: characters))
                }
            case .applied(let after, let roles):
                // 元になった文での確かめ (訳語は、前から全部で使っている時、案を落とす)
                let check = try clock.timed(.materialCheck) {
                    try materialCheck(p, before: state, after: after, retranslated: retranslated, materialExam: materialExam,
                                      exclusions: exclusions, request: request, shouldCancel: shouldCancel,
                                      progress: { progress(.materialCheck, $0, index: index + 1, count: made.count) })
                }
                p.materialCheck = check
                if p.kind == .term, let check, let before = check.usedBefore, check.lines > 0, before == check.lines {
                    out.rejected.append(ImprovementRejected(kind: .term, text: (p.term?.source ?? "") + " => "
                                                            + (p.term?.translation ?? ""), reason: .alreadyUsed))
                    continue
                }
                for exam in request.exams {
                    for role in roles where role == .audit || role == .translation {
                        let m = try measure(p, exam: exam, role: role, before: state, after: after, request: request,
                                            baselines: &baselines, clock: clock, shouldCancel: shouldCancel,
                                            progress: { progress($0, $1, index: index + 1, count: made.count) })
                        p.measurements.append(m)
                    }
                }
            }
            // 測り終えた案だけを残す (中止で途中の案は、ここに来ない)
            try request.proposals.save(p)
            out.proposals.append(p)
        }
    }

    /// 訳語の確かめに使う、材料の文の数の上限 (新しい順)
    public static let termCheckLimit = 8

    /// 元になった文での確かめ (案を作るのに使った文での数なので、良く出やすい。判定は付けない)。
    /// 決まり: 材料の文 (訳し直した物) を、案を当てた状態でもう 1 度訳し、利用者の訳との近さの平均の前 → 後と、
    /// 近づいた行・遠ざかった行の数 (1.0 を超えた差)。
    /// 訳語: 原語を含む材料の文 (新しい順に 8 件まで) を、前の状態と案を当てた状態で訳し、訳語が訳に入っている行の数の前 → 後
    static func materialCheck(_ p: ImprovementProposal, before: ModelState, after: ModelState,
                              retranslated: ExamTranslationPart, materialExam: ExamSet, exclusions: [ExamLedgerExclusion],
                              request: ImprovementRequest, shouldCancel: () -> Bool,
                              progress: (ExamRunner.Progress) -> Void) throws -> ImprovementMaterialCheck? {
        switch p.kind {
        case .translationRule:
            guard !materialExam.translation.isEmpty else { return nil }
            let again = try ExamRunner.runTranslation(materialExam, conditions: ExamConditions(state: after),
                                                      generator: request.generator, detector: request.detector,
                                                      shouldCancel: shouldCancel, onProgress: progress)
            func closeness(_ part: ExamTranslationPart) -> [String: Double] {
                var out: [String: Double] = [:]
                for line in part.lines {
                    guard let reference = line.reference, !reference.isEmpty else { continue }
                    out[line.caseID] = ChrF.sentence(hypothesis: line.output ?? "", reference: reference)
                }
                return out
            }
            let a = closeness(retranslated), b = closeness(again)
            let keys = a.keys.filter { b[$0] != nil }.sorted()
            guard !keys.isEmpty else { return nil }
            let avgA = keys.reduce(0) { $0 + (a[$1] ?? 0) } / Double(keys.count)
            let avgB = keys.reduce(0) { $0 + (b[$1] ?? 0) } / Double(keys.count)
            return ImprovementMaterialCheck(lines: keys.count, closenessBefore: avgA, closenessAfter: avgB,
                                            closer: keys.filter { (b[$0] ?? 0) - (a[$0] ?? 0) > 1.0 }.count,
                                            farther: keys.filter { (a[$0] ?? 0) - (b[$0] ?? 0) > 1.0 }.count)
        case .term:
            guard let term = p.term else { return nil }
            let entries = ImprovementTerms.materials(before.memory.sentences, target: term.target)
                .filter { TermPair.occurs(term.source, in: $0.source) }
                .sorted { ($0.updated, $0.id.uuidString) > ($1.updated, $1.id.uuidString) }.prefix(termCheckLimit)
            guard !entries.isEmpty else { return nil }
            let material = ImprovementMaterial(target: TranslationMemory.normalizedTarget(term.target), entries: Array(entries),
                                               total: entries.count, heldOutExcluded: 0, available: entries.count)
            let exam = material.exam(detector: request.detector, ledgerExclusions: exclusions)
            func used(_ state: ModelState) throws -> Int {
                let part = try ExamRunner.runTranslation(exam, conditions: ExamConditions(state: state),
                                                         generator: request.generator, detector: request.detector,
                                                         shouldCancel: shouldCancel, onProgress: progress)
                return part.lines.filter { line in
                    guard let output = line.output else { return false }
                    return TermPair.kept(term.translation, in: output, target: term.target)
                }.count
            }
            let usedBefore = try used(before)
            // 前から全部で使っている時は、後を訳さない (案を落とすので)
            let usedAfter = usedBefore == entries.count ? usedBefore : try used(after)
            return ImprovementMaterialCheck(lines: entries.count, usedBefore: usedBefore, usedAfter: usedAfter)
        }
    }

    /// 問題集の中で、訳語の原語が原文に出る行の数 (訳す先が同じ問題だけ。`TermPair` の当たり方)
    public static func matchingLines(_ term: ImprovementTerm, in exam: ExamSet) -> Int {
        // 訳す先は、行と訳語の両方を同じそろえ方 (`TranslationTarget.normalized`) で比べる
        let target = TranslationTarget.normalized(term.target)
        return exam.translation.filter { TranslationTarget.normalized($0.targetLanguage) == target }
            .reduce(0) { $0 + $1.lines.filter { TermPair.occurs(term.source, in: $0) }.count }
    }

    /// 案 1 つを、問題集 1 つ・役目 1 つで測る。翻訳は、案の訳す先へ訳す問題だけに絞る
    /// (ほかの訳す先の依頼の文は変わらないので、走らせない)。問題が 0 なら `noCases`
    private static func measure(_ p: ImprovementProposal, exam full: ExamSet, role: ModelRole, before: ModelState,
                                after: ModelState, request: ImprovementRequest, baselines: inout [String: ExamResult],
                                clock: Clock, shouldCancel: () -> Bool,
                                progress: (ImprovementStage, ExamRunner.Progress?) -> Void) throws -> ImprovementMeasurement {
        let exam = role == .translation ? full.translationOnly(target: p.target) : full
        var m = ImprovementMeasurement(examID: exam.id, examFingerprint: exam.fingerprint, role: role, verdict: .noCases)
        m.lineCount = exam.lines(for: role)
        m.referenceOnly = exam.isReferenceOnly(role)
        guard exam.cases(for: role) > 0 else { return m }
        if p.kind == .term, role == .translation, let term = p.term {
            let lines = matchingLines(term, in: exam)
            m.matchingLines = lines
            guard lines > 0 else {
                m.verdict = .noMatchingLines
                return m
            }
        }
        // 前 (今の状態) の結果: 同じ回の中では必ず使い回し、無ければ置き場から探し、それでも無ければ 1 回走らせる
        let key = exam.fingerprint + "|" + role.rawValue + "|" + before.fingerprint(for: role)
        let baseline: ExamResult
        if let cached = baselines[key] {
            baseline = cached
        } else if let found = findBaseline(exam: exam, role: role, state: before, model: request.modelName,
                                           stores: [request.results] + (request.previousResults.map { [$0] } ?? [])) {
            baseline = found
            // ほかの置き場から使い回した結果は、案の結果の置き場に写す (案の「前の結果」の id が、ここで引けるように。
            // 書くのは自分の置き場だけ)
            if !FileManager.default.fileExists(atPath: request.results.resultURL(found.id).path) {
                try request.results.save(found)
            }
        } else {
            baseline = try clock.timed(.baseline) {
                try runRole(role, exam: exam, state: before, request: request, shouldCancel: shouldCancel,
                            onProgress: { progress(.baseline, $0) })
            }
            try request.results.save(baseline)
        }
        baselines[key] = baseline
        let result = try clock.timed(.proposal) {
            try runRole(role, exam: exam, state: after, request: request, shouldCancel: shouldCancel,
                        onProgress: { progress(.proposal, $0) })
        }
        try request.results.save(result)
        m.beforeResultID = baseline.id
        m.afterResultID = result.id
        if let c = ExamComparison.compare(before: baseline, after: result).first(where: { $0.role == role }) {
            m.verdict = ImprovementVerdict(c.verdict)
            m.changes = c.changes.map(ImprovementCountChange.init)
        } else {
            m.verdict = .notComparable
        }
        return m
    }

    /// 役目 1 つを、状態の条件で走らせた結果
    private static func runRole(_ role: ModelRole, exam: ExamSet, state: ModelState, request: ImprovementRequest,
                                shouldCancel: () -> Bool, onProgress: (ExamRunner.Progress) -> Void) throws -> ExamResult {
        let conditions = ExamConditions(state: state)
        var audit: ExamAuditPart?
        var translation: ExamTranslationPart?
        switch role {
        case .audit:
            audit = try ExamRunner.runAudit(exam, conditions: conditions, generator: request.generator,
                                            modelName: request.modelName, shouldCancel: shouldCancel, onProgress: onProgress)
        case .translation:
            translation = try ExamRunner.runTranslation(exam, conditions: conditions, generator: request.generator,
                                                        detector: request.detector, shouldCancel: shouldCancel,
                                                        onProgress: onProgress)
        case .transcription, .chat:
            break
        }
        return ExamResult(exam: exam, conditions: conditions, state: state, model: request.modelName, audit: audit,
                          translation: translation)
    }

    /// 置き場から、同じ問題集 (指紋)・同じ役目・同じ状態の指紋・同じ LLM・状態の条件で走った、いちばん新しい結果を探す。
    /// ファイルを直接読むだけ (`ExamResultStore.list()` は、読めない一覧をよける時に書くので呼ばない)
    static func findBaseline(exam: ExamSet, role: ModelRole, state: ModelState, model: String,
                             stores: [ExamResultStore]) -> ExamResult? {
        let fingerprint = state.fingerprint(for: role)
        var best: ExamResult?
        for store in stores {
            let urls = (try? FileManager.default.contentsOfDirectory(at: store.directory, includingPropertiesForKeys: nil)) ?? []
            for url in urls where url.pathExtension == "json" && url.lastPathComponent != "index.json" {
                guard let data = try? Data(contentsOf: url),
                      let r = try? ExamResult.decoder().decode(ExamResult.self, from: data) else { continue }
                guard r.examFingerprint == exam.fingerprint, r.model == model, r.conditions.kind == .modelState,
                      r.stateFingerprints[role.rawValue] == fingerprint, r.roles.contains(role) else { continue }
                if let b = best, b.date >= r.date { continue }
                best = r
            }
        }
        return best
    }
}
