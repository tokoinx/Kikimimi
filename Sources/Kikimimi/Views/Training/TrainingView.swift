import AppKit
import KikimimiCore
import SwiftUI

/// 窓「育成」(1 つだけ)
enum TrainingWindow {
    static let id = "training"

    /// SwiftUI は、Window(id:) の窓に、id で始まる名前を付ける
    @MainActor
    static func all() -> [NSWindow] {
        NSApplication.shared.windows.filter { $0.identifier?.rawValue.hasPrefix(id) == true }
    }
}

/// 窓「育成」の左の列の項目
enum TrainingSection: String, CaseIterable {
    case overview
    case test
    case history

    /// 左の列に出す名前 (今の画面の言語)
    var title: String {
        switch self {
        case .overview: return L("Overview")
        case .test: return L("Test")
        case .history: return L("History")
        }
    }

    /// 左の列の絵 (SF Symbols。macOS 14 に在る物。名前に "character" が付く絵は、言語で字が変わるので使わない)
    var symbol: String {
        switch self {
        case .overview: return "square.stack.3d.up"
        case .test: return "checklist"
        case .history: return "clock.arrow.circlepath"
        }
    }

    /// 確認が探す目印に使う名前
    var markName: String { rawValue }
}

/// 窓「育成」の骨組み: 左に項目の列、右に選んだ項目の中身 (設定の窓と同じ作り・同じ大きさ)
struct TrainingView: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 0) {
            TrainingSidebar()
                .frame(width: SettingsView.sidebarWidth)
            Divider()
            TrainingDetail(section: model.training.section)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: SettingsView.windowSize.width, height: SettingsView.windowSize.height)
        // 窓の題を、画面の言語に合わせる。Window(L("Training")) の題は、窓を作った時の言語のまま変わらない
        // (12-15 の確認の、ドイツ語などの絵で「育成」のまま)。言語を読んで、変わった時に作り直させる
        .navigationTitle(Self.title(model.uiLanguage))
        // 中身を題の帯の下まで伸ばさない。Window の窓は、中身が題の帯の下まで伸びる形 (fullSizeContentView) で、
        // 下へスクロールすると、中身の字が題の字の後ろを通って重なり、読めなかった
        // (.toolbarBackground(.visible, for: .windowToolbar) では、道具の帯が無いので変わらなかった)
        .background(TrainingTitlebarFix())
        // 開いた時に、置き場から一覧を読み直す (ほかの道で版や結果が増えた時のため)
        .onAppear { model.training.reload() }
        // 紙 (保存・戻す確かめ・名前) は、窓の根に 1 つだけ置き、出す物は AppModel.training.sheet で決める
        // (チャットの窓・結果の画面の紙と同じ形。項目の中の @State で出す形では、確認の時に紙が出なかった)
        .sheet(isPresented: Binding(
            get: { model.training.sheet != nil },
            set: { if !$0 { model.training.sheet = nil } }
        )) {
            if let shown = model.training.sheet {
                TrainingSheetContent(shown: shown)
                    .environment(model)
                    .id(model.uiLanguage)
            }
        }
    }
}

extension TrainingView {
    /// 窓の題 (language は、変わった時に題を作り直させるために受け取る。文は L が今の言語で出す)
    static func title(_ language: UILanguage) -> String {
        _ = language
        return L("Training")
    }
}

/// 窓「育成」の紙の中身
struct TrainingSheetContent: View {
    @Environment(AppModel.self) private var model
    let shown: TrainingSheet

    var body: some View {
        Group {
            switch shown {
            case .save:
                TrainingSaveSheet { model.training.sheet = nil }
            case .restore(let proposal):
                TrainingRestoreConfirm(proposal: proposal) { model.training.sheet = nil }
            case .rename(let info):
                TrainingRenameSheet(info: info) { model.training.sheet = nil }
            }
        }
        // 確認の最中だけ、出ている紙の名前を覚える
        .onAppear { if UILoadHooks.isActive { UILoadHooks.trainingSheetShown = shown.id } }
        .onDisappear { if UILoadHooks.isActive { UILoadHooks.trainingSheetShown = nil } }
    }
}

/// 左の項目の列 (名前は 2 行まで。設定の窓の左の列と同じ部品)
struct TrainingSidebar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        let selection = Binding<TrainingSection?>(
            get: { model.training.section },
            set: { if let section = $0 { model.training.section = section } }
        )
        List(selection: selection) {
            ForEach(TrainingSection.allCases, id: \.self) { section in
                Label {
                    SettingsSidebarName(text: section.title)
                } icon: {
                    Image(systemName: section.symbol)
                }
                .tag(section)
            }
        }
        .listStyle(.sidebar)
        .selfTestMark("training.sidebar")
    }
}

/// 右の中身: 選んだ項目の画面
struct TrainingDetail: View {
    let section: TrainingSection

    var body: some View {
        Group {
            switch section {
            case .overview: TrainingOverviewPane()
            case .test: TrainingTestPane()
            case .history: TrainingHistoryPane()
            }
        }
        .selfTestMark("training.pane." + section.markName)
    }
}

/// 窓「育成」の中で、設定の窓の項目へ跳ぶ行 (リンクの形のボタン)。設定の窓を開き、その項目を選ぶ
struct TrainingSettingsJump: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openSettings) private var openSettings
    let title: String
    let tab: SettingsTab
    /// 確認が探す目印の名前 (行ごと)
    let mark: String

    var body: some View {
        Button(title) {
            model.settingsTab = tab
            openSettings()
        }
        .buttonStyle(.link)
        .fixedSize()
        .selfTestMark("training.jump." + mark)
    }
}

/// メニューの「育成」(窓「育成」を開く。ショートカットは付けない)
struct TrainingWindowButton: View {
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Button(L("Training")) { openWindow(id: TrainingWindow.id) }
    }
}

/// 設定の「メモリ」「辞書」の、青い字の行「テストで確かめる…」: 窓「育成」の「テスト」を開く
struct TrainingTestLink: View {
    @Environment(AppModel.self) private var model
    @Environment(\.openWindow) private var openWindow
    /// 確認が探す目印の名前 (置いた項目ごと)
    let mark: String

    var body: some View {
        Button(L("Check with a test…")) {
            model.training.section = .test
            openWindow(id: TrainingWindow.id)
        }
        .buttonStyle(.link)
        .fixedSize()
        .selfTestMark("settings.toTraining." + mark)
    }
}

/// 窓「育成」の題の帯を、中身と重ならない形にする (窓の styleMask から fullSizeContentView を外す)
struct TrainingTitlebarFix: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { FixView() }
    func updateNSView(_ nsView: NSView, context: Context) {}

    final class FixView: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            guard let window, window.styleMask.contains(.fullSizeContentView) else { return }
            window.styleMask.remove(.fullSizeContentView)
            window.titlebarAppearsTransparent = false
        }
    }
}
