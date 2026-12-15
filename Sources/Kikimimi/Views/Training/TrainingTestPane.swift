import KikimimiCore
import SwiftUI

/// 項目「テスト」: 問題集を選ぶ・始める (進み具合と「中止」)・結果 (役目ごとの見出し・前との判定・数の変化・前と違った行)・
/// 結果の後のボタン (この状態を保存・テストの前の状態に戻す)・前の結果の一覧
struct TrainingTestPane: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let shown = model.training.shownResultID.flatMap { id in model.training.results.first { $0.id == id } }
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Test"))
                        .font(.title3.weight(.semibold))
                    Text(L("Test the model on fixed questions and compare the result with an earlier test."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(5)
                        .selfTestMark("training.test.intro")
                    if let notice = model.training.examNotice {
                        TrainingNotice(text: notice) { model.training.examNotice = nil }
                    }
                }
            }
            TrainingExamStartSection()
            if let shown {
                TrainingExamResultSection(summary: shown)
                    .id(shown.id)
            }
            TrainingEarlierResultsSection()
        }
        .formStyle(.grouped)
        .task(id: "\(model.ledger.corrections.count)|\(model.translationMemory.sentences.count)") {
            await model.rebuildOwnTrainingExam()
        }
        .task(id: model.training.results.map(\.id)) { await model.loadTrainingVerdicts() }
        .task(id: model.currentLLM.url.path) { await model.refreshTrainingLLMBytes() }
    }
}

/// 節「問題集」: 3 つの問題集 (行の数・時間の目安・「?」)・「テストを始める」か、走らせている間の進み具合と「中止」
struct TrainingExamStartSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            ForEach(TrainingExamChoice.allCases) { choice in
                TrainingExamChoiceRow(choice: choice)
            }
            if model.training.isTesting {
                TrainingExamProgressView()
            } else {
                let ready = model.trainingExam(model.training.examChoice) != nil
                // 始められない理由 (「あなたの問題集」が作れない時は、選んだ行の副題と同じ文も)
                let reason = model.trainingTestBlockedReason ?? (ready ? nil : TrainingExamChoiceRow.unavailableText(model))
                VStack(alignment: .leading, spacing: 6) {
                    Button(L("Start the test")) {
                        Task { await model.runTrainingExam() }
                    }
                    .fixedSize()
                    .disabled(reason != nil || !ready)
                    .selfTestMark("training.test.start")
                    if let reason {
                        Text(reason)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .lineLimit(3)
                            .selfTestMark("training.test.blocked")
                        if model.trainingTestBlockedReason != nil && !model.isLLMInstalled && model.llm.selfTestGenerator == nil {
                            TrainingSettingsJump(title: L("Get or delete models…"), tab: .models, mark: "test.models")
                        }
                    }
                }
            }
        } header: {
            Text(L("Question sets"))
        }
    }
}

/// 問題集 1 つの行 (選ぶ丸・名前・行の数と時間の目安・「?」)
struct TrainingExamChoiceRow: View {
    @Environment(AppModel.self) private var model
    let choice: TrainingExamChoice

    var body: some View {
        let exam = model.trainingExam(choice)
        let selected = model.training.examChoice == choice
        HStack(alignment: .firstTextBaseline, spacing: 8) {
            Button {
                model.training.examChoice = choice
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Image(systemName: selected ? "largecircle.fill.circle" : "circle")
                        .foregroundStyle(selected ? Color.accentColor : Color.secondary)
                        .accessibilityHidden(true)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(TrainingText.examName(choice.examID))
                            .fontWeight(selected ? .semibold : .regular)
                        Text(detail(exam))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .lineLimit(3)
                    }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .disabled(model.training.isTesting)
            .accessibilityAddTraits(selected ? .isSelected : [])
            ExplainButton(title: TrainingText.examName(choice.examID), text: explanation(exam))
        }
        .selfTestMark("training.test.choice." + choice.rawValue)
    }

