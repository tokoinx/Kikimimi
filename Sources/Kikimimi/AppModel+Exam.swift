// 窓「育成」の項目「テスト」のアプリの側の持ち物: 問題集を選ぶ・テストを走らせる (役目ごとに LLM を 1 回)・止める・
// 結果を残す・前の結果と比べる・消す。走らせる口・判定・置き場は KikimimiCore/Growth に在る (ここでは数えない・決めない)。
// テストを始める時に、今の状態を「テストのために自動で保存」で残し、その版の id を結果に入れる (後で、その状態に戻せる)。

import Foundation
import KikimimiCore
import KikimimiLLM

/// 選べる問題集
enum TrainingExamChoice: String, CaseIterable, Identifiable {
    case short
    case full
    case own

    var id: String { rawValue }

    /// 問題集の id (`ExamResult.examID` と同じ)
    var examID: String {
        switch self {
        case .short: return BuiltInExams.shortID
        case .full: return BuiltInExams.fullID
        case .own: return OwnExamBuilder.examID
        }
    }
}

/// テストの進み (画面に出す)
struct TrainingExamProgress: Equatable {
    var role: KikimimiCore.ModelRole
    var casesDone: Int
    var casesTotal: Int
    var linesDone: Int
    var linesTotal: Int
    /// その役目を始めた時刻
    var started: Date

    mutating func update(_ p: ExamRunner.Progress) {
        guard p.role == role else { return }
        casesDone = p.casesDone
        casesTotal = p.casesTotal
        linesDone = p.linesDone
        linesTotal = p.linesTotal
    }
}

/// 一覧の行の判定 1 つ (役目と判定。札に役目の名前を添えるため、組で持つ)
struct TrainingRoleVerdict: Equatable, Sendable {
    let role: KikimimiCore.ModelRole
    let verdict: ExamVerdict
}

/// 「あなたの問題集」を作った物 (作れない時は exam が nil。corrections は今の、効いている直しの数)
struct TrainingOwnExam {
    let exam: ExamSet?
    let corrections: Int
}

extension AppModel {
    // MARK: 問題集

    /// テストする役目 (監査と翻訳。チャットと文字起こしは、まだ出さない)
    nonisolated static let trainingExamRoles: [KikimimiCore.ModelRole] = [.audit, .translation]

    /// 選んだ問題集 (あなたの問題集は、作ってある物。まだ・作れない時は nil)
    func trainingExam(_ choice: TrainingExamChoice) -> ExamSet? {
        switch choice {
        case .short: return BuiltInExams.standardShort
        case .full: return BuiltInExams.standardFull
        case .own: return training.ownExam?.exam
        }
    }

    /// 「あなたの問題集」を、今の台帳と訳の記憶から作り直す (言語の判定をするので、裏で)
    func rebuildOwnTrainingExam() async {
        let ledger = ledger
        let memory = translationMemory
        let clean = cleanLinesForTraining()
        let corrections = ledger.corrections.filter(\.isActive).count
        let exam = await Task.detached(priority: .utility) { () -> ExamSet? in
            let built = OwnExamBuilder.build(ledger: ledger, memory: memory, cleanLines: clean)
            return built.audit.isEmpty && built.translation.isEmpty ? nil : built
        }.value
        training.ownExam = TrainingOwnExam(exam: exam, corrections: corrections)
    }

    /// 見積もりの秒 (同じ LLM で走らせた前の結果が在れば、その実測の秒/行。無ければ ExamTiming × LLM の大きさの比)
    func trainingEstimateSeconds(_ exam: ExamSet) -> Double {
        let name = currentLLM.name
        var measured: [KikimimiCore.ModelRole: Double] = [:]
        for role in Self.trainingExamRoles {
            if let value = training.measuredSecondsPerLine[name + "\u{1}" + role.rawValue] { measured[role] = value }
        }
        // ファイルの大きさは、覚えた物だけを使う (描くたびにディスクを読まない。調べるのは refreshTrainingLLMBytes)
        let bytes = training.llmFileBytes[currentLLM.url.path]
        return ExamEstimate.seconds(exam, roles: Self.trainingExamRoles.filter { exam.cases(for: $0) > 0 },
                                    modelBytes: bytes, measured: measured)
    }

    /// 今の LLM のファイルの大きさを、裏で調べて覚える (LLM が変わった時に、画面の .task から呼ぶ)
    func refreshTrainingLLMBytes() async {
        // 項目「テスト」が出るたび・LLM が変わるたびに調べ直す (同じパスのファイルを取り直した時も、新しい大きさにするため)。
        // 描く時には読まない (覚えた値を使う)
        let url = currentLLM.url
        let bytes = await Task.detached(priority: .utility) { () -> Int64? in
            (try? url.resourceValues(forKeys: [.fileSizeKey]).fileSize).map { Int64($0) }
        }.value
        if let bytes { training.llmFileBytes[url.path] = bytes }
    }

    // MARK: 始める・止める

