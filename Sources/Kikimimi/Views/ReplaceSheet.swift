import KikimimiCore
import SwiftUI

/// すべて置き換える画面 (検索の欄の横のメニューの「すべて置き換える…」)。
/// 1 つの結果の聞き取った文の中の語を、まとめて置き換える。打つたびに見通し (当たりの数・変わる行・残す行) を出し、
/// 「置き換える」は、見通しを押した時の結果で作り直して、行を直す道を 1 回だけ通す (`AppModel.applyReplace`)。
/// 置き換えた後は、この画面の中に結果と「元に戻す」を出す。
/// 行を直す画面と同じく、一覧の外のシートに置く
struct ReplaceSheet: View {
    @Environment(AppModel.self) private var model
    let job: Job
    let request: ReplaceRequest
    @State private var find = ""
    @State private var replacement = ""
    @State private var matchCase = false
    /// 「この直しを覚える」(初めは切)
    @State private var remember = false
    @State private var started = false
    /// 置き換えた後の結果 (置き換える前は nil)
    @State private var outcome: ReplaceOutcome?

    /// 見通しに出す行の上限 (ほかは「ほか N 件」の 1 行にする)
    static let shownLimit = 200

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Replace all"))
                .font(.headline)
            if let outcome {
                done(outcome)
            } else {
                form
            }
        }
        .padding(20)
        .frame(width: 600)
        .onAppear {
            guard !started else { return }
            started = true
            find = request.find
            replacement = request.replacement
        }
    }

    // MARK: 置き換える前

    @ViewBuilder
    private var form: some View {
        let transcript = job.transcript
        let plan = transcript.map {
            ReplaceAll.plan(segments: $0.segments, find: find, replacement: replacement, matchCase: matchCase)
        } ?? ReplaceAll.Plan()
        let pair = AppModel.replacePair(find: find, replacement: replacement)
        Grid(alignment: .leading, horizontalSpacing: 10, verticalSpacing: 8) {
            GridRow {
                Text(L("Find"))
                    .gridColumnAlignment(.trailing)
                TextField(L("Find"), text: $find, prompt: Text(L("Find")))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
            }
            GridRow {
                Text(L("Replace with"))
                TextField(L("Replace with"), text: $replacement, prompt: Text(L("Replace with")))
                    .labelsHidden()
                    .textFieldStyle(.roundedBorder)
            }
            GridRow {
                Color.clear.frame(width: 0, height: 0)
                Toggle(L("Match case"), isOn: $matchCase)
                    .toggleStyle(.checkbox)
            }
        }
        if ReplaceAll.isUsable(find) {
            Text(Self.countLine(matches: plan.matchCount, lines: plan.lineCount))
                .font(.callout.weight(.semibold))
                .monospacedDigit()
            preview(plan)
            if !plan.skipped.isEmpty {
                Label(LPlural(plan.skipped.count,
                              one: "%d line is left as it is: replacing would make it empty or too long.",
                              other: "%d lines are left as they are: replacing would make them empty or too long."),
                      systemImage: "exclamationmark.triangle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if let transcript, hasTranslation(plan, in: transcript) {
                Label(L("Replacing removes the translations of the changed lines. To translate them again, use “%@”.",
                        L("Translate the rest")),
                      systemImage: "info.circle")
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        // 学習した直しを使う設定で、組にできる 2 つの語の時だけ出す (行を直す画面の「この直しを覚える」と同じ文)
        if model.useLedger, let pair {
            VStack(alignment: .leading, spacing: 4) {
                Toggle(isOn: $remember) {
                    HStack(spacing: 6) {
                        Text(L("Remember this fix"))
                        Text(pair.wrong)
                            .foregroundStyle(.secondary)
                        Image(systemName: "arrow.right")
                            .foregroundStyle(.secondary)
                        Text(pair.right)
                            .foregroundStyle(.secondary)
                    }
                    .lineLimit(1)
                }
                .toggleStyle(.checkbox)
                Text(L("From the next audit, the same mishearing gets this fix as a suggestion."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        HStack {
            Spacer()
            Button(L("Cancel")) { close() }
                .keyboardShortcut(.cancelAction)
            Button(L("Replace")) { replace() }
                .keyboardShortcut(.defaultAction)
                .disabled(plan.isEmpty || !model.canReplace(job))
        }
    }

    /// 変わる行の見通し (時刻・今の文 (当たりに色)・置き換えた後の文)。行が多い時は 200 行までにし、残りは 1 行で数を出す
    private func preview(_ plan: ReplaceAll.Plan) -> some View {
        ScrollView {
            LazyVStack(alignment: .leading, spacing: 8) {
                ForEach(plan.lines.prefix(Self.shownLimit)) { line in
                    HStack(alignment: .firstTextBaseline, spacing: 10) {
                        Text(TimeFormat.short(line.start))
                            .font(.caption.monospacedDigit())
                            .foregroundStyle(Color.accentColor)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(Self.marked(line.before, find: find, matchCase: matchCase))
                                .foregroundStyle(.secondary)
                            HStack(alignment: .firstTextBaseline, spacing: 4) {
                                Image(systemName: "arrow.turn.down.right")
                                    .font(.caption)
                                    .foregroundStyle(.secondary)
                                Text(line.after)
                            }
                        }
                        .fixedSize(horizontal: false, vertical: true)
                    }
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                if plan.lines.count > Self.shownLimit {
                    Text(LPlural(plan.lines.count - Self.shownLimit, one: "and %d more", other: "and %d more"))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
            }
            .padding(8)
        }
        .frame(height: 240)
        .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 6))
        .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(nsColor: .separatorColor)))
    }

    /// 変わる行のどれかに訳が在るか (その区間の訳・ほかの区間の訳に含まれている)
    private func hasTranslation(_ plan: ReplaceAll.Plan, in transcript: Transcript) -> Bool {
        guard !plan.isEmpty else { return false }
        let translated = Set(transcript.segments.filter { $0.translation != nil }.map(\.id)).union(transcript.coveredIDs)
        return plan.lines.contains { translated.contains($0.segmentID) }
    }

    /// 当たりの数と行の数の 1 行 (「2 行の中に 3 か所」)
    static func countLine(matches: Int, lines: Int) -> String {
        L("%1$@ in %2$@", LPlural(matches, one: "%d place", other: "%d places"),
          LPlural(lines, one: "%d line", other: "%d lines"))
    }

    /// 文の中の当たりに、検索と同じ色を付ける
    static func marked(_ text: String, find: String, matchCase: Bool) -> AttributedString {
        var out = AttributedString()
        var cursor = text.startIndex
        for r in ReplaceAll.matchRanges(in: text, find: find, matchCase: matchCase) {
            out += AttributedString(String(text[cursor..<r.lowerBound]))
            var hit = AttributedString(String(text[r]))
            hit.backgroundColor = SearchHighlight.color
            out += hit
            cursor = r.upperBound
        }
        out += AttributedString(String(text[cursor...]))
        return out
    }

    private func replace() {
        guard let result = model.applyReplace(find: find, replacement: replacement, matchCase: matchCase,
                                              remember: remember && model.useLedger, in: job) else { return }
        outcome = result
    }

    // MARK: 置き換えた後

    @ViewBuilder
    private func done(_ outcome: ReplaceOutcome) -> some View {
        Label(L("Replaced %1$@ in %2$@.", LPlural(outcome.matches, one: "%d place", other: "%d places"),
                LPlural(outcome.lines, one: "%d line", other: "%d lines")),
              systemImage: "checkmark.circle")
            .monospacedDigit()
        HStack {
            Button(L("Undo")) {
                model.undoReplace(in: job)
                close()
            }
            .disabled(!model.canUndoReplace(job))
            Spacer()
            Button(L("Close")) { close() }
                .keyboardShortcut(.defaultAction)
        }
    }

    private func close() {
        model.replaceRequest = nil
    }
}
