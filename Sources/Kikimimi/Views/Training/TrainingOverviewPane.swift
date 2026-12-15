import KikimimiCore
import SwiftUI

/// 項目「概要」: あなたのモデルの部品・最後のテスト・最後に保存した状態
struct TrainingOverviewPane: View {
    @Environment(AppModel.self) private var model
    /// 解説の箱を開いているか
    @State private var showsGuide = false

    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(L("Your model"))
                            .font(.title3.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                            .lineLimit(3)
                        Spacer(minLength: 8)
                        Button {
                            showsGuide.toggle()
                        } label: {
                            Label(showsGuide ? L("Hide the explanation") : L("Show the explanation"), systemImage: "book")
                        }
                        .fixedSize()
                        .selfTestMark("training.overview.guide")
                    }
                    Text(L("The model in Kikimimi is made of the parts below. When you change a part, test it against the last time. Keep the change if it is better, and go back if it is worse."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(5)
                    if showsGuide {
                        TrainingGuide()
                    }
                }
            }
            TrainingPartsSection()
            TrainingLastTestSection()
            TrainingLastSavedSection()
        }
        .formStyle(.grouped)
        .onAppear {
            if UILoadHooks.isActive {
                let binding = $showsGuide
                UILoadHooks.setTrainingGuideShown = { binding.wrappedValue = $0 }
            }
        }
        .onDisappear {
            if UILoadHooks.isActive { UILoadHooks.setTrainingGuideShown = nil }
        }
    }
}

/// 「概要」の解説の箱 (育成とは・進め方・こつ。設定の「メモリ」の解説の箱と同じ作り)
struct TrainingGuide: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            part(L("What training is"), [
                L("Training means making the model's answers better for the way you use it. The base models stay as they are; you change the memory, the dictionary, the vocabulary hints and the switches.")
            ])
            part(L("How to do it"), [
                L("1. Change something (write memory, add a fix to the dictionary, or turn a switch on or off)."),
                L("2. Test it. The same questions are used, so you can compare with the last time."),
                L("3. If it got better, save that state. If it got worse, go back to the earlier state."),
                L("4. Saved states are listed in “History”. You can go back to any of them.")
            ], bullets: false)
            part(L("Tips"), [
                L("Change one thing at a time, so you can tell what made the difference."),
                L("A test does not have many questions. A small difference may be chance."),
                L("The state before going back is saved automatically.")
            ])
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor.opacity(0.25)))
        .onAppear { if UILoadHooks.isActive { UILoadHooks.trainingGuideShown = true } }
        .onDisappear { if UILoadHooks.isActive { UILoadHooks.trainingGuideShown = false } }
        .selfTestMark("training.overview.guideBox")
    }

    /// 見出しと、文の並び (bullets が true なら頭に「•」)
    private func part(_ title: String, _ lines: [String], bullets: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.callout.weight(.semibold))
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if bullets {
                        Text(verbatim: "•")
                            .foregroundStyle(.secondary)
                    }
                    Text(line)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(6)
                }
            }
        }
    }
}

