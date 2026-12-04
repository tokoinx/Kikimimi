import AppKit
import KikimimiCore
import SwiftUI

/// 話者分離の画面 (道具のメニューの「話者を分ける…」)。説明・モデルの状態・話者の数・「始める」。
/// 話者が在る時は、話者の一覧 (色の点・名前の欄・行の数・「…にまとめる」)・「話者の数を変える」・「話者の印を全部消す」も出す。
/// この画面は一覧の外のシートなので、結果 (job.transcript) を読んでよい
struct SpeakersSheet: View {
    @Environment(AppModel.self) private var model
    let job: Job
    /// 話者の数 (0 = 自動)
    @State private var count = 0

    var body: some View {
        let summary = model.speakerSummary(job)
        let running = model.isSeparatingSpeakers(job)
        let blocked = model.speakersBlockedReason(job)
        VStack(alignment: .leading, spacing: 14) {
            Text(L("Separate Speakers"))
                .font(.headline)
            Text(L("Finds who spoke when, on this Mac. It can make mistakes, and it is weak where people talk over each other."))
                .font(.callout)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
            modelRow
            if !summary.isEmpty {
                Divider()
                speakerList(summary, running: running)
            }
            Divider()
            HStack(spacing: 8) {
                Text(L("Number of speakers"))
                Picker(L("Number of speakers"), selection: $count) {
                    Text(L("Automatic")).tag(0)
                    ForEach(2...8, id: \.self) { n in
                        Text(String(n)).tag(n)
                    }
                }
                .labelsHidden()
                .frame(width: 120)
                Spacer()
            }
            if !summary.isEmpty {
                Text(L("Changing the number of speakers sorts the lines again. Speakers you changed by hand are lost."))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            if running {
                progressRow
            } else if let blocked {
                Text(blocked)
                    .font(.callout)
                    .foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            } else if let note = job.postNote {
                Text(note)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                if !summary.isEmpty {
                    Button(L("Remove all speaker marks"), role: .destructive) { model.clearSpeakers(in: job) }
                        .disabled(running)
                }
                Spacer()
                Button(L("Close")) { model.speakersSheetJobID = nil }
                    .keyboardShortcut(.cancelAction)
                if summary.isEmpty {
                    Button(L("Start")) { start() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(running || blocked != nil)
                } else {
                    Button(L("Change the number of speakers")) { changeCount() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(running || !model.canEditSpeakers(job))
                }
            }
        }
        .padding(20)
        .frame(width: 460)
    }

    /// 「始める」: 選んだ数 (0 = 自動) で話者を分ける
    private func start() {
        model.separateSpeakers(job, count: count == 0 ? nil : count)
    }

    /// 「話者の数を変える」: 残した結果から分け直す (無ければ、作業役を走らせ直す)
    private func changeCount() {
        model.changeSpeakerCount(job, count: count == 0 ? nil : count)
    }

    /// モデルの状態 (入っている・取得中・取得のボタン) と、使用条件の 1 行
    private var modelRow: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                if let fraction = model.diarizerDownload {
                    ProgressView(value: fraction)
                        .frame(width: 160)
                    Text(L("Downloading the models…"))
                        .font(.callout)
                    Spacer()
                    Button(L("Stop")) { model.cancelDiarizerDownload() }
                } else if model.isDiarizerInstalled {
                    Label(L("The models are installed."), systemImage: "checkmark.circle")
                        .font(.callout)
                        .foregroundStyle(.secondary)
                    Spacer()
                } else {
                    Text(L("The speaker separation models are not installed."))
                        .font(.callout)
                    Spacer()
                    Button(L("Download (about %d MB)", DiarizerModelSpec.approximateMegabytes)) { model.downloadDiarizer() }
                }
            }
            Text(DiarizerModelSpec.licenseLine)
                .font(.caption2)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
        }
    }

    /// 動いている時の進みと「中止」
    private var progressRow: some View {
        HStack(spacing: 8) {
            if case .running(.speakers, let message, let progress) = job.postState {
                if let progress {
                    ProgressView(value: progress).frame(width: 160)
                } else {
                    ProgressView().controlSize(.small)
                }
                Text(message).font(.callout)
            } else {
                ProgressView().controlSize(.small)
                Text(L("Waiting to separate speakers…")).font(.callout)
            }
            Spacer()
            Button(L("Stop")) { model.cancelPost(job) }
        }
    }