    /// テストを始められない理由 (始められる時は nil)
    var trainingTestBlockedReason: String? {
        if isRecording || isStartingRecording { return L("You cannot start a test while recording.") }
        if jobs.contains(where: { $0.isActive }) { return L("You cannot start a test during transcription.") }
        if jobs.contains(where: { $0.isPostActive }) { return L("You cannot start a test during audit or translation.") }
        if training.isWorking { return L("Wait until saving or going back finishes.") }
        if training.isTesting { return L("A test is running.") }
        if !isLLMInstalled && llm.selfTestGenerator == nil { return L("There is no LLM yet.") }
        return nil
    }

    /// テストの最中に、録音・文字起こし・監査や翻訳が始まった時の、止めた理由。
    /// 利用者の仕事を、テストが待たせないため (LLM は 1 つずつしか動かないので、監査・翻訳はテストが終わるまで待つ事になる。
    /// 文字起こしと録音は、測った時間も狂う)
    var trainingTestInterruptReason: String? {
        if isRecording || isStartingRecording { return L("Recording started, so the test was stopped.") }
        if jobs.contains(where: { $0.isActive }) { return L("Transcription started, so the test was stopped.") }
        if jobs.contains(where: { $0.isPostActive }) { return L("Audit or translation started, so the test was stopped.") }
        return nil
    }

    /// テストを止める (ボタン「中止」)
    func stopTrainingExam() {
        training.examCancel?.set()
    }

    /// 選んでいる問題集でテストを走らせ、結果を残す。片方の役目だけ終わった時は、その分だけで残す
    func runTrainingExam() async {
        if let reason = trainingTestBlockedReason {
            training.examNotice = reason
            return
        }
        guard let exam = trainingExam(training.examChoice), let versionStore = training.versionStore,
              let resultStore = training.resultStore else { return }
        let flag = CancelFlag()
        training.isTesting = true
        training.examCancel = flag
        training.examNotice = nil
        var stopReason: String?
        defer {
            training.isTesting = false
            training.examProgress = nil
            training.examCancel = nil
        }
        // 文字起こし・録音が始まったら止める (見張りは、テストが終わったら止める)
        let watcher = Task { @MainActor [weak self] in
            while !Task.isCancelled {
                try? await Task.sleep(for: .milliseconds(300))
                guard let self, !Task.isCancelled else { return }
                if let reason = self.trainingTestInterruptReason {
                    self.training.examInterrupted = reason
                    flag.set()
                    return
                }
            }
        }
        defer { watcher.cancel() }
        training.examInterrupted = nil

        // 1. 今の状態を「テストのために自動で保存」で残す (同じ状態が在れば、使い回される)
        let state = await currentModelState()
        let files = adapterFileMap(for: state)
        let versionID: String
        do {
            let saved = try await Task.detached(priority: .userInitiated) {
                try versionStore.save(state, origin: .exam, adapterFiles: files)
            }.value
            versionID = saved.info.id
            training.reload()
        } catch {
            training.examNotice = L("Could not save the current state, so the test did not start: %@", error.localizedDescription)
            return
        }

        // 2. 役目ごとに LLM を 1 回 (差分は、その役目の物)
        let conditions = ExamConditions(state: state)
        let selection = currentLLM
        var audit: ExamAuditPart?
        var translation: ExamTranslationPart?
        var missing: [String: String] = [:]
        var adapters: [String: String] = [:]
        for role in Self.trainingExamRoles where exam.cases(for: role) > 0 {
            if flag.isSet {
                missing[role.rawValue] = L("Stopped, so there is no result.")
                continue
            }
            let adapter = activeAdapterPath(for: role == .audit ? .audit : .translation)
            training.examProgress = TrainingExamProgress(role: role, casesDone: 0, casesTotal: exam.cases(for: role), linesDone: 0,
                                                         linesTotal: exam.lines(for: role), started: Date())
            let report: @Sendable (ExamRunner.Progress) -> Void = { p in
                Task { @MainActor [weak self] in self?.training.examProgress?.update(p) }
            }
            do {
                switch role {
                case .audit:
                    audit = try await llm.run(modelPath: selection.url.path, adapterPath: adapter,
                                              shouldCancel: { flag.isSet }) { engine in
                        try ExamRunner.runAudit(exam, conditions: conditions, generator: engine,
                                                modelName: engine.adapterPath == nil ? selection.name
                                                    : L("%@ + fine-tuning", selection.name),
                                                shouldCancel: { flag.isSet }, onProgress: report)
                    }
                default:
                    translation = try await llm.run(modelPath: selection.url.path, adapterPath: adapter,
                                                    shouldCancel: { flag.isSet }) { engine in
                        try ExamRunner.runTranslation(exam, conditions: conditions, generator: engine,
                                                      shouldCancel: { flag.isSet }, onProgress: report)
                    }
                }
                if let adapter { adapters[role.rawValue] = (adapter as NSString).lastPathComponent }
            } catch {
                if flag.isSet || (error as? LLMError) == .cancelled {
                    missing[role.rawValue] = L("Stopped, so there is no result.")
                } else {
                    missing[role.rawValue] = L("The test of this role failed: %@", error.localizedDescription)
                }
            }
        }
        if let reason = training.examInterrupted { stopReason = reason }

        // 3. 結果を残す (終わった役目が 1 つも無ければ、残さない)
        guard audit != nil || translation != nil else {
            training.examNotice = stopReason ?? L("No role finished, so no result was saved.")
            return
        }
        let result = ExamResult(exam: exam, conditions: conditions, state: state, versionID: versionID, model: selection.name,
                                adapters: adapters, audit: audit, translation: translation)
        do {
            try await Task.detached(priority: .userInitiated) { _ = try resultStore.save(result) }.value
        } catch {
            training.examNotice = L("Could not save the test result: %@", error.localizedDescription)
            return
        }
        for role in result.roles {
            if let value = ExamEstimate.measuredSecondsPerLine(result, role: role) {
                training.measuredSecondsPerLine[result.model + "\u{1}" + role.rawValue] = value
                training.measuredDates[result.model + "\u{1}" + role.rawValue] = result.date
            }
        }
        training.missingRoles[result.id] = missing
        training.reload()
        training.shownResultID = result.id
        training.compareResultID = nil
        training.examNotice = stopReason
        training.revision += 1
    }

