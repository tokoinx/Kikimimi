import KikimimiCore
import SwiftUI

/// クリックで出る解説の「?」のボタン。押すと、題と文を小さな窓 (popover) に出す。
/// 長い説明 (常に出すと画面が読みにくくなる物) を、ここへ入れる。文の段落は空の行 ("\n\n") で分ける。
/// 確認の最中だけ、開け閉めの口と、描いた文を UILoadHooks に入れる (題で区別する)
struct ExplainButton: View {
    let title: String
    let text: String
    @State private var showing = false

    var body: some View {
        Button {
            showing.toggle()
        } label: {
            Image(systemName: "questionmark.circle")
        }
        .buttonStyle(.borderless)
        .help(L("Show the explanation"))
        .accessibilityLabel(Text(L("Show the explanation")))
        .popover(isPresented: $showing, arrowEdge: .trailing) {
            ExplainPopover(title: title, text: text)
        }
        .onAppear {
            if UILoadHooks.isActive {
                let binding = $showing
                UILoadHooks.setExplainShown[title] = { binding.wrappedValue = $0 }
            }
        }
        .onDisappear {
            if UILoadHooks.isActive { UILoadHooks.setExplainShown[title] = nil }
        }
    }
}

/// 解説の小さな窓の中身 (幅 340。高い時は中でスクロール)
struct ExplainPopover: View {
    let title: String
    let text: String
    /// 中身がこれより高い時は、スクロールにする (pt)
    static let maxHeight: CGFloat = 420
    static let width: CGFloat = 340

    var body: some View {
        if UILoadHooks.isActive { UILoadHooks.explainSeen[title] = text }
        return ViewThatFits(in: .vertical) {
            content
            ScrollView { content }
                .frame(height: Self.maxHeight)
        }
        .frame(width: Self.width)
    }

    private var content: some View {
        VStack(alignment: .leading, spacing: 8) {
            Text(title)
                .font(.callout.weight(.semibold))
                .fixedSize(horizontal: false, vertical: true)
            ForEach(Array(Self.paragraphs(text).enumerated()), id: \.offset) { _, paragraph in
                Text(paragraph)
                    .font(.callout)
                    .fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(14)
        .frame(width: Self.width, alignment: .leading)
    }

    /// 空の行で分けた段落 (空の段落は除く)
    static func paragraphs(_ text: String) -> [String] {
        text.components(separatedBy: "\n\n").map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.filter { !$0.isEmpty }
    }
}

/// 区切りの見出しと、その横の「?」(説明が在る時だけ)
struct SettingsSectionHeader: View {
    let title: String
    var explanation: String?

    var body: some View {
        HStack(spacing: 6) {
            Text(title)
            if let explanation {
                ExplainButton(title: title, text: explanation)
            }
        }
    }
}

/// 部品と、その右の「?」を 1 行に並べる (部品の説明が長い時)
struct ExplainedRow<Content: View>: View {
    let title: String
    let explanation: String
    @ViewBuilder let content: Content

    var body: some View {
        HStack(alignment: .center, spacing: 8) {
            content
            ExplainButton(title: title, text: explanation)
        }
    }
}

/// 設定の窓の中で、ほかの項目へ跳ぶ行 (リンクの形のボタン)
struct SettingsJumpButton: View {
    @Environment(AppModel.self) private var model
    let title: String
    let tab: SettingsTab

    var body: some View {
        Button(title) { model.settingsTab = tab }
            .buttonStyle(.link)
    }
}