    /// 行の数と時間の目安 (作れない「あなたの問題集」は、作れるようになる条件)
    private func detail(_ exam: ExamSet?) -> String {
        guard let exam else { return Self.unavailableText(model) }
        let minutes = ExamEstimate.minutes(model.trainingEstimateSeconds(exam))
        return L("Audit: %1$d lines, translation: %2$d lines · about %3$d min", exam.lines(for: .audit),
                 exam.lines(for: .translation), minutes)
    }

    /// 「あなたの問題集」がまだ無い時の文 (作っている途中・直しが足りない)
    static func unavailableText(_ model: AppModel) -> String {
        guard let own = model.training.ownExam else { return L("Making the questions…") }
        return L("You can make it when there are more corrections (now %d).", own.corrections)
    }

    private func explanation(_ exam: ExamSet?) -> String {
        switch choice {
        case .short, .full:
            return L("Questions built into the app. Audit has %1$d lines, and translation has %2$d lines.",
                     exam?.lines(for: .audit) ?? 0, exam?.lines(for: .translation) ?? 0)
        case .own:
            return L("Questions made from lines you corrected: 1 in 5 corrections is set aside. During the test, the set-aside corrections are taken out of the dictionary, so the test does not measure with the answers known.")
        }
    }
}

/// 走らせている間: 役目・済んだ問題 / 全部・経った秒・「中止」
struct TrainingExamProgressView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let progress = model.training.examProgress {
                TimelineView(.periodic(from: progress.started, by: 1)) { context in
                    Text(L("%1$@: %2$d of %3$d questions · %4$d s", model.trainingRoleName(progress.role), progress.casesDone,
                           progress.casesTotal, max(0, Int(context.date.timeIntervalSince(progress.started)))))
                        .font(.callout)
                        .monospacedDigit()
                }
                ProgressView(value: Double(progress.casesDone), total: Double(max(progress.casesTotal, 1)))
                    .task(id: progress) {
                        if UILoadHooks.isActive { UILoadHooks.trainingProgressSeen.append(progress.casesDone) }
                    }
            } else {
                Text(L("Preparing the test…"))
                    .font(.callout)
            }
            Button(L("Stop")) { model.stopTrainingExam() }
                .fixedSize()
                .selfTestMark("training.test.stop")
        }
        .selfTestMark("training.test.progress")
    }
}

/// 節「結果」: 出している結果 1 つ (役目ごと)・比べる相手・結果の後のボタン
struct TrainingExamResultSection: View {
    @Environment(AppModel.self) private var model
    let summary: ExamResultSummary
    /// 読んでいる・読めなかった・読めた (読めない結果で、回る印が回り続けないように 3 つに分ける)
    @State private var state: LoadState = .loading

    struct Loaded: Sendable {
        let result: ExamResult
        let before: ExamResult?
        let comparisons: [ExamRoleComparison]
        /// 比べる相手を選んでいたのに、その結果が読めなかった
        let beforeUnreadable: Bool
    }

    enum LoadState: Sendable {
        case loading
        case failed
        case loaded(Loaded)
    }