/// 節「モデルの部品」: 部品ごとに、今の値と「?」と、設定の窓へ跳ぶ行
struct TrainingPartsSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Section {
            TrainingPartRow(id: "base", title: L("Base models"),
                            explanation: L("The models that do the work: speech recognition and the LLMs. Training here does not change them. To use another model, choose it in “Models” in Settings."),
                            values: baseValues) {
                TrainingSettingsJump(title: L("Get or delete models…"), tab: .models, mark: "base")
            }
            TrainingPartRow(id: "adapters", title: L("Adapters (LoRA)"),
                            explanation: L("An adapter is a small file that changes how the LLM answers. It is made by fine-tuning on your corrections. The audit adapter is used for audit, and the translation adapter for translation."),
                            values: adapterValues) {
                TrainingSettingsJump(title: L("Open “%@” in Settings…", SettingsTab.models.title), tab: .models, mark: "adapters")
            }
            TrainingPartRow(id: "memory", title: L("Memory"),
                            explanation: L("Text that each role reads before every request. It changes the tone of the answers and what the model pays attention to."),
                            values: memoryValues) {
                TrainingSettingsJump(title: L("Write memory (system prompt)…"), tab: .memory, mark: "memory")
            }
            TrainingPartRow(id: "dictionary", title: L("Dictionary"),
                            explanation: L("Fixes and translations the app has learned from your edits. They are used before the LLM is asked, so they work right away."),
                            values: dictionaryValues) {
                TrainingSettingsJump(title: L("Open “%@” in Settings…", SettingsTab.dictionary.title), tab: .dictionary,
                                     mark: "dictionary")
            }
            TrainingPartRow(id: "hints", title: L("Vocabulary hints"),
                            explanation: L("Write proper nouns and technical terms here, and they are more likely to come out with that spelling. You can leave this empty."),
                            values: [characters(model.initialPrompt)]) {
                TrainingSettingsJump(title: L("Open “%@” in Settings…", SettingsTab.transcription.title), tab: .transcription,
                                     mark: "hints")
            }
            TrainingPartRow(id: "switches", title: L("Switches"),
                            explanation: L("Switches turn parts of the model on or off. Turning one off keeps what was learned; it is only not used."),
                            values: switchValues) {
                TrainingSettingsJump(title: L("Open “%@” in Settings…", SettingsTab.llm.title), tab: .llm, mark: "switches.llm")
                TrainingSettingsJump(title: L("Open “%@” in Settings…", SettingsTab.dictionary.title), tab: .dictionary,
                                     mark: "switches.dictionary")
            }
        } header: {
            Text(L("Parts of the model"))
        }
    }

    /// 「名前: 値」の 1 行
    private func line(_ name: String, _ value: String) -> String {
        L("%1$@: %2$@", name, value)
    }

    /// 字数 (空なら「空」)
    private func characters(_ text: String) -> String {
        text.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty
            ? L("Empty") : LPlural(text.count, one: "%d character", other: "%d characters")
    }

    private var baseValues: [String] {
        let chat = model.chatLLMModelID.isEmpty ? L("Same as audit & translation") : model.llmName(id: model.chatLLMModelID)
        return [line(L("Transcription model"), model.transcriptionModelName),
                line(L("Audit & translation LLM"), model.llmName(id: model.llmModelID)),
                line(L("Chat LLM"), chat)]
    }

    private var adapterValues: [String] {
        [line(L("Audit adapter"), model.hasAdapter ? L("Added") : L("Not added")),
         line(L("Translation adapter"), model.hasTranslationAdapter ? L("Added") : L("Not added")),
         line(L("Use the adapters"), model.useAdapter ? L("On") : L("Off"))]
    }

    private var memoryValues: [String] {
        MemoryRole.allCases.map { line($0.title, characters(model.memoryText(for: $0))) }
    }

    private var dictionaryValues: [String] {
        [LPlural(model.ledger.corrections.count, one: "%d learned correction", other: "%d learned corrections"),
         LPlural(model.translationMemory.sentences.count, one: "%d remembered translation", other: "%d remembered translations"),
         LPlural(model.translationMemory.terms.count, one: "%d term", other: "%d terms")]
    }

    private var switchValues: [String] {
        [SettingKey.auditContextCheck, .useLedger, .reuseTranslationMemory].map { key in
            line(model.trainingSettingName(key.rawValue), model.trainingValueText(key.rawValue, model.modelStateValue(key)))
        }
    }
}

/// 部品 1 つの行: 名前と「?」、今の値の行、跳ぶ行
struct TrainingPartRow<Jumps: View>: View {
    let id: String
    let title: String
    let explanation: String
    let values: [String]
    @ViewBuilder let jumps: Jumps

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 6) {
                Text(title)
                    .font(.headline)
                ExplainButton(title: title, text: explanation)
                Spacer(minLength: 0)
            }
            ForEach(Array(values.enumerated()), id: \.offset) { _, value in
                Text(value)
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(4)
            }
            WrappingRow(spacing: 12, lineSpacing: 4) {
                jumps
            }
        }
        .selfTestMark("training.part." + id)
        // 確認の最中だけ、出した値を覚える (SwiftUI の字は窓から読めないので)
        .task(id: values) {
            if UILoadHooks.isActive { UILoadHooks.trainingPartsSeen[id] = values }
        }
    }
}

