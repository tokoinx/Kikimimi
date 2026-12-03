import AppKit
import KikimimiCore
import SwiftUI

/// 結果の右の要約の欄 (全体の要点とチャプター)。要約 (job.outline) を見るのは、この部品だけにする
/// (結果の画面や一覧が見ると、要約が出来るたびに、数千行の一覧まで作り直すことになる。メモの欄 NotesPane と同じ作り)。
/// 見出し・要点を押すと、その元の行へ一覧が跳ぶ (根拠の行を確かめられる)
struct OutlinePane: View {
    @Environment(AppModel.self) private var model
    let job: Job

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L("Summary"))
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if job.postState.task == .summarize {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel(Text(L("Summarizing…")))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            Divider()
            if let outline = job.outline {
                ScrollView {
                    content(outline)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider()
                footer(outline)
            } else {
                empty
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    /// 要約を作れるか (終わった結果で、文が在り、ほかの仕事が動いていない)
    private var canMake: Bool {
        job.status == .done && !(job.transcript?.segments.isEmpty ?? true) && !job.isPostActive
    }

    /// 要約がまだ無い時: 短い説明と「要約を作る」
    private var empty: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("A summary and chapters are made by the LLM on your Mac. Each point shows the line it comes from."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            Button(L("Make a summary")) { model.summarize(job) }
                .disabled(!canMake)
            Spacer(minLength: 0)
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// 中身。チャプターが数百になっても軽いように、LazyVStack で、見えている所のあたりだけを作る
    @ViewBuilder
    private func content(_ outline: Outline) -> some View {
        LazyVStack(alignment: .leading, spacing: 6) {
            if !outline.summary.isEmpty {
                heading(L("Key points"))
                ForEach(Array(outline.summary.enumerated()), id: \.offset) { _, point in
                    summaryButton(point)
                }
            }
            if !outline.chapters.isEmpty {
                heading(L("Chapters"))
                    .padding(.top, outline.summary.isEmpty ? 0 : 8)
                ForEach(outline.chapters) { chapter in
                    chapterView(chapter)
                        .padding(.bottom, 4)
                }
            }
        }
    }

    private func heading(_ text: String) -> some View {
        Text(text)
            .font(.caption.weight(.semibold))
            .foregroundStyle(.secondary)
            .accessibilityAddTraits(.isHeader)
    }

    /// 全体の要点 1 つ。要点はチャプターごとの物なので、押すと、そのチャプターの始まりの行へ跳ぶ
    private func summaryButton(_ point: Outline.Point) -> some View {
        Button {
            model.jumpToOutlineLine(in: job, segmentID: point.source, time: point.time)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: "•")
                    .foregroundStyle(.tertiary)
                Text(point.text)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.callout)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L("Show the line where this chapter starts (%@)", TimeFormat.short(point.time)))
        .accessibilityLabel(Text(L("Key point: %@", point.text)))
        .accessibilityHint(Text(L("Show the line where this chapter starts (%@)", TimeFormat.short(point.time))))
    }

    /// 要点 1 つ (押すと、元の行へ跳ぶ)
    private func pointButton(_ point: Outline.Point) -> some View {
        Button {
            model.jumpToOutlineLine(in: job, segmentID: point.source, time: point.time)
        } label: {
            HStack(alignment: .firstTextBaseline, spacing: 6) {
                Text(verbatim: "•")
                    .foregroundStyle(.tertiary)
                Text(point.text)
                    .multilineTextAlignment(.leading)
                    .fixedSize(horizontal: false, vertical: true)
            }
            .font(.caption)
            .frame(maxWidth: .infinity, alignment: .leading)
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .help(L("Show the line this comes from (%@)", TimeFormat.short(point.time)))
        .accessibilityLabel(Text(L("Key point: %@", point.text)))
        .accessibilityHint(Text(L("Show the line this comes from (%@)", TimeFormat.short(point.time))))
    }

    /// チャプター 1 つ: 時刻と見出し (押すと、話題の始まりの行へ跳ぶ)、その下に要点
    private func chapterView(_ chapter: Outline.Chapter) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Button {
                model.jumpToOutlineLine(in: job, segmentID: chapter.start, time: chapter.time)
            } label: {
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(TimeFormat.short(chapter.time))
                        .font(.callout.monospacedDigit())
                        .foregroundStyle(Color.accentColor)
                    Text(chapter.title)
                        .font(.callout.weight(.semibold))
                        .multilineTextAlignment(.leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
                .frame(maxWidth: .infinity, alignment: .leading)
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(L("Show the line where this chapter starts (%@)", TimeFormat.short(chapter.time)))
            .accessibilityLabel(Text(L("Chapter at %1$@: %2$@", TimeFormat.short(chapter.time), chapter.title)))
            ForEach(Array(chapter.points.enumerated()), id: \.offset) { _, point in
                pointButton(point)
                    .padding(.leading, 12)
            }
        }
    }

    /// 下の帯: 作ったモデルと日付、「作り直す」「コピー」
    private func footer(_ outline: Outline) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("Made with %1$@ · %2$@", outline.model, outline.date.formatted(date: .abbreviated, time: .shortened)))
                .font(.caption)
                .foregroundStyle(.tertiary)
                .lineLimit(2)
            HStack(spacing: 8) {
                Button(L("Make again")) { model.summarize(job) }
                    .disabled(!canMake)
                Button(L("Copy")) { model.copyOutline(of: job) }
                    .help(L("Copy the summary as Markdown text"))
                Spacer(minLength: 0)
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }
}
