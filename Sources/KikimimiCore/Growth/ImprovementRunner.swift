import Foundation

/// 走らせる段
@frozen public enum ImprovementStage: String, Codable, Sendable, CaseIterable {
    /// 材料を選ぶ
    case material
    /// 材料を、今の状態で訳し直す
    case retranslate
    /// 書き方の癖を、見つける仕組みで数える (LLM は使わない)
    case detect
    /// 訳語の案を数える (原語を軸に。LLM は使わない)
    case terms
    /// 決まりの案を書かせる (LLM に書かせる時だけ)
    case rules
    /// 数え終わって、測る案が決まった (進みに、案の数と残りの秒の見積もりが入る。測る時だけ)
    case planned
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
    /// 段 planned だけ: 測る案の数と、残りの秒の見積もり
    public var plannedProposals: Int?
    public var remainingSeconds: Double?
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
    /// 答えは在ったが、`NONE` でも「- 」の行でもなかった (説明の文だけなど。決まりの形の行が無かった)
    case answerUnreadable
    /// 例を減らしても、依頼が文脈の長さに入らない
    case promptTooLong
    /// 覚えた決まりが、その訳す先の上限に届いていて、決まりの案を当てられなかった (今の数・今の合計の字数)
    case rulesFull(count: Int, characters: Int)
    /// 覚えた訳を使う設定が切なので、訳語の案は作らなかった
    case termsNeedReuse
    /// 今回落ちた案と同じ中身の、決めていない古い案を、置き場から消した (消した数)
    case removedStale(count: Int)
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
    /// 決まりを書かせる依頼の版 (既定は `ImprovementPrompt.defaultVersion`)
    public var promptVersion: ImprovementPromptVersion
    /// LLM に決まりを書かせるか (既定は false: 見つける仕組みと訳語だけ。道具の `--llm-rules` の時だけ true。
    /// 12-16 の 6 回の答えに、使える決まりが無かったため、既定では書かせない)
    public var llmRules: Bool
    /// 使う見つける仕組み (既定は全部。訳す先に当てはまる物だけが動く)
    public var styleDetectors: [StyleDetector]

