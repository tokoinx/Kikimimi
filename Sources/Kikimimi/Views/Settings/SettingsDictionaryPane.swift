import KikimimiCore
import SwiftUI

/// 設定の「辞書」(アプリが覚えた語と直し: 学習した直し・覚えた訳・訳語・止めた検査)
struct DictionarySettingsForm: View {
    var body: some View {
        Form {
            LearnedCorrectionsSection()
            RememberedTranslationsSection()
            // 辞書を変えたら、テストで前と比べる (窓「育成」の「テスト」へ)
            Section {
                TrainingTestLink(mark: "dictionary")
            }
        }
        .formStyle(.grouped)
    }
}

/// 設定の「覚えた訳」: 対訳の行で利用者が直した訳の記憶。次の翻訳に使うかの入・切、一覧・削除。
/// 消すのは記憶だけ (結果に残っている直した訳は、そのまま)。
/// 下に「訳語」(訳語の対) の小さな一覧を置く: 訳す先の言語・原文の語・訳語。足す行と、1 件ずつ消すボタン。
/// その下に、利用者の判定から学んで「印を出さなくなった検査」の一覧を置く (1 つも無い時は出さない)
struct RememberedTranslationsSection: View {
    @Environment(AppModel.self) private var model
    @State private var newTermSource = ""
    @State private var newTermTranslation = ""
    /// 足す訳語の訳す先 (nil の間は、設定の「訳す先の言語」を使う)
    @State private var newTermTarget: String?

