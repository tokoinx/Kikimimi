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
            // ボタンの文は切らない。横 1 段に入らない言語 (ドイツ語など) では、縦に並べる (右寄せ。上から、横の時の左から右と同じ順)
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 10) {
                    Spacer(minLength: 0)
                    buttons
                }
                VStack(alignment: .trailing, spacing: 8) {
                    buttons
                }
                .frame(maxWidth: .infinity, alignment: .trailing)
            }
            .fixedSize(horizontal: false, vertical: true)
        }
        .padding(22)
        .frame(width: 600)
        // 選ぶまで閉じない (Esc でも閉じない)
        .interactiveDismissDisabled()
    }

    /// 窓のボタン: いちばん前に「ききみみを終了」(⌘Q もここに届く)、その後ろに選びのボタン (prompt.choices の順)。
    /// 既定のボタン (Return) は、結果が分かる時は「とっておいて、読み込む」、分からない時は「読み込む」
    @ViewBuilder private var buttons: some View {
        // シートが出ている間は、メニューの「終了」が断られるので、⌘Q をこのボタンで受ける
        Button(Self.quitTitle) { quitWithoutChoosing() }
            .keyboardShortcut("q", modifiers: .command)
            .fixedSize()
        Button(Self.title(of: .skip)) { openWithoutLoading() }
            .fixedSize()
        if prompt.knowsResult {
            Button(Self.title(of: .load)) { loadSaved() }
                .fixedSize()
            Button(Self.title(of: .setAside)) { setAsideAndLoad() }
                .keyboardShortcut(.defaultAction)
                .fixedSize()
        } else {
            Button(Self.title(of: .load)) { loadSaved() }
                .keyboardShortcut(.defaultAction)
                .fixedSize()
        }
    }

    /// 選びのボタンの題 (確認用の起動が、本物のボタンを題で探すのにも使う)
    static func title(of choice: SafeLaunchChoice) -> String {
        switch choice {
        case .skip: return L("Open without loading")
        case .load: return L("Load saved results")
        case .setAside: return L("Set that result aside and load")
        }
    }

    /// 「ききみみを終了」の題 (確認用の起動が、本物のボタンを題で探すのにも使う)
    static var quitTitle: String { L("Quit Kikimimi") }

    private func quitWithoutChoosing() {
        model.quitFromSafeLaunch()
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
