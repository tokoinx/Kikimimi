import AppKit
import KikimimiCore
import SwiftUI

/// 結果の検索の欄の横のメニュー (印だけ): すべて置き換える・元に戻す・ハイライトした行だけを出す。
/// 操作の列の一部 (一覧の外)。元に戻せるかは、ここで結果と記録を比べる (操作の列は、結果が変わるたびに描き直される)
struct EditToolsMenu: View {
    @Environment(AppModel.self) private var model
    let job: Job

    var body: some View {
        @Bindable var model = model
        Menu {
            Button(L("Replace all…")) { model.requestReplace(in: job) }
                .disabled(!model.canReplace(job))
            Button(L("Undo the last replace")) { model.undoReplace(in: job) }
                .disabled(!model.canUndoReplace(job))
            Divider()
            Button(L("Separate speakers…")) {
                model.refreshDiarizerInstalled()
                model.speakersSheetJobID = job.id
            }
            .disabled(job.status != .done)
            Divider()
            Toggle(L("Show only highlighted lines"), isOn: $model.showMarkedOnly)
        } label: {
            Image(systemName: "ellipsis.circle")
                .accessibilityLabel(Text(L("Edit tools")))
        }
        .menuStyle(.borderlessButton)
        .menuIndicator(.hidden)
        .frame(width: ControlsMetrics.searchMenu)
        .fixedSize()
        .help(L("Replace all, and show only highlighted lines"))
    }
}

extension LineMark.Color {
    /// 画面の色 (行の帯・メニューの丸)
    var nsColor: NSColor {
        switch self {
        case .yellow: return .systemYellow
        case .green: return .systemGreen
        case .blue: return .systemBlue
        case .pink: return .systemPink
        }
    }

    var swiftUIColor: Color { Color(nsColor: nsColor) }
}

/// メニューに出す色の丸。メニューの印は、ふつうは 1 色 (テンプレート) で描かれるので、色の付いた絵にして渡す
@MainActor
enum MarkDot {
    private static var cache: [LineMark.Color: NSImage] = [:]

    static func image(_ color: LineMark.Color) -> NSImage {
        if let image = cache[color] { return image }
        let image = NSImage(size: NSSize(width: 12, height: 12), flipped: false) { rect in
            color.nsColor.setFill()
            NSBezierPath(ovalIn: rect.insetBy(dx: 1, dy: 1)).fill()
            return true
        }
        image.isTemplate = false
        cache[color] = image
        return image
    }
}
