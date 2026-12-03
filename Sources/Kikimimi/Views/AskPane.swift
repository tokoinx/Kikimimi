import AppKit
import KikimimiCore
import SwiftUI

/// 結果の右の質問の欄 (文字起こしへの質問と答え)。答え (job.answers) と、答えている途中の様子 (AskState) を見るのは、
/// この部品だけにする (結果の画面や一覧が見ると、答えが届くたび・進み具合が変わるたびに、数千行の一覧まで作り直すことになる。
/// 要約の欄 OutlinePane と同じ作り)。答えの時刻を押すと、その元の行へ一覧が跳ぶ (根拠の行を確かめられる)
struct AskPane: View {
    @Environment(AppModel.self) private var model
    let job: Job
    /// 入力欄に字を打っている (Return で送る)
    @FocusState private var inputFocused: Bool

    /// 終わりの印 (新しい答えが届いたら、ここまで動かす)
    private static let bottomID = "ask-bottom"

    var body: some View {
        let state = model.askState
        let runningHere = state.jobID == job.id
        VStack(alignment: .leading, spacing: 0) {
            ScrollViewReader { proxy in
                ScrollView {
                    LazyVStack(alignment: .leading, spacing: 14) {
                        if job.answers.isEmpty && !runningHere {
                            Text(L("Ask a question about this recording. The LLM on your Mac answers only from the transcript, and each point shows the lines it comes from."))
                                .font(.callout)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        ForEach(job.answers) { answer in
                            AnswerView(job: job, answer: answer)
                        }
                        if runningHere {
                            running(state)
                        }
                        if let error = state.error(for: job) {
                            Label(error, systemImage: "exclamationmark.triangle")
                                .font(.callout)
                                .foregroundStyle(.red)
                                .fixedSize(horizontal: false, vertical: true)
                        }
                        Color.clear
                            .frame(height: 1)
                            .id(Self.bottomID)
                    }
                    .padding(12)
                    .frame(maxWidth: .infinity, alignment: .leading)
                }
                .onAppear { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
                .onChange(of: job.answers.last?.id) { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
                .onChange(of: runningHere) { proxy.scrollTo(Self.bottomID, anchor: .bottom) }
            }
            Divider()
            input(state, runningHere: runningHere)
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    /// 答えている途中: 質問と「読んでいます n/m」(LLM の番を待つ間は、その知らせ) と「止める」、ここまでに見つかった要点
    private func running(_ state: AskState) -> some View {
        let present = Set((job.transcript?.segments ?? []).lazy.map(\.id))
        return VStack(alignment: .leading, spacing: 6) {
            Text(state.question)
                .font(.callout.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                ProgressView()
                    .controlSize(.small)
                Text(state.waiting || state.total == 0
                     ? L("Waiting for the LLM… (it is loading, or an audit or translation is using it)")
                     : L("Reading %1$d/%2$d", state.done, state.total))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 0)
                Button(L("Stop")) { model.stopAsk() }
                    .controlSize(.small)
                    .disabled(state.stopping)
                    .help(L("Stop reading and keep the points found so far"))
            }
            ForEach(Array(state.found.enumerated()), id: \.offset) { _, point in
                AnswerPointView(job: job, point: point, present: present)
            }
        }
    }

    /// 下の入力の所: 質問の欄 (1〜3 行。Return で送る) と「送る」、LLM が無い時の 1 文、確かめ方の 1 行
    private func input(_ state: AskState, runningHere: Bool) -> some View {
        @Bindable var state = state
        let canSend = model.canAsk(job) && model.canUseLLMForQuestions && !state.isRunning
            && !TranscriptQA.tidyQuestion(state.draft).isEmpty
        return VStack(alignment: .leading, spacing: 6) {
            if !model.canUseLLMForQuestions {
                Text(model.llmNeededForQuestions)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(alignment: .bottom, spacing: 6) {
                TextField(L("Ask about the transcript"), text: $state.draft, axis: .vertical)
                    .lineLimit(1...3)
                    .textFieldStyle(.roundedBorder)
                    .focused($inputFocused)
                    .onSubmit { send() }
                Button(L("Send")) { send() }
                    .disabled(!canSend)
            }
            Text(L("Answers can be wrong. Press a time to check the line it comes from."))
                .font(.caption2)
                .foregroundStyle(.tertiary)
                .fixedSize(horizontal: false, vertical: true)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    private func send() {
        let state = model.askState
        guard model.canAsk(job), !state.isRunning, !TranscriptQA.tidyQuestion(state.draft).isEmpty else { return }
        let question = state.draft
        state.draft = ""
        model.ask(question, in: job)
    }
}

/// 答え 1 つ: 太字の質問、要点 (押すと元の行へ跳ぶ時刻つき)、モデルと日時、「コピー」「削除」
private struct AnswerView: View {
    @Environment(AppModel.self) private var model
    let job: Job
    let answer: TranscriptAnswer

    var body: some View {
        // まだ在る区間 (無くなった行の時刻は押せない)
        let present = Set((job.transcript?.segments ?? []).lazy.map(\.id))
        VStack(alignment: .leading, spacing: 6) {
            Text(answer.question)
                .font(.callout.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
                .accessibilityLabel(Text(L("Question: %@", answer.question)))
            if answer.isNotFound {
                Text(L("The transcript does not seem to say."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            ForEach(Array(answer.points.enumerated()), id: \.offset) { _, point in
                AnswerPointView(job: job, point: point, present: present)
            }
            if let note = answer.unreadNote {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                Text(L("Made with %1$@ · %2$@", answer.model, answer.date.formatted(date: .abbreviated, time: .shortened)))
                    .font(.caption)
                    .foregroundStyle(.tertiary)
                    .lineLimit(2)
                    .fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 4)
                Button(L("Copy")) { model.copyAnswer(answer) }
                    .help(L("Copy this answer as Markdown text"))
                Button(L("Delete")) { model.deleteAnswer(answer.id, in: job) }
                    .help(L("Delete this answer"))
            }
            .controlSize(.small)
        }
        .padding(.bottom, 4)
    }
}

/// 要点 1 つ: 文と、根拠の行の時刻 (押すと、その行へ跳ぶ。無くなった行の時刻は押せない)。答えと、答えている途中の要点で使う
/// 議事録の欄 (MinutesPane) の項目にも使う (isMinutesItem。読み上げの名前だけが変わる)
struct AnswerPointView: View {
    @Environment(AppModel.self) private var model
    let job: Job
    let point: TranscriptAnswer.Point
    let present: Set<UUID>
    var isMinutesItem = false

    var body: some View {
        pointView(point, present: present)
    }

    /// 要点 1 つ: 文と、根拠の行の時刻 (押すと、その行へ跳ぶ)
    private func pointView(_ point: TranscriptAnswer.Point, present: Set<UUID>) -> some View {
        HStack(alignment: .firstTextBaseline, spacing: 6) {
            Text(verbatim: "•")
                .foregroundStyle(.tertiary)
            VStack(alignment: .leading, spacing: 2) {
                Text(point.text)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
                    .accessibilityLabel(Text(isMinutesItem ? L("Minutes item: %@", point.text) : L("Answer: %@", point.text)))
                HStack(spacing: 8) {
                    ForEach(Array(point.sources.enumerated()), id: \.offset) { _, source in
                        sourceButton(source, present: present.contains(source.id))
                    }
                }
            }
        }
        .font(.callout)
        .frame(maxWidth: .infinity, alignment: .leading)
    }

    private func sourceButton(_ source: TranscriptAnswer.Source, present: Bool) -> some View {
        let time = TimeFormat.short(source.time)
        return Button {
            model.jumpToAnswerSource(in: job, source: source)
        } label: {
            Text(time)
                .font(.caption.monospacedDigit())
                .foregroundStyle(present ? Color.accentColor : Color.secondary)
        }
        .buttonStyle(.plain)
        .disabled(!present)
        .help(present ? L("Show the line this comes from (%@)", time) : L("This line is no longer in the transcript"))
        .accessibilityLabel(Text(L("Show the line this comes from (%@)", time)))
    }
}