    /// 話者の一覧
    private func speakerList(_ summary: [SpeakerSummary], running: Bool) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            ForEach(summary) { speaker in
                HStack(spacing: 8) {
                    Circle()
                        .fill(SpeakerPalette.color(speaker.number))
                        .frame(width: 10, height: 10)
                    SpeakerNameField(job: job, number: speaker.number, name: speaker.name)
                        .frame(width: 200)
                        .disabled(running)
                    Text(LPlural(speaker.lines, one: "%d line", other: "%d lines"))
                        .font(.callout)
                        .monospacedDigit()
                        .foregroundStyle(.secondary)
                        .frame(width: 80, alignment: .leading)
                    Spacer()
                    if summary.count > 1 {
                        Menu(L("Merge into…")) {
                            ForEach(summary.filter { $0.number != speaker.number }) { other in
                                Button(other.name) { model.mergeSpeaker(speaker.number, into: other.number, in: job) }
                            }
                        }
                        .fixedSize()
                        .disabled(running)
                    }
                }
            }
        }
    }
}

/// 話者の名前の欄 (Return か、欄を離れた時に入れる。空にすると既定の名前)
private struct SpeakerNameField: View {
    @Environment(AppModel.self) private var model
    let job: Job
    let number: Int
    let name: String
    @State private var text = ""
    @FocusState private var focused: Bool

    var body: some View {
        TextField(L("Name"), text: $text)
            .labelsHidden()
            .textFieldStyle(.roundedBorder)
            .focused($focused)
            .onAppear { text = name }
            .onChange(of: name) { _, new in if !focused { text = new } }
            .onSubmit(commit)
            .onChange(of: focused) { _, now in if !now { commit() } }
    }

    private func commit() {
        if text != name { model.renameSpeaker(number, to: text, in: job) }
    }
}

/// 話者の色 (決まった 8 色を、番号で回す。アプリの強調色の青は使わない)
enum SpeakerPalette {
    static let colors: [NSColor] = [.systemOrange, .systemGreen, .systemPurple, .systemPink,
                                    .systemTeal, .systemBrown, .systemRed, .systemIndigo]

    static func color(_ number: Int) -> Color {
        Color(nsColor: colors[SpeakerMark.colorIndex(number) % colors.count])
    }

    /// メニューに出す色の丸 (メニューの印は 1 色で描かれるので、色の付いた絵にして渡す)
    @MainActor static func dot(_ number: Int) -> NSImage {
        let index = SpeakerMark.colorIndex(number) % colors.count
        if let image = dots[index] { return image }
        let color = colors[index]
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            color.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
        image.isTemplate = false
        dots[index] = image
        return image
    }

    @MainActor private static var dots: [Int: NSImage] = [:]
}

/// 行の話者の名前の列 (時刻の列の次。小さい色つきの文字)。話者の在る結果では、どの行も同じ幅の列を取り
/// (話者の無い行は、同じ幅の空き)、行をまたいで文の頭が揃う。話者の無い結果では、何も出さない (列を作らない)
struct SpeakerLabel: View {
    let tag: SpeakerTag?
    /// 列に出しうる名前の全部 (どの行も同じ物。`TranscriptListItem.speakerColumn`)
    let column: [String]?

    var body: some View {
        if let column {
            // 幅は、出しうる名前を見えない字で重ねて決める (一番広い名前の幅。行は自分を測らない)。
            // その上に、この行の名前を左に寄せて出す
            ZStack(alignment: .leading) {
                ForEach(column, id: \.self) { name in
                    Text(name).hidden()
                }
                if let tag {
                    Text(SpeakerMark.shortName(tag.name))
                        .foregroundStyle(SpeakerPalette.color(tag.number))
                        .help(tag.name)
                }
            }
            .font(.caption.weight(.semibold))
            .lineLimit(1)
            .fixedSize()
        }
    }
}

/// 行の右クリックの「話者」のメニュー。結果を読むのは、このメニューを作る時だけ (行の body は読まない)
struct SpeakerMenu: View {
    @Environment(AppModel.self) private var model
    let job: Job
    let ids: [UUID]
    let current: Int?

    var body: some View {
        Menu(L("Speaker")) {
            ForEach(model.speakerSummary(job)) { speaker in
                Button {
                    model.setSpeaker(speaker.number, segments: ids, in: job)
                } label: {
                    Label {
                        Text(speaker.number == current ? L("%@ (current)", speaker.name) : speaker.name)
                    } icon: {
                        Image(nsImage: SpeakerPalette.dot(speaker.number))
                    }
                }
            }
            Divider()
            Button(L("New speaker")) { model.setNewSpeaker(segments: ids, in: job) }
            if current != nil {
                Button(L("No speaker")) { model.setSpeaker(nil, segments: ids, in: job) }
                if let current {
                    Button(L("Rename speaker…")) {
                        model.nameRequest = NameRequest(kind: .speaker(current), jobID: job.id)
                    }
                }
            }
        }
        .disabled(!model.canEditSpeakers(job))
    }
}