    public init(state: ModelState, exams: [ExamSet], language: UILanguage, generator: any TextGenerating, modelName: String,
                proposals: ImprovementProposalStore, results: ExamResultStore, previousResults: ExamResultStore? = nil,
                measure: Bool = true, date: Date = Date(), detector: LanguageDetector? = LLMEval.defaultLanguageDetector,
                promptVersion: ImprovementPromptVersion = ImprovementPrompt.defaultVersion, llmRules: Bool = false,
                styleDetectors: [StyleDetector] = StyleDetector.all) {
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
        self.promptVersion = promptVersion
        self.llmRules = llmRules
        self.styleDetectors = styleDetectors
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
    /// 決まりを書かせた依頼の版 (書かせなかった時は nil)
    public var promptVersion: Int?
    /// 見つける仕組みが見つけた物 (落とした物も含む)
    public var styleFindings: [StyleFinding] = []
    /// 置き場から消した、もう要らない古い案の数
    public var removedStale = 0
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

/// 自己改善の 1 回: 材料 → 訳し直し → 見つける仕組み → 訳語の案 → 決まりの案 (LLM) → 検査 → 案ごとに測る
public enum ImprovementRunner {
    /// かかる時間の見積もり (純粋な関数)。実際に走らせる行で数える:
    /// 材料の訳し直し + 訳す先の行 × (前の結果を使い回せない時の 1 回 + 案の数) + 元になった文での確かめの行
    /// (決まりは、材料から例の組を外した行。訳語は、前と後で 8 行まで) × 秒/行 (`ExamEstimate`)
    public static func estimatedSeconds(materialLines: Int, rules: Int, terms: Int, target: String, exams: [ExamSet],
                                        baselineReused: Bool = false, examplesPerRule: Int = ImprovementExamples.count,
                                        modelBytes: Int64?, measured: Double?) -> Double {
        let perLine = ExamEstimate.secondsPerLine(.translation, modelBytes: modelBytes, measured: measured)
        let examLines = exams.reduce(0) { $0 + $1.translationOnly(target: target).lines(for: .translation) }
        let measuring = examLines * ((baselineReused ? 0 : 1) + rules + terms)
        let ruleCheck = rules * max(0, materialLines - examplesPerRule)
        let termCheck = terms * 2 * termCheckLimit
        return perLine * Double(materialLines + measuring + ruleCheck + termCheck)
    }

    /// 走る前の見積もりの幅 (純粋な関数): 少ない時 = 案が 0 (訳し直しと、今の状態の測りだけ)、
    /// 多い時 = 案が上限まで (決まり maxRules 個・訳語 maxTerms 個)
    public static func estimatedRange(materialLines: Int, maxRules: Int, maxTerms: Int, target: String, exams: [ExamSet],
                                      modelBytes: Int64?, measured: Double?) -> ClosedRange<Double> {
        let low = estimatedSeconds(materialLines: materialLines, rules: 0, terms: 0, target: target, exams: exams,
                                   modelBytes: modelBytes, measured: measured)
        let high = estimatedSeconds(materialLines: materialLines, rules: maxRules, terms: maxTerms, target: target,
                                    exams: exams, modelBytes: modelBytes, measured: measured)
        return low...max(low, high)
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
                                           linesDone: p?.linesDone ?? 0, linesTotal: p?.linesTotal ?? 0,
                                           plannedProposals: nil, remainingSeconds: nil))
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
        // 1 回に出す案の並び: 見つけた物 → 訳語 → LLM の決まり
        var detected: [ImprovementProposal] = []
        var termMade: [ImprovementProposal] = []
        var llmMade: [ImprovementProposal] = []
        // 今回落ちた案のハッシュのうち、置き場に new のまま残る古い案を消す物 (もう要らない案。区切り H3)
        var stale = Set<String>()
        // もう在る物: メモリ (翻訳) と、その訳す先の覚えた決まり
        let learned = state.memory.ruleList(target: target)
        let current = ([state.string(.translationInstructions)] + learned.map(\.text)).joined(separator: "\n")
        let currentKeys = Set(ImprovementFilter.instructionLines(current).map(ImprovementProposal.normalizedRule))
        // 訳す先 T の、取り分けていない直し (G と同じ材料。例の候補と、見つける仕組みの利用者の訳)
        let corrections = ImprovementTerms.materials(state.memory.sentences, target: target)
        let correctionPairs = corrections.map {
            ImprovementEvidence(source: $0.source, machine: $0.machine ?? "", person: $0.translation)
        }
        let detectors = request.styleDetectors.filter { $0.applies(to: target) }

        // 見つける仕組み (コードが数える。LLM は使わない)
        progress(.detect)
        clock.timed(.detect) {
            // 数えるのは、訳し直して今の訳が空でない行だけ。その行の利用者の訳と今の機械の訳を、組で渡す
            // (直す前の機械の訳は、今の LLM の訳ではないので使わない)
            let input = StyleInput(pairs: styleLines(retranslated))
            for d in detectors {
                guard let finding = d.detect(input, target: target) else { continue }
                out.styleFindings.append(finding)
                var p = ImprovementProposal.rule(finding.text, target: target, created: request.date)
                // 同じ出どころの決まりが、もう在る時は、案を出さない (逆の向きは、当てる時に置き換える)
                if learned.contains(where: { $0.origin == finding.origin }) {
                    out.rejected.append(ImprovementRejected(kind: .translationRule, text: finding.text, reason: .sameOrigin))
                    stale.insert(p.contentHash)
                    continue
                }
                if currentKeys.contains(ImprovementProposal.normalizedRule(finding.text)) {
                    out.rejected.append(ImprovementRejected(kind: .translationRule, text: finding.text,
                                                            reason: .alreadyInInstructions))
                    stale.insert(p.contentHash)
                    continue
                }
                if p.wasDismissed(in: dismissed) {
                    out.rejected.append(ImprovementRejected(kind: .translationRule, text: finding.text, reason: .dismissedBefore))
                    continue
                }
                // 例は、見つけた書き方に当たる利用者の訳から選ぶ
                let chosen = ImprovementExamples.choose(correctionPairs, target: target, matching: finding.matches)
                p.examples = chosen.map(ImprovementExamples.example)
                p.evidence = Array(chosen.prefix(ImprovementProposal.evidenceLimit))
                p.detector = finding.origin
                p.detected = ImprovementDetectedCounts(finding)
                p.support = finding.personHits
                p.stateFingerprint = fingerprint
                detected.append(p)
            }
        }

        // 訳語の案 (原語を軸に数える。LLM は使わない)。LLM の決まりの検査 (sameAsTerm) に使うので、先に数える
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
                let term = ImprovementTerm(source: finding.source, translation: finding.translation, target: target,
                                           replacing: existing.map(\.translation))
                var p = ImprovementProposal.term(term, created: request.date)
                if let existing, ImprovementProposal.normalizedTerm(existing.translation)
                    == ImprovementProposal.normalizedTerm(finding.translation) {
                    out.rejected.append(ImprovementRejected(kind: .term, text: text, reason: .alreadyInDictionary))
                    stale.insert(p.contentHash)
                    continue
                }
                // 用語集 (語彙のヒント) に、その訳語がもう在る
                if glossary.range(of: finding.translation, options: .caseInsensitive) != nil {
                    out.rejected.append(ImprovementRejected(kind: .term, text: text, reason: .alreadyInDictionary))
                    stale.insert(p.contentHash)
                    continue
                }
                if p.wasDismissed(in: dismissed) {
                    out.rejected.append(ImprovementRejected(kind: .term, text: text, reason: .dismissedBefore))
                    continue
                }
                if termMade.contains(where: { $0.contentHash == p.contentHash }) {
                    out.rejected.append(ImprovementRejected(kind: .term, text: text, reason: .duplicate))
                    continue
                }
                // 今の LLM がもう使っている訳語は、案にしない (訳し直した行のうち、原語を含む行の全部で使っている時)
                let use = modelUse(source: finding.source, translation: finding.translation, target: target, in: retranslated)
                if let use, use.used == use.lines {
                    out.rejected.append(ImprovementRejected(kind: .term, text: text, reason: .alreadyUsedByModel, modelUse: use))
                    stale.insert(p.contentHash)
                    continue
                }
                p.modelUse = use
                // 元になった直し = C の新しい 3 件。支えた数 = C の件数
                p.evidence = finding.corrections.prefix(ImprovementProposal.evidenceLimit).map {
                    ImprovementEvidence(source: $0.source, machine: $0.machine ?? "", person: $0.translation)
                }
                p.support = finding.support
                p.stateFingerprint = fingerprint
                termMade.append(p)
                accepted += 1
            }
        }
        if shouldCancel() { throw LLMError.cancelled }

        // LLM が書く決まりの案
        if request.llmRules {
            progress(.rules)
            try clock.timed(.rules) {
                let version = request.promptVersion
                out.promptVersion = version.rawValue
                guard pairs.count >= ImprovementPrompt.pairMinimum else {
                    // 「今の訳は、直しとほぼ同じ」は、訳せなかった行が全部組になっていても 3 つに足りない時だけ。
                    // そうでない時は、訳せなかった行が原因なので、その知らせ (untranslated。先に出してある) だけにする
                    if pairs.count + out.untranslatedLines < ImprovementPrompt.pairMinimum {
                        out.notices.append(.nearlySame(pairs: pairs.count))
                    }
                    return
                }
                let phrases = version == .v1 ? [] : detectors.map(\.exclusionPhrase)
                let shown = ImprovementPrompt.shownPairs(pairs, language: request.language, target: target, generator: generator,
                                                         version: version, exclusions: phrases)
                out.shownPairs = shown
                guard shown.count >= ImprovementPrompt.pairMinimum else {
                    out.notices.append(.promptTooLong)
                    return
                }
                let prompt = ImprovementPrompt.prompt(language: request.language, target: target, pairs: shown,
                                                      version: version, exclusions: phrases)
                out.ruleSystem = prompt.system
                out.ruleUser = prompt.user
                let answer = try generator.generate(prompt, shouldCancel: shouldCancel)
                out.rawAnswer = answer
                if ImprovementPrompt.isTruncated(answer) { out.notices.append(.answerTruncated) }
                if ImprovementPrompt.isUnreadable(answer) { out.notices.append(.answerUnreadable) }
                // 3 版: 行の終わりの番号を取り、決まりの文から外す。3 つに満たない決まりは落とす
                var parsed: [String] = []
                var numbersOf: [String: [Int]] = [:]
                var noSupport: [ImprovementRejected] = []
                for line in ImprovementPrompt.parse(answer) {
                    guard version == .v3 else {
                        parsed.append(line)
                        continue
                    }
                    let split = ImprovementPrompt.splitNumbers(line, pairCount: shown.count)
                    guard split.numbers.count >= ImprovementPrompt.numberedMinimum else {
                        noSupport.append(ImprovementRejected(kind: .translationRule, text: line, reason: .noSupport))
                        continue
                    }
                    parsed.append(split.text)
                    numbersOf[split.text] = split.numbers
                }
                out.rejected += noSupport
                // 例の長い引用は、見せた組だけでなく、訳し直した材料の全部 (原文・今の訳・利用者の訳) と比べる
                let examples = retranslated.lines.map {
                    ImprovementEvidence(source: $0.source, machine: $0.output ?? "", person: $0.reference ?? "")
                }
                let terms = out.termFindings.map { ImprovementTerm(source: $0.source, translation: $0.translation, target: target) }
                let checked = ImprovementFilter.check(parsed, examples: examples, instructions: current, dismissed: dismissed,
                                                      target: target, covered: detectors.flatMap(\.coveredWords),
                                                      promptExampleWords: version == .v1 ? []
                                                          : ImprovementFilter.promptExampleWords(target: target),
                                                      terms: terms)
                out.rejected += checked.rejected
                for r in checked.rejected where r.reason == .alreadyInInstructions {
                    stale.insert(ImprovementProposal.rule(r.text, target: target).contentHash)
                }
                if !parsed.isEmpty || !noSupport.isEmpty, checked.kept.isEmpty {
                    out.notices.append(.allRulesFiltered(count: checked.rejected.count + noSupport.count))
                }
                for (i, rule) in checked.kept.enumerated() {
                    guard i < ImprovementPrompt.llmRuleLimit else {
                        out.rejected.append(ImprovementRejected(kind: .translationRule, text: rule, reason: .overLimit))
                        continue
                    }
                    var p = ImprovementProposal.rule(rule, target: target, created: request.date)
                    switch version {
                    case .v1:
                        // 1 版: 例は付けない (2 版と同じ)。support は LLM に見せた組の数 (支えた直しの数ではない)
                        p.evidence = Array(shown.prefix(ImprovementProposal.evidenceLimit).map(\.evidence))
                        p.support = shown.count
                    case .v2:
                        // 2 版: 例は付けない (挙げた組が無く、決まりと関係する例を選べない)
                        p.evidence = Array(shown.prefix(ImprovementProposal.evidenceLimit).map(\.evidence))
                        p.support = shown.count
                    case .v3:
                        // 3 版: 挙げた組が、元になった直し。support = 挙げた組の数。例は、挙げた組から選ぶ (条件なし)
                        let listed = (numbersOf[rule] ?? []).map { shown[$0 - 1].evidence }
                        let chosen = ImprovementExamples.choose(listed, target: target)
                        p.examples = chosen.isEmpty ? nil : chosen.map(ImprovementExamples.example)
                        p.evidence = Array(listed.prefix(ImprovementProposal.evidenceLimit))
                        p.support = listed.count
                    }
                    p.stateFingerprint = fingerprint
                    llmMade.append(p)
                }
            }
            if shouldCancel() { throw LLMError.cancelled }
        }
        let made = detected + termMade + llmMade
        // 測らない時は、作った案を返す (置き場には書かない)
        guard request.measure else {
            out.proposals = made
            return
        }

        // 測る案の数と、残りの秒の見積もりを知らせる (1 行の秒は、この回の訳し直しの実測。測れなければ LLM の大きさから)
        do {
            let rules = made.filter { $0.kind == .translationRule }.count
            let measured = retranslated.lineCount > 0 && retranslated.seconds > 0
                ? retranslated.seconds / Double(retranslated.lineCount) : nil
            let lines = materialExam.lines(for: .translation)
            let modelBytes = state.base.llm?.size
            let total = estimatedSeconds(materialLines: lines, rules: rules, terms: made.count - rules, target: target,
                                         exams: request.exams, modelBytes: modelBytes, measured: measured)
            let perLine = ExamEstimate.secondsPerLine(.translation, modelBytes: modelBytes, measured: measured)
            onProgress(ImprovementProgress(stage: .planned, proposalIndex: nil, proposalCount: made.count, linesDone: 0,
                                           linesTotal: 0, plannedProposals: made.count,
                                           remainingSeconds: max(0, total - perLine * Double(lines))))
        }

        // 案ごとに測る (測り終えた案だけを、置き場に書き、out.proposals に足す)。
        // 同じ中身の案が、決めていないまま置き場に在る時は、新しく作らず、その案の測りを新しくする (id と作った日はそのまま。
        // 例と数は、この回の物に新しくする)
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
                p.materialCheck = check?.check
                if let style = check?.style { p.styleCheck = [style] }
                if p.kind == .term, let c = check?.check, let before = c.usedBefore, c.lines > 0, before == c.lines {
                    out.rejected.append(ImprovementRejected(kind: .term, text: (p.term?.source ?? "") + " => "
                                                            + (p.term?.translation ?? ""), reason: .alreadyUsed))
                    stale.insert(p.contentHash)
                    continue
                }
                for exam in request.exams {
                    for role in roles where role == .audit || role == .translation {
                        let m = try measure(p, exam: exam, role: role, before: state, after: after, request: request,
                                            baselines: &baselines, clock: clock, shouldCancel: shouldCancel,
                                            progress: { progress($0, $1, index: index + 1, count: made.count) })
                        p.measurements.append(m.measurement)
                        if let style = m.style { p.styleCheck = (p.styleCheck ?? []) + [style] }
                    }
                }
            }
            // 測り終えた案だけを残す (中止で途中の案は、ここに来ない)
            try request.proposals.save(p)
            out.proposals.append(p)
        }
        // もう要らなくなった古い案 (今回落ちた案と同じハッシュで、置き場に new のまま在る物) を消す。採った・見送った案は触らない
        let kept = Set(out.proposals.map(\.id))
        var removed = 0
        for old in waiting where stale.contains(old.contentHash) && !kept.contains(old.id) {
            try request.proposals.delete(old.id)
            removed += 1
        }
        if removed > 0 {
            out.removedStale = removed
            out.notices.append(.removedStale(count: removed))
        }
    }

    /// 訳し直した行 (今の訳が空でない物) のうち、原語を含む行の数と、その今の訳が訳語を含む行の数
    /// (含むかの見方は、訳語を数える所・材料の確かめと同じ `TermPair.occurs`・`TermPair.kept`)。原語を含む行が 0 なら nil
    static func modelUse(source: String, translation: String, target: String,
                         in part: ExamTranslationPart) -> ImprovementModelUse? {
        let lines = part.lines.filter { line in
            guard let output = line.output, !output.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty else { return false }
            return TermPair.occurs(source, in: line.source)
        }
        guard !lines.isEmpty else { return nil }
        let used = lines.filter { TermPair.kept(translation, in: $0.output ?? "", target: target) }.count
        return ImprovementModelUse(used: used, lines: lines.count)
    }

    /// 見つける仕組みに渡す組: 訳し直して今の訳が空でない行の、利用者の訳 (見本の訳) と今の機械の訳
    static func styleLines(_ part: ExamTranslationPart) -> [StyleInput.Pair] {
        part.lines.compactMap { line in
            let machine = (line.output ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            let person = (line.reference ?? "").trimmingCharacters(in: .whitespacesAndNewlines)
            guard !machine.isEmpty, !person.isEmpty else { return nil }
            return StyleInput.Pair(person: person, machine: machine)
        }
    }

    /// 訳語の確かめに使う、材料の文の数の上限 (新しい順)
    public static let termCheckLimit = 8
    /// 決まりの確かめで、例の組を外した後に要る行の数
    public static let materialCheckMinimum = 3

    /// 元になった文での確かめ (案を作るのに使った文での数なので、良く出やすい。判定は付けない)。
    /// 決まり: 材料の文 (訳し直した物) を、案を当てた状態でもう 1 度訳し、利用者の訳との近さの平均の前 → 後と、
    /// 近づいた行・遠ざかった行の数 (1.0 を超えた差)。
    /// 決まりに例が在る時は、例に使った組を外して測る (依頼の文に入っている文で測ると、良く出るため)。外して 3 行に満たない時は、
    /// 測らずに、行の数と外した数だけを返す。見つけた案は、書き方に当たった行の数の前 → 後も返す。
    /// 訳語: 原語を含む材料の文 (新しい順に 8 件まで) を、前の状態と案を当てた状態で訳し、訳語が訳に入っている行の数の前 → 後
    static func materialCheck(_ p: ImprovementProposal, before: ModelState, after: ModelState,
                              retranslated: ExamTranslationPart, materialExam full: ExamSet, exclusions: [ExamLedgerExclusion],
                              request: ImprovementRequest, shouldCancel: () -> Bool,
                              progress: (ExamRunner.Progress) -> Void) throws
        -> (check: ImprovementMaterialCheck, style: ImprovementStyleCount?)? {
        switch p.kind {
        case .translationRule:
            guard !full.translation.isEmpty else { return nil }
            let held = Set((p.examples ?? []).map(TranslationRule.cleanedExample))
            let cases = full.translation.filter { c in
                !(c.references ?? []).contains { held.contains(TranslationRule.cleanedExample($0)) }
            }
            let excluded = full.translation.count - cases.count
            if !held.isEmpty, cases.count < materialCheckMinimum {
                return (ImprovementMaterialCheck(lines: cases.count, excludedExamples: excluded), nil)
            }
            let materialExam = ExamSet(id: full.id, translation: cases, ledgerExclusions: full.ledgerExclusions)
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
            let check = ImprovementMaterialCheck(lines: keys.count, closenessBefore: avgA, closenessAfter: avgB,
                                                 closer: keys.filter { (b[$0] ?? 0) - (a[$0] ?? 0) > 1.0 }.count,
                                                 farther: keys.filter { (a[$0] ?? 0) - (b[$0] ?? 0) > 1.0 }.count,
                                                 excludedExamples: held.isEmpty ? nil : excluded)
            // 書き方の数 (見つけた案だけ): 同じ行の、前の訳と後の訳で、見つけた書き方に当たった数
            var style: ImprovementStyleCount?
            if let origin = p.detector {
                let keySet = Set(keys)
                func hits(_ part: ExamTranslationPart) -> Int {
                    part.lines.filter { keySet.contains($0.caseID) && StyleDetector.matches(origin: origin, $0.output ?? "") }.count
                }
                style = ImprovementStyleCount(place: "material", before: hits(retranslated), after: hits(again), lines: keys.count)
            }
            return (check, style)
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
            return (ImprovementMaterialCheck(lines: entries.count, usedBefore: usedBefore, usedAfter: usedAfter), nil)
        }
    }

    /// 問題集の中で、訳語の原語が原文に出る行の数 (訳す先が同じ問題だけ。`TermPair` の当たり方)
    public static func matchingLines(_ term: ImprovementTerm, in exam: ExamSet) -> Int {
        // 訳す先は、行と訳語の両方を同じそろえ方 (`TranslationTarget.normalized`) で比べる
        let target = TranslationTarget.normalized(term.target)
        return exam.translation.filter { TranslationTarget.normalized($0.targetLanguage) == target }
            .reduce(0) { $0 + $1.lines.filter { TermPair.occurs(term.source, in: $0) }.count }
    }

    /// 判定の決め方: あなたの問題集 (見本の訳 = 利用者の訳) は点検と近さ、ほか (標準の問題集など) は点検の数だけ
    public static func basis(for exam: ExamSet) -> ImprovementVerdictBasis {
        exam.id == OwnExamBuilder.examID ? .checksAndCloseness : .checksOnly
    }

    /// 案 1 つを、問題集 1 つ・役目 1 つで測る。翻訳は、案の訳す先へ訳す問題だけに絞る
    /// (ほかの訳す先の依頼の文は変わらないので、走らせない)。問題が 0 なら `noCases`。
    /// 見つけた案の翻訳は、書き方に当たった行の数の前 → 後も返す
    private static func measure(_ p: ImprovementProposal, exam full: ExamSet, role: ModelRole, before: ModelState,
                                after: ModelState, request: ImprovementRequest, baselines: inout [String: ExamResult],
                                clock: Clock, shouldCancel: () -> Bool,
                                progress: (ImprovementStage, ExamRunner.Progress?) -> Void) throws
        -> (measurement: ImprovementMeasurement, style: ImprovementStyleCount?) {
        let exam = role == .translation ? full.translationOnly(target: p.target) : full
        let basis = basis(for: full)
        var m = ImprovementMeasurement(examID: exam.id, examFingerprint: exam.fingerprint, role: role, verdict: .noCases)
        m.lineCount = exam.lines(for: role)
        m.referenceOnly = exam.isReferenceOnly(role)
        m.basis = basis
        guard exam.cases(for: role) > 0 else { return (m, nil) }
        if p.kind == .term, role == .translation, let term = p.term {
            let lines = matchingLines(term, in: exam)
            m.matchingLines = lines
            guard lines > 0 else {
                m.verdict = .noMatchingLines
                return (m, nil)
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
        // 標準の問題集は、点検の数だけで判定する (chrF の数は、変わった数として残す)
        let c = ExamComparison.compare(role: role, before: baseline, after: result, closeness: basis == .checksAndCloseness)
        m.verdict = ImprovementVerdict(c.verdict)
        m.changes = c.changes.map(ImprovementCountChange.init)
        var style: ImprovementStyleCount?
        if let origin = p.detector, role == .translation, let a = baseline.translation, let b = result.translation {
            func hits(_ part: ExamTranslationPart) -> Int {
                part.lines.filter { StyleDetector.matches(origin: origin, $0.output ?? "") }.count
            }
            style = ImprovementStyleCount(place: full.id, before: hits(a), after: hits(b), lines: b.lines.count)
        }
        return (m, style)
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
                      let r = try? JSONInput.decode(ExamResult.self, from: data, with: ExamResult.decoder()) else { continue }
                guard r.examFingerprint == exam.fingerprint, r.model == model, r.conditions.kind == .modelState,
                      r.stateFingerprints[role.rawValue] == fingerprint, r.roles.contains(role) else { continue }
                if let b = best, b.date >= r.date { continue }
                best = r
            }
        }
        return best
    }
}