/// 節「最後のテスト」: いちばん新しい結果の日付・問題集・役目ごとの見出し・前との判定。まだ無ければ、テストへ跳ぶ行
struct TrainingLastTestSection: View {
    @Environment(AppModel.self) private var model
    /// 読んだ結果 (いちばん新しい物と、同じ問題集の 1 つ前の物との比べ)
    @State private var loaded: Loaded?

    struct Loaded: Equatable, Sendable {
        let id: String
        let result: ExamResult
        let comparisons: [ExamRoleComparison]
    }

    var body: some View {
        let latest = model.training.results.first
        Section {
            if let latest {
                VStack(alignment: .leading, spacing: 6) {
                    Text(L("%1$@ · %2$@", HistorySheet.dateText(latest.date), TrainingText.examName(latest.examID)))
                        .font(.callout.weight(.semibold))
                    if let loaded, loaded.id == latest.id {
                        TrainingResultLines(result: loaded.result, comparisons: loaded.comparisons)
                    }
                }
                .selfTestMark("training.overview.lastTest")
            } else {
                HStack(spacing: 10) {
                    Text(L("No tests yet."))
                        .foregroundStyle(.secondary)
                    Button(L("Test…")) { model.training.section = .test }
                        .buttonStyle(.link)
                        .fixedSize()
                        .selfTestMark("training.overview.toTest")
                    Spacer(minLength: 0)
                }
            }
        } header: {
            Text(L("Last test"))
        }
        // 結果の一覧が変わった時 (1 つ前を消した時など) にも読み直す (比べる相手が変わるため)
        .task(id: model.training.results.map(\.id)) { await load(latest) }
    }

    /// いちばん新しい結果と、同じ問題集 (同じ指紋) の 1 つ前の結果を読み、役目ごとに比べる。
    /// 読むのと比べるのは裏で (結果のファイルは大きい事が在る。画面を固めない)
    private func load(_ latest: ExamResultSummary?) async {
        guard let latest, let store = model.training.resultStore else {
            loaded = nil
            return
        }
        let previousID = model.training.results.dropFirst().first(where: { $0.examFingerprint == latest.examFingerprint })?.id
        let latestID = latest.id
        let made = await Task.detached(priority: .userInitiated) { () -> Loaded? in
            guard let result = try? store.load(latestID) else { return nil }
            var comparisons: [ExamRoleComparison] = []
            if let previousID, let before = try? store.load(previousID) {
                comparisons = ExamComparison.compare(before: before, after: result)
            }
            return Loaded(id: latestID, result: result, comparisons: comparisons)
        }.value
        guard !Task.isCancelled else { return }
        loaded = made
    }
}

/// テストの結果の、役目ごとの見出しと判定の札 (「概要」の最後のテスト。後の段で「テスト」でも使う)
struct TrainingResultLines: View {
    let result: ExamResult
    let comparisons: [ExamRoleComparison]

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            if let audit = result.audit {
                roleBlock(title: L("Audit"), lines: [TrainingText.auditHeadline(audit.score)],
                          comparison: comparisons.first { $0.role == .audit }, referenceOnly: audit.referenceOnly)
            }
            if let translation = result.translation {
                let headline = result.headline
                roleBlock(title: L("Translation"),
                          lines: TrainingText.translationHeadline(passed: headline.translationPassed ?? 0,
                                                                  lines: headline.translationLines ?? 0,
                                                                  chrF: headline.translationChrF),
                          comparison: comparisons.first { $0.role == .translation }, referenceOnly: translation.referenceOnly)
            }
        }
    }

    private func roleBlock(title: String, lines: [String], comparison: ExamRoleComparison?, referenceOnly: Bool) -> some View {
        VStack(alignment: .leading, spacing: 3) {
            WrappingRow(spacing: 6, lineSpacing: 4) {
                Text(title)
                    .font(.callout.weight(.semibold))
                    .fixedSize()
                if let comparison {
                    TrainingBadge(text: TrainingText.verdictName(comparison.verdict))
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
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                Text(line)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(4)
            }
            if let reason = comparison.flatMap({ TrainingText.verdictReason($0.verdict) }) {
                Text(reason)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(3)
            }
        }
    }
}

/// 小さな札 (語を必ず出す。色だけで分けない)
struct TrainingBadge: View {
    let text: String

