import Foundation

/// 話者の数を指定した時に、話者分離の区切りを、声の特徴 (embedding) で分け直す。
/// 作業役は走らせない (`speakers.json` に残した特徴から、アプリの側で分ける)
public enum SpeakerClustering {
    /// これより短い区切りは、中心の計算に入れない (声の特徴が当てにならない)。後で、いちばん近い話者に付ける
    public static let minSpanForCenter = 0.5
    /// 細かく分ける区切りの数の上限。これより多い時は、長い順にこの数だけを分け、残りはいちばん近い話者に付ける
    /// (平均連結は、数の 3 乗の時間がかかるため)
    public static let maxClusteredSpans = 600
    /// 話者の数に数える組の、話す時間の下限 (均等に分けた時の割合)
    public static let smallShare = 0.2

    /// spans を count 人に分けた、区切りごとの話者の番号 (spans と同じ順。番号は、時間の順に初めて出た順に 0 から)。
    /// 分け方: 声の特徴のコサイン距離の、長さで重みを付けた平均連結の階層クラスタリング。
    /// 特徴の使える区切りが count より少ない時は、その数の話者になる (無理に分けない)。
    /// 特徴の使える区切りが 1 つも無い時は、作業役の番号のまま (count 未満に詰める)
    public static func cluster(_ spans: [DiarizationOutput.Span], count: Int) -> [Int] {
        guard !spans.isEmpty else { return [] }
        let wanted = max(1, min(count, SpeakerMark.maxSpeakers))
        // 特徴の長さは、いちばん多い長さに揃える (違う長さの特徴は使わない)
        var lengths: [Int: Int] = [:]
        for span in spans where !span.embedding.isEmpty { lengths[span.embedding.count, default: 0] += 1 }
        guard let dimension = lengths.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key })?.key else {
            return renumbered(spans.map(\.speaker), spans: spans).map { min($0, wanted - 1) }
        }
        let vectors: [[Float]?] = spans.map { span in
            span.embedding.count == dimension ? normalized(span.embedding) : nil
        }
        // 中心の計算に入れる区切り (長さ 0.5 秒以上で、特徴が使える)。多すぎる時は、長い順に上限まで
        var core = spans.indices.filter { vectors[$0] != nil && spans[$0].duration >= minSpanForCenter }
        if core.isEmpty { core = spans.indices.filter { vectors[$0] != nil } }
        if core.count > maxClusteredSpans {
            core = Array(core.sorted { spans[$0].duration != spans[$1].duration ? spans[$0].duration > spans[$1].duration : $0 < $1 }
                .prefix(maxClusteredSpans)).sorted()
        }
        let coreWeights = core.map { max(spans[$0].duration, 0.01) }
        // 小さな組 (話す時間が、均等に分けた時の 2 割に満たない組) は、話者の数に数えない。
        // 外れた 1 つの区切りが 1 人分を取り、本当の 2 人が 1 人にまとまるのを防ぐ (本物の 3 人の音声で起きた)
        let minWeight = smallShare * coreWeights.reduce(0, +) / Double(wanted)
        let groups = averageLinkage(core.map { vectors[$0]! }, weights: coreWeights, count: wanted, minWeight: minWeight)
        // 話者ごとの中心 (長さで重みを付けた平均)
        var centers: [[Float]] = []
        for group in groups {
            var sum = [Float](repeating: 0, count: dimension)
            for member in group {
                let w = Float(max(spans[core[member]].duration, 0.01))
                let v = vectors[core[member]]!
                for d in 0..<dimension { sum[d] += v[d] * w }
            }
            centers.append(normalized(sum))
        }
        var labels = [Int](repeating: -1, count: spans.count)
        for (g, group) in groups.enumerated() {
            for member in group { labels[core[member]] = g }
        }
        // 残りの区切り: 特徴が在れば、いちばん近い中心。無ければ、作業役で同じ番号だった区切りの多い方、それも無ければ時間の近い区切り
        for i in spans.indices where labels[i] < 0 {
            if let v = vectors[i] {
                labels[i] = nearestCenter(v, centers)
            }
        }
        var bySpeaker: [Int: [Int: Double]] = [:]
        for i in spans.indices where labels[i] >= 0 {
            bySpeaker[spans[i].speaker, default: [:]][labels[i], default: 0] += spans[i].duration
        }
        for i in spans.indices where labels[i] < 0 {
            if let votes = bySpeaker[spans[i].speaker],
               let best = votes.max(by: { $0.value != $1.value ? $0.value < $1.value : $0.key > $1.key }) {
                labels[i] = best.key
            } else {
                labels[i] = nearestInTime(i, spans: spans, labels: labels) ?? 0
            }
        }
        return renumbered(labels, spans: spans)
    }

    /// 長さ 1 にした特徴 (長さ 0 の時は、そのまま)
    static func normalized(_ v: [Float]) -> [Float] {
        let norm = sqrt(v.reduce(Float(0)) { $0 + $1 * $1 })
        guard norm > 0, norm.isFinite else { return v }
        return v.map { $0 / norm }
    }

    /// コサイン距離 (長さ 1 の特徴どうし)
    static func distance(_ a: [Float], _ b: [Float]) -> Float {
        var dot: Float = 0
        for i in 0..<min(a.count, b.count) { dot += a[i] * b[i] }
        return 1 - dot
    }

    static func nearestCenter(_ v: [Float], _ centers: [[Float]]) -> Int {
        var best = 0
        var bestDistance = Float.infinity
        for (i, c) in centers.enumerated() {
            let d = distance(v, c)
            if d < bestDistance { best = i; bestDistance = d }
        }
        return best
    }

    /// 番号の付いた区切りのうち、時間のいちばん近い物の番号
    static func nearestInTime(_ i: Int, spans: [DiarizationOutput.Span], labels: [Int]) -> Int? {
        var best: Int?
        var bestGap = Double.infinity
        for j in spans.indices where labels[j] >= 0 {
            let gap = max(0, max(spans[j].start - spans[i].end, spans[i].start - spans[j].end))
            if gap < bestGap { best = labels[j]; bestGap = gap }
        }
        return best
    }

    /// 平均連結の階層クラスタリング (重みつき。Lance-Williams の式で距離を更新する)。count 個の組 (中の番号は vectors の場所)。
    /// 1 つになるまでまとめ、重みが minWeight 以上の組 (大きな組) がちょうど count 個だった、いちばん後の所を選ぶ。
    /// 残った小さな組は、いちばん近い大きな組 (重みつきの平均の距離) に入れる。そういう所が無い時は、組が count 個の所
    static func averageLinkage(_ vectors: [[Float]], weights: [Double], count: Int, minWeight: Double = 0) -> [[Int]] {
        let n = vectors.count
        guard n > count else { return (0..<n).map { [$0] } }
        // 距離は 1 本の配列 (n×n) に置き、まとめる繰り返しは、配列を直に指して回す (600 個で、数の 3 乗の回数になるため)
        var original = [Float](repeating: 0, count: n * n)
        for i in 0..<n {
            for j in (i + 1)..<n {
                let v = distance(vectors[i], vectors[j])
                original[i * n + j] = v
                original[j * n + i] = v
            }
        }
        var d = original
        var weight = weights
        var alive = [Bool](repeating: true, count: n)
        var big = (0..<n).filter { weight[$0] >= minWeight }.count
        // まとめた順 (i に j をまとめた)。大きな組が count 個だった、いちばん後の所 (まとめた回数)
        var merges: [(Int, Int)] = []
        var lastStep: Int? = big == count ? 0 : nil
        d.withUnsafeMutableBufferPointer { dist in
            alive.withUnsafeMutableBufferPointer { live in
                for _ in 0..<(n - 1) {
                    var bestI = -1, bestJ = -1
                    var best = Float.infinity
                    for i in 0..<n where live[i] {
                        let row = i * n
                        var j = i + 1
                        while j < n {
                            if live[j] && dist[row + j] < best {
                                best = dist[row + j]
                                bestI = i
                                bestJ = j
                            }
                            j += 1
                        }
                    }
                    guard bestI >= 0 else { break }
                    let wi = weight[bestI], wj = weight[bestJ]
                    for k in 0..<n where live[k] && k != bestI && k != bestJ {
                        let v = Float((wi * Double(dist[k * n + bestI]) + wj * Double(dist[k * n + bestJ])) / (wi + wj))
                        dist[k * n + bestI] = v
                        dist[bestI * n + k] = v
                    }
                    big -= (wi >= minWeight ? 1 : 0) + (wj >= minWeight ? 1 : 0)
                    weight[bestI] = wi + wj
                    big += weight[bestI] >= minWeight ? 1 : 0
                    live[bestJ] = false
                    merges.append((bestI, bestJ))
                    if big == count && n - merges.count >= count { lastStep = merges.count }
                }
            }
        }
        // 選んだ所まで、まとめ直す
        let steps = lastStep ?? (n - count)
        var members: [[Int]] = (0..<n).map { [$0] }
        var live = [Bool](repeating: true, count: n)
        for (i, j) in merges.prefix(steps) {
            members[i] += members[j]
            members[j] = []
            live[j] = false
        }
        let groups = (0..<n).filter { live[$0] }.map { members[$0] }
        guard lastStep != nil else { return groups.map { $0.sorted() } }
        func groupWeight(_ g: [Int]) -> Double { g.reduce(0) { $0 + weights[$1] } }
        let bigOnes = groups.filter { groupWeight($0) >= minWeight }
        var out = bigOnes
        for small in groups where groupWeight(small) < minWeight {
            // 重みつきの平均の距離 (元の距離から求める)
            func averageDistance(_ g: [Int]) -> Double {
                var sum = 0.0, total = 0.0
                for a in small {
                    for b in g {
                        sum += weights[a] * weights[b] * Double(original[a * n + b])
                        total += weights[a] * weights[b]
                    }
                }
                return total > 0 ? sum / total : .infinity
            }
            let distances = bigOnes.map(averageDistance)
            var target = 0
            for k in distances.indices where distances[k] < distances[target] { target = k }
            out[target] += small
        }
        return out.map { $0.sorted() }
    }

    /// 番号を、時間の順に初めて出た順に 0 から振り直す
    static func renumbered(_ labels: [Int], spans: [DiarizationOutput.Span]) -> [Int] {
        let order = spans.indices.sorted { spans[$0].start != spans[$1].start ? spans[$0].start < spans[$1].start : $0 < $1 }
        var map: [Int: Int] = [:]
        for i in order where map[labels[i]] == nil { map[labels[i]] = map.count }
        return labels.map { map[$0] ?? 0 }
    }
}

