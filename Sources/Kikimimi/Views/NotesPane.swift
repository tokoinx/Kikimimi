import AppKit
import KikimimiCore
import SwiftUI

/// 結果の右のメモの欄。メモ (job.notes) を見るのは、この部品だけにする
/// (結果の画面や一覧が見ると、1 文字打つたびに、数千行の一覧まで作り直すことになる)。
/// 書いたものは、少し待ってから自動で保存する (AppModel が notes.md に書く)
struct NotesPane: View {
    @Bindable var job: Job

    var body: some View {
        VStack(alignment: .leading, spacing: 0) {
            HStack {
                Text(L("Notes"))
                    .font(.callout.weight(.semibold))
                    .foregroundStyle(.secondary)
                Spacer()
                if job.notesSaved {
                    Text(L("Saved"))
                        .font(.caption)
                        .foregroundStyle(.tertiary)
                }
            }
            .padding(.horizontal, 12)
            .padding(.vertical, 6)
            Divider()
            NotesEditor(job: job)
                .padding(6)
                .overlay(alignment: .topLeading) {
                    if !job.hasNotes {
                        // 押せない飾り (押すと、下の入力欄に届く)
                        Text(L("Write what you understood, phrases to remember, and so on. Right-click a line and choose “Quote in notes” to paste that sentence."))
                            .font(.body)
                            .foregroundStyle(.tertiary)
                            .padding(.horizontal, 11)
                            .padding(.vertical, 6)
                            .allowsHitTesting(false)
                    }
                }
        }
        .background(Color(nsColor: .textBackgroundColor))
    }
}

/// メモを書く欄の選び方。ふつうのメモは SwiftUI の TextEditor (変換・取り消し・自動の置き換えを、今までどおりにする)。
/// メモが大きい時だけ、軽い入力欄 (NotesTextView) にする。利用者への知らせは出さない (要らない知らせなので)
enum NotesEditorChoice {
    /// これより長いメモ (UTF-16 の数) は、軽い入力欄で出す。
    /// TextEditor は、作る時に全文を並べ (見えない所まで)、更新のたびに全文どうしを比べるので、大きいメモで遅い:
    /// 5 MB (改行なし) のメモで、結果を選ぶのに 4.2 秒、画面の言語を変えるのに 11〜18 秒 (CI では 20 秒を超えて止まった)。
    /// 軽い入力欄では、選ぶのに 2.3 秒、言語の変更に 2.6 秒。
    /// 境のすぐ下 (10 万字、改行なし) の TextEditor の値は、モンキーの測りの場面の行に出る (2026-12 に、この Mac で測った)
    static let lightEditorAbove = 100_000

    static func usesLightEditor(_ notes: String) -> Bool {
        notes.utf16.count > lightEditorAbove
    }

    /// 最後に出したメモの欄の、結果と選んだ道 (確認用に読む。true が軽い入力欄)
    @MainActor static var lastShown: (job: UUID, light: Bool)?
}

/// メモを書く欄。どちらの部品を使うかは、その結果のメモの欄を作った時に 1 度だけ決める
/// (書いている途中で境を超えても、部品を取り替えない = 入力の途中で欄が作り直されない)。
/// 別の結果を選んだ時と、言語を変えて窓が作り直された時に、決め直す
private struct NotesEditor: View {
    @Bindable var job: Job
    /// 決めた結果と道 (この部品は、別の結果を選んでも使い回されるので、結果の id と組で持つ)
    @State private var chosen: (job: UUID, light: Bool)?

    var body: some View {
        // まだ決めていない結果 (作った直後・別の結果に替わった直後) は、ここで決める。決めたら、onChange 等で覚える
        let light = chosen?.job == job.id ? chosen?.light ?? false : NotesEditorChoice.usesLightEditor(job.notes)
        Group {
            if light {
                NotesTextView(job: job)
            } else {
                TextEditor(text: $job.notes)
                    .font(.body)
            }
        }
        .onAppear { remember(light) }
        .onChange(of: job.id) { _, _ in remember(NotesEditorChoice.usesLightEditor(job.notes)) }
    }

    private func remember(_ light: Bool) {
        chosen = (job.id, light)
        NotesEditorChoice.lastShown = (job.id, light)
    }
}

/// 大きいメモのための、軽い入力欄 (NSTextView)。
/// 見えている所の近くだけを並べ (TextKit 1 の、続いていない並べ方)、
/// 外からメモが変わった時 (引用・版を戻す・読み込み) だけ、全文を入れ直す (変わったかは、メモを変えた回数で見る)
private struct NotesTextView: NSViewRepresentable {
    let job: Job

    func makeCoordinator() -> Coordinator { Coordinator(job: job) }

