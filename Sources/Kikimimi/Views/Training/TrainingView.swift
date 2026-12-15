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
        // 開いた時に、置き場から一覧を読み直す (ほかの道で版や結果が増えた時のため)
        .onAppear { model.training.reload() }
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

/// 項目「テスト」(1 回目は、何が出来るようになるかの 1 文だけ。走らせる所は後の段)
struct TrainingTestPane: View {
    var body: some View {
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Test"))
                        .font(.title3.weight(.semibold))
                    Text(L("Here you will be able to test the model on fixed questions and compare the result with the last test."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(5)
                        .selfTestMark("training.test.intro")
                }
            }
        }
        .formStyle(.grouped)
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