    // MARK: 結果

    /// 比べる相手の候補 (同じ問題集 = 同じ指紋の、その結果より前の物。新しい順)
    func trainingComparisonCandidates(for summary: ExamResultSummary) -> [ExamResultSummary] {
        training.results.filter { $0.id != summary.id && $0.examFingerprint == summary.examFingerprint && $0.date < summary.date }
    }

    /// 結果を消す
    func deleteTrainingResult(_ id: String) {
        guard let store = training.resultStore else { return }
        do {
            try store.delete(id)
        } catch {
            training.examNotice = L("Could not delete: %@", error.localizedDescription)
        }
        if training.shownResultID == id { training.shownResultID = nil }
        if training.compareResultID == id { training.compareResultID = nil }
        training.missingRoles[id] = nil
        // 判定の覚えは全部捨てる (消した結果と比べた札が、ほかの行に残らないように。loadTrainingVerdicts が作り直す)
        training.verdicts = [:]
        training.reload()
        training.revision += 1
    }

    /// 一覧の行の判定 (前の同じ問題集の結果と比べる)。裏で読み、覚える (同じ結果を 2 度読まない)
    func loadTrainingVerdicts() async {
        guard let store = training.resultStore else { return }
        let results = training.results
        let wanted = results.filter { training.verdicts[$0.id] == nil }
        guard !wanted.isEmpty else { return }
        // 読んでいる間に結果を消すと、消した結果と比べた古い判定を書き戻してしまう。始めた時の結果の並びを覚え、書く前に見る
        // (revision は版の保存でも変わるので使わない。並びが同じなら、比べる相手も同じ)
        let idsAtStart = results.map(\.id)
        let pairs: [(String, String?)] = wanted.map { summary in
            (summary.id, results.first { $0.examFingerprint == summary.examFingerprint && $0.date < summary.date }?.id)
        }
        // 判定と、結果ごとの実測の秒/行 (LLM の名前と役目ごと。見積もりに使う)
        let made = await Task.detached(priority: .utility) { () -> ([String: [TrainingRoleVerdict]], [(String, Date, Double)]) in
            var verdicts: [String: [TrainingRoleVerdict]] = [:]
            var measured: [(String, Date, Double)] = []
            for (id, previous) in pairs {
                guard let after = try? store.load(id) else {
                    verdicts[id] = []
                    continue
                }
                for role in AppModel.trainingExamRoles {
                    if let value = ExamEstimate.measuredSecondsPerLine(after, role: role) {
                        measured.append((after.model + "\u{1}" + role.rawValue, after.date, value))
                    }
                }
                guard let previous, let before = try? store.load(previous) else {
                    verdicts[id] = []
                    continue
                }
                verdicts[id] = ExamComparison.compare(before: before, after: after)
                    .map { TrainingRoleVerdict(role: $0.role, verdict: $0.verdict) }
            }
            return (verdicts, measured)
        }.value
        // 読んでいる間に結果が変わった (消した・増えた)、または取り消された時は、捨てる (次の読みが作り直す)
        guard !Task.isCancelled, training.results.map(\.id) == idsAtStart else { return }
        for (id, list) in made.0 { training.verdicts[id] = list }
        // 同じ LLM と役目では、いちばん新しい結果の実測を使う
        for (key, date, value) in made.1.sorted(by: { $0.1 < $1.1 }) {
            if let known = training.measuredDates[key], known > date { continue }
            training.measuredSecondsPerLine[key] = value
            training.measuredDates[key] = date
        }
    }

    // MARK: 画面の文

    /// 役目の名前 (監査・翻訳)
    func trainingRoleName(_ role: KikimimiCore.ModelRole) -> String {
        role == .audit ? L("Audit") : L("Translation")
    }
}
