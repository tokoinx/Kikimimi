// 確認 (--selftest-ui-load) が、窓の中の部品を、字ではなく印で探すための目印。

import AppKit
import SwiftUI

/// 確認が、窓の中の部品を「字」ではなく「印」で探すための目印。
///
/// SwiftUI のボタンは、印だけの並べ方では NSButton の題が空になる。読み上げの名前 (.accessibilityLabel) と
/// 識別子 (.accessibilityIdentifier) も、アプリの中からは読めない (2026-12-14 に確かめた: 窓の中身から
/// accessibilityChildren をたどっても根の 1 つだけで、NSButton の accessibilityIdentifier も空のまま)。
/// そこで、部品の後ろに、同じ大きさの見えない NSView を置き、その識別子と枠で探す。
/// 画面の言語にも、字つき・印だけの並べ方にも、よらない。
///
/// 置くのは、確認の最中 (UILoadHooks.isActive) だけ。ふだんの起動では、何も足さない。
/// 使い方: 部品に `.selfTestMark("名前")` を付け、確認の側は `SelfTestMark.frame(of:in:)`・`SelfTestMark.button(_:in:)` で探す
@MainActor
enum SelfTestMark {
    /// 目印の NSView の識別子の頭 (ほかの識別子と混ざらないように)
    nonisolated static let prefix = "selftest-mark."

    /// 「訳す先」のメニュー (結果の画面の操作の列)
    nonisolated static let translationTargetMenu = "translation-target-menu"
    /// 「〇〇に翻訳」のボタン (結果の画面の操作の列)
    nonisolated static let translateButton = "translate-button"
    /// 結果の画面の操作の列の全体 (検索・チェック・ボタン)
    nonisolated static let transcriptControls = "transcript-controls"
    /// 結果の画面の見出しの行 (題と、数の見出し) の全体
    nonisolated static let transcriptHeader = "transcript-header"

    /// 目印の付いた部品の枠 (画面の座標)。見えている目印が無ければ nil
    static func frame(of id: String, in window: NSWindow) -> NSRect? {
        guard let content = window.contentView else { return nil }
        let wanted = NSUserInterfaceItemIdentifier(prefix + id)
        for view in SelfTestUI.descendants(of: content) where view.identifier == wanted && !view.isHiddenOrHasHiddenAncestor {
            let frame = SelfTestUI.screenFrame(of: view)
            if frame.width > 0, frame.height > 0 { return frame }
        }
        return nil
    }

    /// 目印の付いた部品の、本物のボタン (目印の枠の中に、そろえる時の枠の中心が在るボタン。いくつも在れば、枠がいちばん重なる物)
    static func button(_ id: String, in window: NSWindow) -> NSButton? {
        guard let mark = frame(of: id, in: window) else { return nil }
        let inside = SelfTestUI.buttons(in: window).filter { button in
            let frame = alignmentFrame(of: button)
            return mark.insetBy(dx: -1, dy: -1).contains(NSPoint(x: frame.midX, y: frame.midY))
        }
        return inside.max { overlap(alignmentFrame(of: $0), mark) < overlap(alignmentFrame(of: $1), mark) }
    }

    /// 部品の、そろえる時の枠 (alignment rect。画面の座標)。
    /// AppKit のボタンは、NSView の枠が、見えている縁より数 pt 広い。並べる時に使われるのは、この枠のほう
    static func alignmentFrame(of view: NSView) -> NSRect {
        guard let window = view.window else { return .zero }
        let rect = view.alignmentRect(forFrame: view.frame)
        guard let parent = view.superview else { return window.convertToScreen(rect) }
        return window.convertToScreen(parent.convert(rect, to: nil))
    }

    private static func overlap(_ a: NSRect, _ b: NSRect) -> CGFloat {
        let both = a.intersection(b)
        return both.isNull ? 0 : both.width * both.height
    }
}

/// 目印の NSView (見えない・押す操作を受けない)
private final class SelfTestMarkNSView: NSView {
    override func hitTest(_ point: NSPoint) -> NSView? {
        nil
    }
}

private struct SelfTestMarkView: NSViewRepresentable {
    let id: String

    func makeNSView(context: Context) -> NSView {
        let view = SelfTestMarkNSView()
        view.identifier = NSUserInterfaceItemIdentifier(SelfTestMark.prefix + id)
        return view
    }

    func updateNSView(_ view: NSView, context: Context) {
        view.identifier = NSUserInterfaceItemIdentifier(SelfTestMark.prefix + id)
    }
}

private struct SelfTestMarkModifier: ViewModifier {
    let id: String

    func body(content: Content) -> some View {
        // 確認の最中かどうかは、起動の時に決まり、途中で変わらない
        if UILoadHooks.isActive {
            content.background(SelfTestMarkView(id: id))
        } else {
            content
        }
    }
}

extension View {
    /// 確認が、この部品を印で探せるようにする (確認の最中だけ、後ろに見えない目印を置く)
    func selfTestMark(_ id: String) -> some View {
        modifier(SelfTestMarkModifier(id: id))
    }
}
