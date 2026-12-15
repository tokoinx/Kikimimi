import KikimimiCore
import SwiftUI

/// 設定の窓の骨組み: 左に項目の列、右に選んだ項目の中身。
/// タブ (TabView) にしないのは、項目が増えても、長い言語でも、名前が切れないようにするため。
/// NavigationSplitView にしないのは、設定のシーンで、余計なボタン (左の列を隠す) や題が出るため
struct SettingsView: View {
    @Environment(AppModel.self) private var model

    /// 窓の大きさ (固定)。いちばん高い項目 (メモリ) の 3 つの欄が、上下に少しスクロールするだけで見える高さ。
    /// 幅は、左の列 (210) と、中身の Form (説明の 1 行が読める幅) の合計
    static let windowSize = CGSize(width: 780, height: 640)
    /// 左の列の幅
    static let sidebarWidth: CGFloat = 210

    var body: some View {
        @Bindable var model = model
        HStack(spacing: 0) {
            SettingsSidebar()
                .frame(width: Self.sidebarWidth)
            Divider()
            SettingsDetail(tab: model.settingsTab)
                .frame(maxWidth: .infinity, maxHeight: .infinity)
        }
        .frame(width: Self.windowSize.width, height: Self.windowSize.height)
        // 画面の言語を変えた時の、開き直しの案内 (新しく選んだ言語の文で出す。
        // 設定の画面は言語を変えると作り直すので、出すかどうかは AppModel が持つ)
        .alert(L("The display language was changed"), isPresented: $model.showsLanguageChangedAlert) {
            // バンドルでない起動 (swift run など) では開き直せないので、ボタンを出さない
            if model.isBusy || !AppDelegate.canReopen {
                Button(L("OK")) {}
            } else {
                Button(L("Reopen now")) { AppDelegate.shared?.reopenApp() }
                Button(L("Later"), role: .cancel) {}
            }
        } message: {
            Text(model.isBusy ? L("The text on screen has already changed. Standard menu bar items (Edit, Window, and so on) change when you reopen Kikimimi. Reopen Kikimimi after the current work finishes.")
                 : L("The text on screen has already changed. Standard menu bar items (Edit, Window, and so on) change when you reopen Kikimimi."))
        }
    }
}

extension SettingsTab {
    /// 左の列に出す名前 (今の画面の言語)。「General」「Transcription」「Audit & translation」は、
    /// チャットの「設定を開く」の札と同じ鍵 (ChatSettingsPage.labelKey)
    var title: String {
        switch self {
        case .general: return L("General")
        case .transcription: return L("Transcription")
        case .llm: return L("Audit & translation")
        case .chat: return L("Chat")
        // 役目ごとに、モデルが毎回読む文 (システム・プロンプトに足す文) を書く所。AI のアプリで広く使われる呼び方
        case .memory: return L("Memory")
        // アプリが覚えた語と直し (学習した直し・覚えた訳・訳語)
        case .dictionary: return L("Dictionary")
        case .models: return L("Models")
        }
    }

    /// 確認が探す目印に使う名前 (場合の名前)
    var markName: String { String(describing: self) }

    /// 左の列の絵 (SF Symbols。macOS 14 に在る物)。
    /// 名前に "character" が付く絵は、macOS の言語の字 (日本語の Mac では「あ」) を描き、画面の言語に合わないので使わない
    var symbol: String {
        switch self {
        case .general: return "gearshape"
        case .transcription: return "waveform"
        case .llm: return "text.bubble"
        case .chat: return "bubble.left.and.bubble.right"
        case .memory: return "brain"
        case .dictionary: return "book.closed"
        case .models: return "shippingbox"
        }
    }
}

/// 左の項目の列。名前は 2 行まで折り返す (長い言語でも切らない)
struct SettingsSidebar: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        // List の選択は「選んでいない」(nil) も許す形なので、nil の時は今の項目のままにする
        let selection = Binding<SettingsTab?>(
            get: { model.settingsTab },
            set: { if let tab = $0 { model.settingsTab = tab } }
        )
        List(selection: selection) {
            ForEach(SettingsTab.allCases, id: \.self) { tab in
                Label {
                    SettingsSidebarName(text: tab.title)
                } icon: {
                    Image(systemName: tab.symbol)
                }
                .tag(tab)
            }
        }
        .listStyle(.sidebar)
        .selfTestMark("settings.sidebar")
    }
}

/// 左の列の項目の名前 (2 行まで)。確認の最中だけ、2 行に入り切らずに切れたかを覚える
/// (切れない時の高さと、切れる時の高さを比べる。見えない写しで測る)
struct SettingsSidebarName: View {
    let text: String

    var body: some View {
        Text(text)
            .lineLimit(2)
            .fixedSize(horizontal: false, vertical: true)
            .background {
                if UILoadHooks.isActive {
                    GeometryReader { shown in
                        Text(text)
                            .fixedSize(horizontal: false, vertical: true)
                            .frame(width: shown.size.width, alignment: .leading)
                            .hidden()
                            .background(GeometryReader { full in
                                Color.clear.onAppear {
                                    UILoadHooks.settingsSidebarName(text, clipped: full.size.height > shown.size.height + 1)
                                }
                                .onChange(of: full.size.height) { _, height in
                                    UILoadHooks.settingsSidebarName(text, clipped: height > shown.size.height + 1)
                                }
                                // 言語を変えても行の部品が使い回され、高さも変わらない時 (1 行のまま) は、上の 2 つが来ない事が在った
                                // (2026-12-15、ja の回)。名前ごとの task でも測る (出た時と、名前が変わった時に走る)
                                .task(id: text) {
                                    UILoadHooks.settingsSidebarName(text, clipped: full.size.height > shown.size.height + 1)
                                }
                            })
                    }
                }
            }
    }
}

/// 右の中身: 選んだ項目の画面 (どれも Form。高い物は、中でスクロールする)
struct SettingsDetail: View {
    let tab: SettingsTab

    var body: some View {
        Group {
            switch tab {
            case .general: GeneralSettingsForm()
            case .transcription: TranscriptionSettingsForm()
            case .llm: LLMSettingsForm()
            case .chat: ChatSettingsForm()
            case .memory: MemorySettingsForm()
            case .dictionary: DictionarySettingsForm()
            case .models: ModelsSettingsForm()
            }
        }
        // 確認が、どの項目の中身が出ているかを見る目印
        .selfTestMark("settings.pane." + tab.markName)
    }
}
