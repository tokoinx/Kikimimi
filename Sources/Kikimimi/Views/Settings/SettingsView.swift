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
    /// 左の列に出す名前 (今の画面の言語)。チャットの「設定を開く」の札と、チャットの指示の文に渡す名前と
    /// 同じ所 (ChatSettingsPage.labelKey) から引く。名前の鍵は 1 か所だけに置く
    /// (一般・文字起こし・監査・翻訳・チャット・メモリ = 役目ごとにモデルが毎回読む文を書く所・
    /// 辞書 = アプリが覚えた語と直し・モデル)
    var title: String { page.label }

    /// この項目に当たる、コアの項目 (チャットの開く先と、名前の鍵の元)
    var page: ChatSettingsPage {
        switch self {
        case .general: return .general
        case .transcription: return .transcription
        case .llm: return .llm
        case .chat: return .chat
        case .memory: return .memory
        case .dictionary: return .dictionary
        case .models: return .models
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
