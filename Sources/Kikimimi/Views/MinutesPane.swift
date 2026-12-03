import AppKit
import KikimimiCore
import SwiftUI

/// 結果の右の議事録の欄 (型ごとの区切りと項目)。議事録 (job.minutes) と、次に作る型 (job.minutesTemplate) を見るのは、
/// この部品だけにする (結果の画面や一覧が見ると、議事録が出来るたびに、数千行の一覧まで作り直すことになる。要約の欄 OutlinePane と同じ作り)。
/// 項目の時刻を押すと、その元の行へ一覧が跳ぶ (根拠の行を確かめられる)。作っている間の進みは、結果の画面の後処理の帯に出る
struct MinutesPane: View {
    @Environment(AppModel.self) private var model
    @Bindable var job: Job

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(job.minutes.map { L("Minutes: %@", $0.template.displayName) } ?? L("Minutes"))
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if isMaking {
                    ProgressView()
                        .controlSize(.small)
                        .accessibilityLabel(Text(L("Making minutes…")))
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            Divider()
            if let minutes = job.minutes {
                ScrollView {
                    content(minutes)
                        .padding(12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                }
                Divider()
                footer(minutes)
            } else {
                empty
            }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }

    /// 議事録を作っている・作るのを待っている
    private var isMaking: Bool {
        job.postState.task == .minutes || job.postQueue.contains(.minutes)
    }

    /// 議事録を作れるか (終わった結果で、文が在り、ほかの仕事が動いていない)
    private var canMake: Bool {
        job.status == .done && !(job.transcript?.segments.isEmpty ?? true) && !job.isPostActive
    }

    /// 型の選び (会議・インタビュー・講義)
    private var templatePicker: some View {
        Picker(L("Minutes type"), selection: $job.minutesTemplate) {
            ForEach(MinutesTemplate.allCases) { template in
                Text(template.displayName).tag(template)
            }
        }
        .pickerStyle(.menu)
        .fixedSize()
        .disabled(isMaking)
    }

    /// 議事録がまだ無い時: 短い説明と、型の選びと「議事録を作る」、確かめ方の 1 行
    private var empty: some View {
        VStack(alignment: .leading, spacing: 10) {
            Text(L("Minutes in a fixed form are made by the LLM on your Mac. Choose the type; each item shows the line it comes from."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            if !model.canUseLLMForQuestions {
                Text(model.llmNeededForMinutes)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack(spacing: 8) {
                templatePicker
                Button(L("Make minutes")) { model.makeMinutes(job, template: job.minutesTemplate) }
                    .disabled(!canMake)
            }
            Spacer(minLength: 0)
            caution
        }
        .padding(12)
        .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .topLeading)
    }

    /// 中身: 区切りごとの見出し (太字) と項目。項目の無い区切りは薄い字で「(なし)」
    private func content(_ minutes: Minutes) -> some View {
        // まだ在る区間 (無くなった行の時刻は押せない)
        let present = Set((job.transcript?.segments ?? []).lazy.map(\.id))
        // 区切りごとに 1 つの VStack にまとめ、LazyVStack の子は区切り (鍵で見分ける) だけにする。
        // 項目の ForEach を直に LazyVStack に並べると、番号 (0, 1, 2…) が区切りの間で重なり、
        // 項目が描かれずに空白になった (39 の絵で見た)。ふつうの VStack にすると、質問・議事録を
        // 切り替えた時に一覧の body が動いた (幅の求め方が変わるため) ので、LazyVStack のままにする。
        return LazyVStack(alignment: .leading, spacing: 6) {
            ForEach(Array(minutes.template.sections.enumerated()), id: \.element.key) { offset, section in
                VStack(alignment: .leading, spacing: 6) {
                    Text(section.title)
                        .font(.callout.weight(.semibold))
                        .padding(.top, offset == 0 ? 0 : 8)
                        .accessibilityAddTraits(.isHeader)
                    let items = minutes.items(for: section.key)
                    if items.isEmpty {
                        Text(L("(none)"))
                            .font(.callout)
                            .foregroundStyle(.tertiary)
                    } else {
                        ForEach(Array(items.enumerated()), id: \.offset) { _, item in
                            AnswerPointView(job: job, point: item, present: present, isMinutesItem: true)
                        }
                    }
                }
                .frame(maxWidth: .infinity, alignment: .leading)
            }
            if let note = minutes.unreadNote {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .padding(.top, 8)
            }
        }
    }

    /// 下の帯: 作ったモデルと日時、型の選びと「作り直す」「コピー」、確かめ方の 1 行
    private func footer(_ minutes: Minutes) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            Text(L("Made with %1$@ · %2$@", minutes.model, minutes.date.formatted(date: .abbreviated, time: .shortened)))
                .font(.caption)
                .foregroundStyle(.tertiary)
                .lineLimit(2)
                .fixedSize(horizontal: false, vertical: true)
            HStack(spacing: 8) {
                templatePicker
                Button(L("Make again")) { model.makeMinutes(job, template: job.minutesTemplate) }
                    .disabled(!canMake)
                Button(L("Copy")) { model.copyMinutes(of: job) }
                    .help(L("Copy the minutes as Markdown text"))
                Spacer(minLength: 0)
            }
            .controlSize(.small)
            caution
        }
        .padding(.horizontal, 12)
        .padding(.vertical, 8)
    }

    /// 質問の欄と同じ注意の 1 行
    private var caution: some View {
        Text(L("Answers can be wrong. Press a time to check the line it comes from."))
            .font(.caption2)
            .foregroundStyle(.tertiary)
            .fixedSize(horizontal: false, vertical: true)
    }
}