    func makeNSView(context: Context) -> NSScrollView {
        // TextKit 1 で作る (TextKit 2 は、段落ごとに全部を並べるので、改行のない長い文で遅い)
        let storage = NSTextStorage()
        let layout = NSLayoutManager()
        layout.allowsNonContiguousLayout = true
        storage.addLayoutManager(layout)
        let container = NSTextContainer(containerSize: NSSize(width: 300, height: CGFloat.greatestFiniteMagnitude))
        container.widthTracksTextView = true
        layout.addTextContainer(container)
        let textView = NSTextView(frame: NSRect(x: 0, y: 0, width: 300, height: 300), textContainer: container)
        textView.isRichText = false
        textView.importsGraphics = false
        textView.allowsUndo = true
        textView.isVerticallyResizable = true
        textView.isHorizontallyResizable = false
        textView.autoresizingMask = [.width]
        textView.maxSize = NSSize(width: CGFloat.greatestFiniteMagnitude, height: CGFloat.greatestFiniteMagnitude)
        textView.drawsBackground = false
        textView.font = NSFont.preferredFont(forTextStyle: .body)
        textView.textColor = .textColor
        textView.textContainerInset = NSSize(width: 0, height: 0)
        textView.string = job.notes
        // 文字を打つ位置を初めに置く (終わりのままだと、改行のない長い文を、終わりまで並べてしまう)
        textView.setSelectedRange(NSRange(location: 0, length: 0))
        textView.delegate = context.coordinator
        context.coordinator.shownRevision = job.notesRevision

        let scroll = NSScrollView()
        scroll.drawsBackground = false
        scroll.hasVerticalScroller = true
        scroll.hasHorizontalScroller = false
        scroll.autohidesScrollers = true
        scroll.documentView = textView
        return scroll
    }

    func updateNSView(_ scroll: NSScrollView, context: Context) {
        let coordinator = context.coordinator
        // 別の結果に替わった時は、回数が同じでも入れ直す
        if coordinator.job !== job {
            coordinator.job = job
            coordinator.shownRevision = -1
        }
        // メモを見ておく (外からメモが変わった時に、ここがまた呼ばれるように。文字列は写さない)
        let notes = job.notes
        guard job.notesRevision != coordinator.shownRevision,
              let textView = scroll.documentView as? NSTextView,
              !textView.hasMarkedText() else { return }
        let switched = coordinator.shownRevision == -1
        coordinator.shownRevision = job.notesRevision
        // 文字を打つ位置は、入れ直す前の所 (メモの長さに収める)。別の結果に替わった時は初め
        let keep = switched ? 0 : min(textView.selectedRange().location, (notes as NSString).length)
        textView.string = notes
        textView.setSelectedRange(NSRange(location: keep, length: 0))
        // 別の結果の「取り消し」を持ち越さない
        if switched { textView.undoManager?.removeAllActions() }
    }

    @MainActor
    final class Coordinator: NSObject, NSTextViewDelegate {
        var job: Job
        /// 欄に入っているメモの、変えた回数 (job.notesRevision と同じなら、入れ直さない)
        var shownRevision = -1

        init(job: Job) { self.job = job }

        func textDidChange(_ notification: Notification) {
            guard let textView = notification.object as? NSTextView else { return }
            job.notes = textView.string
            shownRevision = job.notesRevision
        }
    }
}

/// 結果の右の、メモの欄・要約の欄と、その左の区切り (つかんで左右に動かすと、欄の幅が変わる)。
/// 「メモ」と「要約」の両方が入の時は、1 つの右の欄の中で、上に要約・下にメモを縦に並べる (幅は notesWidth を共に使う)。
/// メモの欄の幅 (動かしている最中の幅と設定の notesWidth) を見るのは、この部品だけにする
/// (結果の画面が見ると、区切りを動かすたびに、結果の画面の body が動き、数千行の一覧の行を作り直すことになる)。
/// 区切りを動かしているあいだは、この部品の中の幅だけが変わる。設定には、離したときだけ書く
struct NotesSidebar: View {
    @Environment(AppModel.self) private var model
    let job: Job
    /// メモの欄と一覧を並べている欄の幅 (一覧を 360 pt より狭めないため)
    let space: NotesSpace
    /// 区切りを動かしている最中の幅 (nil なら動かしていない)
    @State private var dragWidth: Double?
    /// 区切りをつかんだときの幅
    @State private var dragStart: Double?

    /// 一覧に残す幅の最小 (結果の画面の一覧の欄の minWidth と同じ)
    static let listMinWidth = 360.0

