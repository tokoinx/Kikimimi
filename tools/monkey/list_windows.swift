// 画面に出ている窓の一覧 (持ち主・層・場所) を出す。読むだけ (窓の名前や中身は読まない)。
//
// 使い方: swift tools/monkey/list_windows.swift
//
// いつ使うか: 画面を操作するエージェントが、マウスを乗せると出る説明 (.help) を確かめる時。
// エージェントの画面写しには、許可していないアプリの窓が写らない。写っていない窓が、ききみみの窓の上に
// 重なっていると、その下のボタンにはマウスが届かず、説明が出ない (クリックは届くので、気づきにくい)。
// 2026-12-01 に、「監査」「残りを翻訳」の説明が出ないのを、アプリの不具合と見誤った
// (本当は、手前に浮く Claude の窓が、画面の右側を覆っていた)。
//
// 読み方: 上の行ほど手前。「ききみみ」より上の行の窓が、ききみみの窓と重なっている所では、説明は出ない。
// 場所は、画面の点 (左上が 0, 0)。エージェントの画面写しの座標とは、倍率が違う事が在る
// (例: 画面 1440 点・写し 1389 画素なら、写しの x = 点 ÷ 1.037)。
import CoreGraphics
import Foundation

let options: CGWindowListOption = [.optionOnScreenOnly, .excludeDesktopElements]
let list = (CGWindowListCopyWindowInfo(options, kCGNullWindowID) as? [[String: Any]]) ?? []
for window in list {
    let owner = window[kCGWindowOwnerName as String] as? String ?? "?"
    let layer = window[kCGWindowLayer as String] as? Int ?? -1
    // メニューバーや Dock などの、いつも在る物は出さない (層 20 より上)
    if layer > 20 { continue }
    let bounds = window[kCGWindowBounds as String] as? [String: Any] ?? [:]
    let x = bounds["X"] as? Double ?? 0
    let y = bounds["Y"] as? Double ?? 0
    let width = bounds["Width"] as? Double ?? 0
    let height = bounds["Height"] as? Double ?? 0
    print("\(owner)\tlayer \(layer)\tx \(Int(x)) y \(Int(y)) w \(Int(width)) h \(Int(height))")
}