    var body: some View {
        Text(text)
            .font(.caption2.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
            .padding(.horizontal, 6)
            .padding(.vertical, 1)
            .background(Color.secondary.opacity(0.15), in: Capsule())
            .foregroundStyle(.secondary)
    }
}

/// 節「最後に保存した状態」: 日付・札・その後に変えた所。「今の状態を保存…」
struct TrainingLastSavedSection: View {
    @Environment(AppModel.self) private var model
    /// いちばん新しい版の状態 (版の id と、読んだ状態)
    @State private var saved: (id: String, state: ModelState)?

    var body: some View {
        let latest = model.training.versions.first
        Section {
            if let latest {
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("%1$@ · %2$@", HistorySheet.dateText(latest.saved), model.trainingTitle(of: latest)))
                        .font(.callout.weight(.semibold))
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(2)
                    if !latest.label.isEmpty {
                        TrainingBadge(text: TrainingText.originName(latest.origin))
                    }
                    changes(since: latest)
                }
            } else {
                Text(L("No saved states yet."))
                    .foregroundStyle(.secondary)
            }
            HStack {
                Button(L("Save the current state…")) { model.training.sheet = .save }
                    .disabled(model.training.isWorking || model.training.versionStore == nil)
                    .selfTestMark("training.overview.save")
                Spacer(minLength: 0)
            }
        } header: {
            Text(L("Last saved state"))
        }
        .task(id: "\(latest?.id ?? "")|\(model.training.revision)") {
            // 版を読むのは裏で (画面を固めない)
            guard let latest, let store = model.training.versionStore else {
                saved = nil
                return
            }
            let id = latest.id
            let state = await Task.detached(priority: .userInitiated) { try? store.load(id) }.value
            guard !Task.isCancelled else { return }
            saved = state.map { (id, $0) }
        }
    }

    /// その後に変えた所 (今との違いの要約。無ければ「変えていません」)
    @ViewBuilder
    private func changes(since latest: ModelVersionInfo) -> some View {
        if latest.isUnreadable {
            Text(L("Cannot be read"))
                .font(.callout)
                .foregroundStyle(.secondary)
        } else if let saved, saved.id == latest.id, let current = model.readyModelState() {
            let parts = model.trainingChangedParts(ModelState.diff(from: saved.state, to: current))
            if parts.isEmpty {
                Text(L("No changes since then."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                Text(L("Changed since then:"))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                ForEach(Array(parts.enumerated()), id: \.offset) { _, part in
                    HStack(alignment: .firstTextBaseline, spacing: 6) {
                        Text(verbatim: "•")
                            .foregroundStyle(.secondary)
                        Text(part)
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                            .lineLimit(3)
                    }
                }
            }
        }
    }
}

/// 「今の状態を保存…」の紙: 札 (80 字まで。空でもよい) を入れて保存する
struct TrainingSaveSheet: View {
    @Environment(AppModel.self) private var model
    let close: () -> Void
    @State private var label = ""

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text(L("Save the current state"))
                .font(.headline)
            TextField(L("Name (optional)"), text: $label)
                .textFieldStyle(.roundedBorder)
                .onChange(of: label) { _, new in
                    if new.count > ModelVersionInfo.labelLimit { label = String(new.prefix(ModelVersionInfo.labelLimit)) }
                }
            Text(L("The memory, the dictionary, the vocabulary hints, the switches and the adapters are saved. You can go back to this state from “History”."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .lineLimit(5)
            // 「保存」を押せない時は、紙の中に理由を出す
            if model.training.isWorking {
                Text(L("Wait until saving or going back finishes."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(3)
                    .selfTestMark("training.save.blocked")
            }
            HStack {
                Spacer()
                Button(L("Cancel")) { close() }
                    .keyboardShortcut(.cancelAction)
                Button(L("Save")) { save() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(model.training.isWorking)
            }
        }
        .padding(20)
        .frame(width: 420)
    }

    /// 「保存」: 押した時の札を読んでから閉じ、保存する (Return で押すボタンなので、body で作った値を掴まない)
    private func save() {
        let text = label
        close()
        Task { await model.saveTrainingVersion(label: text) }
    }
}