    var body: some View {
        let width = dragWidth ?? fitted(model.notesWidth)
        HStack(spacing: 0) {
            NotesResizeHandle(isDragging: dragWidth != nil)
                .gesture(
                    // 区切りは動かしているあいだに動くので、動かした量はウインドウの中の位置で測る
                    DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { value in
                            let start = dragStart ?? width
                            if dragStart == nil { dragStart = start }
                            // 左へ動かすと、メモの欄が広がる
                            let new = fitted(start - Double(value.translation.width))
                            if new != dragWidth { dragWidth = new }
                        }
                        .onEnded { value in
                            let start = dragStart ?? width
                            let new = fitted(start - Double(value.translation.width))
                            if new != model.notesWidth { model.notesWidth = new }
                            dragStart = nil
                            dragWidth = nil
                        }
                )
            VStack(spacing: 0) {
                // 要約の中身を見るのは OutlinePane だけ、質問と答えを見るのは AskPane だけ、議事録を見るのは MinutesPane だけ、
                // メモの中身を見るのは NotesPane だけ。要約の所は、上の「要約 | 質問 | 議事録」で切り替える (選びは保存しない)
                if model.showOutline {
                    VStack(spacing: 0) {
                        Picker(L("Summary, questions or minutes"), selection: Bindable(model).sidePaneTab) {
                            Text(L("Summary")).tag(SidePaneTab.summary)
                            Text(L("Questions")).tag(SidePaneTab.questions)
                            Text(L("Minutes")).tag(SidePaneTab.minutes)
                        }
                        .pickerStyle(.segmented)
                        .labelsHidden()
                        .controlSize(.small)
                        .padding(.horizontal, 12)
                        .padding(.vertical, 6)
                        Divider()
                        switch model.sidePaneTab {
                        case .summary:
                            OutlinePane(job: job)
                        case .questions:
                            AskPane(job: job)
                        case .minutes:
                            MinutesPane(job: job)
                        }
                    }
                    .background(Color(nsColor: .textBackgroundColor))
                    .frame(maxHeight: .infinity)
                }
                if model.showOutline && model.showNotes {
                    Divider()
                }
                if model.showNotes {
                    NotesPane(job: job)
                        .frame(maxHeight: .infinity)
                }
            }
            .frame(width: CGFloat(width))
        }
        // minHeight: 0 = 中身 (要約・質問の答え) の高さを、外 (一覧と並べている列) へ求めない。求めると、要約と質問を
        // 切り替えるたびに、並べている列の高さが変わり、一覧の欄の高さも変わって、見えている行を全部描き直す
        // (2026-12-05、結果の画面の操作の列が 2 行になった窓で、「要約 | 質問」の切り替えで行の body が 20〜28 動いた)。
        // 入りきらない所は、欄の下で切る (欄の中の要約・答えは、それぞれの ScrollView で読める)
        .frame(minHeight: 0, maxHeight: .infinity, alignment: .top)
        .clipped()
        // 確認の最中だけ、右の欄の幅を覚える (状態にはしない)
        .onGeometryChange(for: CGFloat.self) { proxy in
            proxy.size.width
        } action: { width in
            if UILoadHooks.isActive { UILoadHooks.sidePaneWidth = Double(width) }
        }
        .onDisappear {
            if UILoadHooks.isActive { UILoadHooks.sidePaneWidth = 0 }
        }
    }

    /// 幅を、設定の範囲 (220〜520) と、一覧に 360 pt を残す幅に収める (並べている欄の幅がわからないうちは、設定の範囲だけ)
    private func fitted(_ width: Double) -> Double {
        let range = AppModel.notesWidthRange
        var upper = range.upperBound
        if space.width > 0 {
            upper = min(upper, space.width - Self.listMinWidth - NotesResizeHandle.width)
        }
        return max(range.lowerBound, min(width, upper))
    }
}

/// メモの欄と一覧を並べている欄の幅 (結果の画面が測って入れる)。見るのは NotesSidebar だけ
@MainActor
@Observable
final class NotesSpace {
    var width = 0.0
}

/// メモの欄の左の区切り。押せる幅は 7 pt、線は 1 pt。上に載せているあいだと動かしているあいだは、左右の矢印のカーソルにする
private struct NotesResizeHandle: View {
    static let width = 7.0
    /// 区切りを動かしている (外へ出ても、離すまでカーソルを戻さない)
    let isDragging: Bool
    @State private var hovering = false
    /// カーソルを push した (pop するまで)
    @State private var pushed = false

    var body: some View {
        Color.clear
            .frame(width: CGFloat(Self.width))
            .frame(maxHeight: .infinity)
            .overlay {
                Rectangle()
                    .fill(Color(nsColor: .separatorColor))
                    .frame(width: 1)
            }
            .contentShape(Rectangle())
            .onHover { inside in
                hovering = inside
                updateCursor()
            }
            .onChange(of: isDragging) { _, _ in
                updateCursor()
            }
            .onDisappear {
                if pushed {
                    NSCursor.pop()
                    pushed = false
                }
            }
    }

    private func updateCursor() {
        let wanted = hovering || isDragging
        if wanted && !pushed {
            NSCursor.resizeLeftRight.push()
            pushed = true
        } else if !wanted && pushed {
            NSCursor.pop()
            pushed = false
        }
    }
}
