import KikimimiCore
import SwiftUI

/// 前の起動が、保存した結果の読み込みの途中で終わった時の窓 (AppModel+SafeLaunch)。
/// メインの窓の上に出し、利用者が選ぶまで、保存した結果を読み込まない。
/// 既定のボタン (Return): 読んでいる途中だった結果が分かる時は「その結果をとっておいて、読み込む」、分からない時は「保存した結果を読み込む」
struct SafeLaunchSheet: View {
    @Environment(AppModel.self) private var model
    let prompt: SafeLaunchPrompt

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(alignment: .top, spacing: 14) {
                Image(systemName: "exclamationmark.triangle.fill")
                    .font(.system(size: 34))
                    .foregroundStyle(.yellow)
                VStack(alignment: .leading, spacing: 8) {
                    Text(L("Kikimimi did not finish starting last time"))
                        .font(.headline)
                        .fixedSize(horizontal: false, vertical: true)
                    if prompt.knowsResult {
                        Text(L("Kikimimi stopped while reading one saved result. You can set that result aside and load the rest. Its file is kept in its folder as “document.unreadable-…”."))
                            .fixedSize(horizontal: false, vertical: true)
                    } else {
                        Text(L("Your saved results have not been loaded yet. If one of them is the cause, you can open Kikimimi without loading them and look at the files in Finder."))
                            .fixedSize(horizontal: false, vertical: true)
                    }
                }
            }
            HStack(spacing: 10) {
                Spacer(minLength: 0)
                Button(L("Open without loading")) { openWithoutLoading() }
                if prompt.knowsResult {
                    Button(L("Load saved results")) { loadSaved() }
                    Button(L("Set that result aside and load")) { setAsideAndLoad() }
                        .keyboardShortcut(.defaultAction)
                } else {
                    Button(L("Load saved results")) { loadSaved() }
                        .keyboardShortcut(.defaultAction)
                }
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(22)
        .frame(width: 600)
        // 選ぶまで閉じない (Esc でも閉じない)
        .interactiveDismissDisabled()
    }

    private func openWithoutLoading() {
        model.chooseSafeLaunch(.skip)
    }

    private func loadSaved() {
        model.chooseSafeLaunch(.load)
    }

    private func setAsideAndLoad() {
        model.chooseSafeLaunch(.setAside)
    }
}
