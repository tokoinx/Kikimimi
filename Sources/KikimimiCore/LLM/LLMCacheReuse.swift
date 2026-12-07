import Foundation

/// 「前の回の覚え (KV) の、どこから使い回すか」の決め方 (状態を持たない。LlamaEngine が呼ぶ)。
/// トークンの並びと、写しておいた「部分の状態」の位置だけを見る。ここを誤ると、まちがった答えになるので、
/// 本物のモデルが無くても (CI でも) 試せるように、ここに置く
public enum LLMCacheReuse {
    /// 決めた事
    public enum Plan: Sendable, Equatable {
        /// 全部消して、初めから読む
        case startOver
        /// 頭の `count` 個を残し (後ろは消す)、続きから読む
        case keep(Int)
        /// 写し (位置 `count`) へ戻し、その後ろを消して、続きから読む
        case restore(count: Int)
    }

    /// 前の並び `previous` と今の並び `current` が、頭から同じ数。最後の 1 トークンは必ず読む (次の字の確率を得る為) ので、
    /// 全部同じでも、1 つ少なくする
    public static func commonPrefix(_ previous: [Int32], _ current: [Int32]) -> Int {
        var common = 0
        let n = min(previous.count, current.count)
        while common < n, previous[common] == current[common] { common += 1 }
        if common == current.count { common -= 1 }
        return max(0, common)
    }

    /// どこから使い回すか。
    /// - `checkpoints`: 写しておいた「部分の状態」の位置 (小さい順)
    /// - `usesCheckpoints`: KV の後ろだけを消せないモデル (再帰の状態を持つ・ハイブリッド・窓つきの注意) か
    public static func plan(previous: [Int32], current: [Int32], checkpoints: [Int], usesCheckpoints: Bool) -> Plan {
        let common = commonPrefix(previous, current)
        guard common > 0 else { return .startOver }
        // ふつうの注意だけのモデル: 後ろを消すだけ
        guard usesCheckpoints else { return .keep(common) }
        // 前の並びが丸ごと今の頭: 消す物が無いので、そのまま続きから
        if common == previous.count { return .keep(common) }
        // 同じ所より手前の、いちばん後ろの写しへ戻す。無ければ初めから
        guard let checkpoint = checkpoints.last(where: { $0 <= common }) else { return .startOver }
        return .restore(count: checkpoint)
    }

    /// 決めた事の後に残す写しの位置。初めから読む → 空。残す・戻す (位置 n) → n 以下だけ
    /// (n より後ろの写しは、捨てた並びの物。残すと、次の回に古い並びの写しへ戻して、まちがった答えになる)
    public static func checkpointsAfter(_ plan: Plan, checkpoints: [Int]) -> [Int] {
        switch plan {
        case .startOver: return []
        case .keep(let count), .restore(let count): return checkpoints.filter { $0 <= count }
        }
    }

    /// 写しを 1 つ足した後の位置の並び。今の位置以上の古い写しは捨て、上限を超えたら、いちばん手前
    /// (指示の文の終わり。履歴が削られても使える) は残して、その次から捨てる
    public static func checkpointsAfterSaving(_ counts: [Int], newCount: Int, limit: Int) -> [Int] {
        var result = counts.filter { $0 < newCount }
        result.append(newCount)
        while result.count > max(1, limit) { result.remove(at: 1) }
        return result
    }
}