    var body: some View {
        let candidates = model.trainingComparisonCandidates(for: summary)
        let compareID = model.training.compareResultID.flatMap { id in candidates.contains { $0.id == id } ? id : nil }
            ?? candidates.first?.id
        Section {
            VStack(alignment: .leading, spacing: 10) {
                Text(L("%1$@ · %2$@", HistorySheet.dateText(summary.date), TrainingText.examName(summary.examID)))
                    .font(.callout.weight(.semibold))
                if candidates.isEmpty {
                    Text(L("There is no earlier result of the same questions to compare with."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                } else {
                    Picker(L("Compared with"), selection: Binding(
                        get: { compareID ?? "" },
                        set: { model.training.compareResultID = $0 }
                    )) {
                        ForEach(candidates) { candidate in
                            Text(L("%1$@ · %2$@", HistorySheet.dateText(candidate.date), candidate.model)).tag(candidate.id)
                        }
                    }
                    .fixedSize()
                    .selfTestMark("training.test.compare")
                }
                switch state {
                case .loading:
                    ProgressView()
                        .controlSize(.small)
                        .selfTestMark("training.test.loading")
                case .failed:
                    Text(L("Could not read this result."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .selfTestMark("training.test.unreadable")
                case .loaded(let loaded):
                    if loaded.beforeUnreadable {
                        Text(L("Could not read the earlier result, so there is no comparison."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .selfTestMark("training.test.beforeUnreadable")
                    }
                    roles(loaded)
                    buttons(loaded)
                }
            }
            .selfTestMark("training.test.result")
        } header: {
            Text(L("Result"))
        }
        .task(id: "\(summary.id)|\(compareID ?? "")") { await load(compareID) }
    }

    /// 結果と比べる相手を裏で読み、役目ごとに比べる
    private func load(_ compareID: String?) async {
        // 比べる相手を選び直した時も、読み終えるまでは「読んでいる」(前の相手との比べを出したままにしない)
        state = .loading
        guard let store = model.training.resultStore else {
            state = .failed
            return
        }
        let id = summary.id
        let made = await Task.detached(priority: .userInitiated) { () -> Loaded? in
            guard let result = try? store.load(id) else { return nil }
            let before = compareID.flatMap { try? store.load($0) }
            return Loaded(result: result, before: before,
                          comparisons: before.map { ExamComparison.compare(before: $0, after: result) } ?? [],
                          beforeUnreadable: compareID != nil && before == nil)
        }.value
        guard !Task.isCancelled else { return }
        state = made.map { .loaded($0) } ?? .failed
        if UILoadHooks.isActive, let made {
            UILoadHooks.trainingResultSeen = made.comparisons.map { "\($0.role.rawValue): " + TrainingText.verdictName($0.verdict) }
        }
    }

    @ViewBuilder
    private func roles(_ loaded: Loaded) -> some View {
        let missing = model.training.missingRoles[summary.id] ?? [:]
        ForEach(AppModel.trainingExamRoles, id: \.self) { role in
            // 理由を覚えていない時 (起動し直した後) も、役目の名前と「結果が無い」を出す。
            // 標準の問題集は両方の役目を持つ。あなたの問題集は、役目の問題が無い事も在るので、理由を覚えている時だけ
            if !loaded.result.roles.contains(role)
                && (missing[role.rawValue] != nil || BuiltInExams.ids.contains(loaded.result.examID)) {
                let text = missing[role.rawValue] ?? L("This test has no result for this.")
                VStack(alignment: .leading, spacing: 3) {
                    Text(model.trainingRoleName(role))
                        .font(.callout.weight(.semibold))
                    Text(text)
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .selfTestMark("training.test.missing." + role.rawValue)
            } else if loaded.result.roles.contains(role) {
                TrainingRoleResult(role: role, result: loaded.result, before: loaded.before,
                                   comparison: loaded.comparisons.first { $0.role == role })
            }
        }
    }

    /// 結果の後のボタン: この状態を保存・(悪くなった時) テストの前の状態に戻す
    @ViewBuilder
    private func buttons(_ loaded: Loaded) -> some View {
        let worse = loaded.comparisons.contains { $0.verdict == .worse }
        let beforeInfo = loaded.before?.versionID.flatMap { id in model.training.versions.first { $0.id == id } }
        VStack(alignment: .leading, spacing: 6) {
            WrappingRow(spacing: 10, lineSpacing: 6) {
                Button(L("Save this state…")) { model.training.sheet = .save }
                    .fixedSize()
                    .disabled(model.training.isWorking || model.training.versionStore == nil)
                    .selfTestMark("training.test.save")
                if worse {
                    Button(L("Go back to the state before the test…")) {
                        guard let beforeInfo else { return }
                        Task {
                            if let proposal = await model.prepareTrainingRestore(beforeInfo) {
                                model.training.sheet = .restore(proposal)
                            }
                        }
                    }
                    .fixedSize()
                    .disabled(beforeInfo == nil || model.trainingBlockedReason != nil || model.training.isPreparingRestore)
                    .selfTestMark("training.test.restore")
                }
            }
            if worse {
                if beforeInfo == nil {
                    Text(L("The state from the earlier test is not in “History”, so you cannot go back to it."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(3)
                        .selfTestMark("training.test.notInHistory")
                } else if let reason = model.trainingBlockedReason {
                    Text(reason)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(3)
                }
            }
        }
    }
}

/// 役目 1 つの結果: 見出し・判定の札 (と「参考」)・添える一言・数の変化・前と違った行
struct TrainingRoleResult: View {
    @Environment(AppModel.self) private var model
    let role: KikimimiCore.ModelRole
    let result: ExamResult
    let before: ExamResult?
    let comparison: ExamRoleComparison?
    @State private var showsLines = false

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            WrappingRow(spacing: 6, lineSpacing: 4) {
                Text(model.trainingRoleName(role))
                    .font(.callout.weight(.semibold))
                    .fixedSize()
                if let comparison {
                    HStack(spacing: 4) {
                        TrainingBadge(text: TrainingText.verdictName(comparison.verdict))
                            .selfTestMark("training.test.verdict." + role.rawValue)
                            .task(id: TrainingText.verdictName(comparison.verdict)) {
                                if UILoadHooks.isActive {
                                    UILoadHooks.trainingBadgeDrawn[role.rawValue] = TrainingText.verdictName(comparison.verdict)
                                }
                            }
                        // 判定の決まり (どの数が判定を変えるか)
                        ExplainButton(title: L("How the verdict is decided"), text: verdictRule)
                    }
                    .fixedSize()
                }
                if referenceOnly {
                    HStack(spacing: 4) {
                        TrainingBadge(text: L("Reference only"))
                        ExplainButton(title: L("Reference only"),
                                      text: L("There are few lines, so a small difference may be chance."))
                    }
                    .fixedSize()
                }
            }
            ForEach(Array(headline.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(4)
            }
            ForEach(Array(notes.enumerated()), id: \.offset) { _, note in
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(4)
            }
            if let comparison, ExamNotes.isSingleLineAuditChange(comparison), result.examID == BuiltInExams.shortID {
                Button(L("Check with “Standard, detailed”")) {
                    model.training.examChoice = .full
                    model.training.shownResultID = nil
                }
                .buttonStyle(.link)
                .fixedSize()
                .selfTestMark("training.test.detailed")
            }
            if let comparison, !comparison.changes.isEmpty {
                // 向きで 2 つの組に分け、見出しの文で分ける (色だけで分けない)。悪くなった組が先
                let parts = ExamNotes.split(comparison.changes)
                changeGroup(L("Numbers that got worse"), parts.worse, worse: true)
                changeGroup(L("Numbers that got better"), parts.better, worse: false)
            }
            if let comparison, !comparison.lines.isEmpty {
                DisclosureGroup(isExpanded: $showsLines) {
                    VStack(alignment: .leading, spacing: 8) {
                        ForEach(Array(comparison.lines.prefix(Self.lineLimit).enumerated()), id: \.offset) { _, line in
                            TrainingChangedLine(line: line, expected: expected(line))
                                .selfTestMark("training.test.changedLine")
                        }
                        if comparison.lines.count > Self.lineLimit {
                            Text(L("Showing the first %1$d of %2$d lines.", Self.lineLimit, comparison.lines.count))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                    }
                    .padding(.top, 4)
                } label: {
                    Text(L("Lines that changed (%d)", comparison.lines.count))
                        .font(.callout)
                }
                .selfTestMark("training.test.lines." + role.rawValue)
                .task(id: showsLines) {
                    if UILoadHooks.isActive {
                        if showsLines { UILoadHooks.trainingLinesShown.insert(role.rawValue) } else {
                            UILoadHooks.trainingLinesShown.remove(role.rawValue)
                        }
                    }
                }
                .onAppear {
                    if UILoadHooks.isActive {
                        let binding = $showsLines
                        UILoadHooks.setTrainingLinesShown[role.rawValue] = { binding.wrappedValue = $0 }
                    }
                }
            }
        }
        .selfTestMark("training.test.role." + role.rawValue)
    }

    /// 「前と違った行」で見せる行の数の上限
    static let lineLimit = 50

    /// 数の変化の組 1 つ (見出しと行。行が無い組は出さない)
    @ViewBuilder
    private func changeGroup(_ title: String, _ changes: [ExamCountChange], worse: Bool) -> some View {
        if !changes.isEmpty {
            Text(title)
                .font(.caption.weight(.semibold))
                .padding(.top, 2)
            ForEach(Array(changes.enumerated()), id: \.offset) { _, change in
                Text(changeText(change))
                    .font(.caption)
                    .monospacedDigit()
                    .foregroundStyle(worse ? Color.orange : Color.primary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(2)
            }
        }
    }

    /// 判定の決まりの文 (ExamComparison と LLMEval.translationRegressions のとおり)
    private var verdictRule: String {
        if role == .audit {
            return L("“Worse” means that more lines were broken or fixed wrongly, or that fewer lines were found (including suggestions). “Better” means the opposite, with nothing worse. The other numbers do not change the verdict.")
        }
        return L("“Worse” means that, for any target language, fewer lines were translated or in the target language, fewer numbers or terms were kept, more lines were copies of the original or repeats, or the closeness to the human translation (chrF) went down by more than %@. “Better” means the opposite, with nothing worse.",
                 String(format: "%.1f", LLMEval.chrFTolerance))
    }

    private var referenceOnly: Bool {
        role == .audit ? result.audit?.referenceOnly == true : result.translation?.referenceOnly == true
    }

    private var headline: [String] {
        if role == .audit, let audit = result.audit { return [TrainingText.auditHeadline(audit.score)] }
        let h = result.headline
        return TrainingText.translationHeadline(passed: h.translationPassed ?? 0, lines: h.translationLines ?? 0,
                                                chrF: h.translationChrF)
    }

    /// 札の下に添える一言 (比べられない訳・1 行だけ・chrF だけ・別の LLM や差分・あなたの問題集と監査の差分)
    private var notes: [String] {
        var out: [String] = []
        if let reason = comparison.flatMap({ TrainingText.verdictReason($0.verdict) }) { out.append(reason) }
        if let comparison, ExamNotes.changedWithoutVerdict(comparison) {
            out.append(L("Some numbers changed, but not in a way that changes the verdict."))
        }
        if let comparison, ExamNotes.worseWithSomeBetter(comparison) {
            out.append(L("Some numbers got better, but something the verdict counts got worse."))
        }
        if let comparison, ExamNotes.isSingleLineAuditChange(comparison) {
            out.append(L("Only 1 line is different. It may be chance."))
        }
        if let comparison, ExamNotes.onlyChrFChanged(comparison), let part = result.translation {
            out.append(L("Only the closeness to the human translation changed. %d lines have a human translation.",
                         ExamNotes.referenceLines(part)))
        }
        if let before, comparison != nil {
            if before.model != result.model {
                out.append(L("The earlier result was made with a different LLM (%@).", before.model))
            } else if before.adapters[role.rawValue] != result.adapters[role.rawValue] {
                out.append(L("The earlier result was made with a different adapter."))
            }
        }
        if role == .audit, result.examID == OwnExamBuilder.examID, result.adapters[KikimimiCore.ModelRole.audit.rawValue] != nil {
            out.append(L("This adapter may also have learned the corrections used for the questions."))
        }
        return out
    }

    /// 数の変化の 1 行 (名前: 前 → 後。翻訳は訳す先も)
    private func changeText(_ change: ExamCountChange) -> String {
        func number(_ x: Double) -> String { x == x.rounded() ? String(Int(x)) : String(format: "%.1f", x) }
        let name = TrainingText.countName(change.name)
        let label = change.target.map { L("%1$@ (%2$@)", name, TranslationTarget.displayName(for: $0)) } ?? name
        return L("%1$@: %2$@ → %3$@", label, number(change.before), number(change.after))
    }

    /// 正解 (監査の行は、結果の行から。翻訳は人の訳)
    private func expected(_ line: ExamLineChange) -> String? {
        if role == .audit {
            return result.audit?.lines.first { $0.caseID == line.caseID && line.lines.contains($0.index) }?.expected
        }
        return result.translation?.lines.first { $0.caseID == line.caseID && $0.lines == line.lines }?.reference
    }
}

/// 前と違った行 1 つ: 原文・正解 (在れば)・前の出力・今の出力
struct TrainingChangedLine: View {
    let line: ExamLineChange
    let expected: String?

    var body: some View {
        VStack(alignment: .leading, spacing: 2) {
            row(L("Source"), line.source)
            if let expected { row(L("Answer"), expected) }
            row(L("Before"), (line.outputBefore ?? "-") + "  (" + TrainingText.lineKindText(line.before) + ")")
            row(L("Now"), (line.outputAfter ?? "-") + "  (" + TrainingText.lineKindText(line.after) + ")")
        }
        .font(.caption)
    }

    private func row(_ name: String, _ text: String) -> some View {
        Text(L("%1$@: %2$@", name, text))
            .fixedSize(horizontal: false, vertical: true)
            .lineLimit(4)
            .textSelection(.enabled)
    }
}

/// 節「前の結果」: 新しい 100 個 (日付・問題集・見出し・判定)。選ぶと上に出す。「削除…」
struct TrainingEarlierResultsSection: View {
    @Environment(AppModel.self) private var model
    @State private var deleteTarget: ExamResultSummary?

    var body: some View {
        Section {
            if model.training.results.isEmpty {
                Text(L("No tests yet."))
                    .foregroundStyle(.secondary)
            }
            ForEach(model.training.results) { summary in
                // 3 段: 題と「削除…」/ 札 (在る時だけ) / 数の文 (幅いっぱい。切らない)。
                // 題と数の文が札・ボタンと同じ行を分け合うと、長い言語で文が「…」で切れる (12-15 のドイツ語の絵 87)
                VStack(alignment: .leading, spacing: 4) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Button {
                            model.training.compareResultID = nil
                            model.training.shownResultID = summary.id
                        } label: {
                            Text(L("%1$@ · %2$@", HistorySheet.dateText(summary.date), TrainingText.examName(summary.examID)))
                                .fontWeight(model.training.shownResultID == summary.id ? .semibold : .regular)
                                .fixedSize(horizontal: false, vertical: true)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain)
                        Button(L("Delete…")) { deleteTarget = summary }
                            .fixedSize()
                            .disabled(model.training.isTesting)
                            .selfTestMark("training.test.delete." + summary.id)
                    }
                    // 役目ごとの判定 (役目の名前を添える)
                    let verdicts = model.training.verdicts[summary.id] ?? []
                    if !verdicts.isEmpty {
                        WrappingRow(spacing: 6, lineSpacing: 4) {
                            ForEach(Array(verdicts.enumerated()), id: \.offset) { _, item in
                                TrainingBadge(text: L("%1$@: %2$@", model.trainingRoleName(item.role),
                                                      TrainingText.verdictName(item.verdict)))
                                    .fixedSize()
                            }
                        }
                    }
                    Text(TrainingText.shortHeadline(summary.headline))
                        .font(.caption)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
            }
        } header: {
            Text(L("Earlier results"))
        }
        .alert(L("Delete this test result?"), isPresented: Binding(
            get: { deleteTarget != nil },
            set: { if !$0 { deleteTarget = nil } }
        ), presenting: deleteTarget) { summary in
            Button(L("Delete"), role: .destructive) {
                deleteTarget = nil
                model.deleteTrainingResult(summary.id)
            }
            Button(L("Cancel"), role: .cancel) {
                deleteTarget = nil
            }
        } message: { summary in
            Text(L("The result of “%1$@” (%2$@) will be deleted. This cannot be undone.", TrainingText.examName(summary.examID),
                   HistorySheet.dateText(summary.date)))
        }
    }
}