/// 文字起こしの行 (区間) に、話者分離の区切りから話者を付ける
public enum SpeakerAssign {
    /// 重なりが無い行に、近い区切りの話者を付ける時の、時間の差の上限 (秒)
    public static let nearbyLimit = 1.0

    /// 区間ごとの話者の番号。時間の重なりがいちばん長い話者 (同じ長さなら、先に始まる区切りの話者)。
    /// 重なりが無い区間は、1 秒以内でいちばん近い区切りの話者 (同じ近さなら早い方)。それも無ければ付けない。
    /// labels は spans と同じ順の番号 (nil なら、区切りの speaker をそのまま使う)
    public static func assign(_ segments: [TranscriptSegment], spans: [DiarizationOutput.Span],
                              labels: [Int]? = nil) -> [UUID: Int] {
        guard !spans.isEmpty else { return [:] }
        let speakerOf: (Int) -> Int = { i in labels.map { $0[i] } ?? spans[i].speaker }
        // 始まりの順に並べる (同じ始まりは元の順)
        let order = spans.indices.sorted { spans[$0].start != spans[$1].start ? spans[$0].start < spans[$1].start : $0 < $1 }
        let starts = order.map { spans[$0].start }
        // ある場所までの区切りの、終わりのいちばん遅い時 (前へたどる時に、どこで止めてよいかを知るため)
        var maxEnd = [Double](repeating: 0, count: order.count)
        var running = -Double.infinity
        for (k, i) in order.enumerated() {
            running = max(running, spans[i].end)
            maxEnd[k] = running
        }
        // 始まりが t より前の区切りの数
        func countBefore(_ t: Double) -> Int {
            var lo = 0, hi = starts.count
            while lo < hi {
                let mid = (lo + hi) / 2
                if starts[mid] < t { lo = mid + 1 } else { hi = mid }
            }
            return lo
        }
        var out: [UUID: Int] = [:]
        for segment in segments {
            let s = segment.start, e = max(segment.end, segment.start)
            // 区間と重なりうるのは、始まりが e より前で、終わりが s より後の区切り
            var overlap: [Int: Double] = [:]
            var firstStart: [Int: Double] = [:]
            var k = countBefore(e) - 1
            while k >= 0, maxEnd[k] > s {
                let i = order[k]
                let o = min(e, spans[i].end) - max(s, spans[i].start)
                if o > 0 {
                    let speaker = speakerOf(i)
                    overlap[speaker, default: 0] += o
                    firstStart[speaker] = min(firstStart[speaker] ?? .infinity, spans[i].start)
                }
                k -= 1
            }
            if let best = overlap.max(by: { a, b in
                if a.value != b.value { return a.value < b.value }
                return (firstStart[a.key] ?? 0) > (firstStart[b.key] ?? 0)
            }) {
                out[segment.id] = best.key
                continue
            }
            // 重なりが無い: 1 秒以内でいちばん近い区切り
            var bestGap = Double.infinity
            var bestStart = Double.infinity
            var bestSpeaker: Int?
            // 前の区切りは、終わりが s の 1 秒前より後の物だけを、後ろからたどる (maxEnd で止める)
            let upper = countBefore(e + nearbyLimit)
            var j = upper - 1
            while j >= 0, maxEnd[j] >= s - nearbyLimit {
                let i = order[j]
                let gap = max(0, max(spans[i].start - e, s - spans[i].end))
                if gap <= nearbyLimit, bestSpeaker == nil || gap < bestGap || (gap == bestGap && spans[i].start < bestStart) {
                    bestGap = gap
                    bestStart = spans[i].start
                    bestSpeaker = speakerOf(i)
                }
                j -= 1
            }
            if let bestSpeaker { out[segment.id] = bestSpeaker }
        }
        return out
    }
}