    var body: some View {
        @Bindable var model = model
        Section {
            Toggle(L("Use remembered translations in the next translation"), isOn: $model.reuseTranslationMemory)
                .selfTestMark("settings.dictionary.reuse")
            let sentences = model.translationMemory.sentences.sorted { $0.updated > $1.updated }
            if sentences.isEmpty {
                Text(L("None yet. When you edit a translation in the bilingual view, it is remembered here."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            } else {
                Text(LPlural(sentences.count, one: "%d remembered translation", other: "%d remembered translations"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            ForEach(sentences) { entry in
                HStack(alignment: .top) {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(TranslationTarget.displayName(for: entry.target))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                        Text(entry.source)
                            .textSelection(.enabled)
                        Text(entry.translation)
                            .foregroundStyle(.secondary)
                            .textSelection(.enabled)
                    }
                    Spacer()
                    Button(L("Delete")) { model.removeRememberedTranslation(entry.id) }
                }
            }
            terms
            suppressedChecks
        } header: {
            SettingsSectionHeader(title: L("Remembered translations"),
                                  explanation: L("When the same sentence comes up again in a translation into the same language, your translation is used without asking the LLM. Short sentences are always translated again, because their meaning depends on the scene. “Translate this sentence again” always asks the LLM. Deleting here removes only the remembered translation; translations in your results stay as they are. They are saved only on this Mac."))
        }
    }

    /// 印を出さなくなった検査の一覧 (訳す先の言語・検査の名前・判定の数)。1 件ずつ [元に戻す]。1 つも無ければ何も出さない
    @ViewBuilder private var suppressedChecks: some View {
        let counts = model.translationMemory.suppressedGate
        if !counts.isEmpty {
            Text(L("Checks that no longer mark lines"))
                .font(.callout.weight(.semibold))
            ForEach(counts, id: \.self) { count in
                HStack {
                    Text(TranslationTarget.displayName(for: count.target))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Text(Self.checkName(count.check))
                    Text(L("Marked fine %1$d times / edited %2$d times", count.confirmed, count.edited))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Spacer()
                    Button(L("Undo")) { model.resetGateCheck(count.check, target: count.target) }
                }
            }
            Text(L("When you mark most lines flagged by a check as fine, that check stops marking lines in that language. “Undo” turns it back on."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .lineLimit(4)
        }
    }

    /// 検査の符号の、短い名前 (知らない符号は、符号のまま)
    static func checkName(_ check: String) -> String {
        switch check {
        case TranslationGate.number: return L("Missing number")
        case TranslationGate.language: return L("Wrong language")
        case TranslationGate.copied: return L("Same as the original")
        case TranslationGate.repeated: return L("Repeated words")
        case TranslationGate.short: return L("Too short")
        case TranslationGate.term: return L("Missing term")
        default: return check
        }
    }

    /// 訳語の対の一覧と、足す行
    @ViewBuilder private var terms: some View {
        HStack(spacing: 6) {
            Text(L("Terms"))
                .font(.callout.weight(.semibold))
            ExplainButton(title: L("Terms"),
                          text: L("In the next translations into that language, the LLM is told to translate the word as you decided. If a translation does not use it, the line is marked “Needs review”. Terms are used only while “Use remembered translations in the next translation” is on."))
        }
        let pairs = model.translationMemory.termList()
        if pairs.isEmpty {
            Text(L("No terms yet."))
                .font(.callout)
                .foregroundStyle(.secondary)
        }
        ForEach(pairs) { pair in
            HStack {
                Text(TranslationTarget.displayName(for: pair.target))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text("\(pair.source) → \(pair.translation)")
                    .textSelection(.enabled)
                Spacer()
                Button(L("Delete")) { model.removeTerm(pair.id) }
            }
        }
        let target = newTermTarget ?? model.translationLanguage
        // 足す行は 2 段 (訳す先と原文の語 / 訳語と「追加」)。設定の窓の右の列は 570 pt ほどで、1 段に並べると、
        // 長い言語で欄の薄い字が欄に入らない (2026-12-15 に SETTINGS CHECK で見た)
        HStack {
            Picker(L("Translate into"), selection: Binding(get: { target }, set: { newTermTarget = $0 })) {
                ForEach(TranslationTarget.all, id: \.self) { code in
                    Text(TranslationTarget.displayName(for: code)).tag(code)
                }
            }
            .labelsHidden()
            .fixedSize()
            TextField(L("Word in the original"), text: $newTermSource, prompt: Text(L("Word in the original")))
                .labelsHidden()
        }
        HStack {
            Image(systemName: "arrow.right")
                .foregroundStyle(.secondary)
            TextField(L("Translation to use"), text: $newTermTranslation, prompt: Text(L("Translation to use")))
                .labelsHidden()
            Button(L("Add")) {
                if model.addTerm(source: newTermSource, translation: newTermTranslation, target: target) {
                    newTermSource = ""
                    newTermTranslation = ""
                }
            }
            .disabled(newTermSource.trimmingCharacters(in: .whitespaces).isEmpty
                      || newTermTranslation.trimmingCharacters(in: .whitespaces).isEmpty)
        }
    }
}

/// 設定の「学習した直し」: 監査の一覧で利用者が決めた直しの台帳。一覧・削除・自分で追加
struct LearnedCorrectionsSection: View {
    @Environment(AppModel.self) private var model
    @State private var newWrong = ""
    @State private var newRight = ""

    var body: some View {
        @Bindable var model = model
        Section {
            Toggle(L("Remember the fixes decided in the audit list and use them from next time"), isOn: $model.useLedger)
                .selfTestMark("settings.dictionary.ledger")
            let corrections = model.ledger.corrections.sorted { $0.updated > $1.updated }
            if corrections.isEmpty {
                Text(L("None yet. When you check or uncheck fixes in the audit list, they are remembered here."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
            ForEach(corrections) { correction in
                HStack {
                    VStack(alignment: .leading, spacing: 2) {
                        Text("\(correction.wrong) → \(correction.right)")
                            .textSelection(.enabled)
                        Text(Self.status(of: correction))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                    Spacer()
                    Button(L("Delete")) { model.removeCorrection(correction.id) }
                }
            }
            // 足す行は 2 段 (聞き間違えた語 / 正しい語と「追加」)。1 段では、長い言語で欄の薄い字が欄に入らない
            TextField(L("Misheard term"), text: $newWrong, prompt: Text(L("Misheard term (e.g. Roblocks)")))
                .labelsHidden()
            HStack {
                Image(systemName: "arrow.right")
                    .foregroundStyle(.secondary)
                TextField(L("Right term"), text: $newRight, prompt: Text(L("Right term (e.g. Roblox)")))
                    .labelsHidden()
                Button(L("Add")) {
                    if model.teachCorrection(wrong: newWrong, right: newRight) {
                        newWrong = ""
                        newRight = ""
                    }
                }
                .disabled(newWrong.trimmingCharacters(in: .whitespaces).isEmpty
                          || newRight.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        } header: {
            SettingsSectionHeader(title: L("Learned corrections"),
                                  explanation: L("Applied fixes are used from the next audit, before the LLM is asked. A fix applied once is shown as a suggestion; after it is applied twice, it is fixed automatically (fixes that change a number or a negation, or turn kana into kanji, are always suggestions). They are shown as “Learned corrections” in the list, so you can always undo them. A fix you undid is not used, even if the LLM suggests it again. The right term is also added to the vocabulary hints. Fixes you add here are always applied automatically. They are saved only on this Mac."))
        }
    }

    static func status(of correction: LearnedCorrection) -> String {
        if correction.taught { return L("Always fix (added by you)") }
        if correction.isAutomatic { return L("Fix automatically from now on (applied: %1$d, undone: %2$d)", correction.accepted, correction.rejected) }
        if correction.isActive { return L("Suggest next time (applied: %1$d, undone: %2$d. Apply it once more to fix it automatically)", correction.accepted, correction.rejected) }
        if correction.isBlocked { return L("No longer suggested (undone: %1$d, applied: %2$d)", correction.rejected, correction.accepted) }
        return L("On hold (applied: %1$d, undone: %2$d)", correction.accepted, correction.rejected)
    }
}
