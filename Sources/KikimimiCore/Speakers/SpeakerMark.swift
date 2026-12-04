import Foundation

/// 行の話者 (話者分離の結果、または利用者が行の右クリックで選んだ物)。区間には項目を足さず、結果 (`Transcript.speakers`) に置く。
/// 1 つの区間に話者は 1 人まで。区間が無くなった印は、無い物と扱い、次に書く時に取り除く (`LineMark` と同じ考え方)
public struct SpeakerMark: Codable, Hashable, Sendable {
    /// 話者の数の上限
    public static let maxSpeakers = 20
    /// 話者の名前の長さの上限 (字)
    public static let maxNameLength = 40

    /// 区間の id
    public var segmentID: UUID
    /// 話者の番号 (0 から。`Transcript.speakerNames` の場所)
    public var speaker: Int

    public init(segmentID: UUID, speaker: Int) {
        self.segmentID = segmentID
        self.speaker = speaker
    }

    /// 画面と書き出しに出す話者の名前 (名前の無い話者は「話者 1」…。番号は 1 から数える)
    public static func defaultName(_ speaker: Int) -> String {
        L("Speaker %d", speaker + 1)
    }

    /// 名前を整える (前後の空白と改行を除き、上限で切る)。空なら "" (既定の名前を使う印)
    public static func cleanName(_ text: String) -> String {
        let flat = text.components(separatedBy: .newlines).joined(separator: " ")
            .trimmingCharacters(in: .whitespacesAndNewlines)
        return String(flat.prefix(maxNameLength))
    }

    /// 行に出す字の数の上限 (長い名前は、終わりを「…」にする)
    public static let maxShown = 14

    /// 行に出す名前 (上限より長ければ、終わりを「…」にして上限の字数にする)
    public static func shortName(_ name: String) -> String {
        name.count > maxShown ? String(name.prefix(maxShown - 1)) + "…" : name
    }

    /// 色の番号 (決まった 8 色を、番号で回す)
    public static func colorIndex(_ speaker: Int) -> Int {
        ((speaker % 8) + 8) % 8
    }
}

extension Transcript {
    /// 今も有効な話者 (区間の id ごとの番号)。区間が無い・番号が範囲の外の印は入れない。同じ区間に 2 つ在れば、後の物。
    /// 印が無ければ、区間を見ずに空を返す (結果の一覧の覚えておく所が使う)
    public var validSpeakers: [UUID: Int] {
        guard let speakers, !speakers.isEmpty else { return [:] }
        var latest: [UUID: Int] = [:]
        for mark in speakers where mark.speaker >= 0 && mark.speaker < SpeakerMark.maxSpeakers {
            latest[mark.segmentID] = mark.speaker
        }
        var out: [UUID: Int] = [:]
        for segment in segments where out[segment.id] == nil {
            if let speaker = latest[segment.id] { out[segment.id] = speaker }
        }
        return out
    }

    /// 区間 id の話者の番号 (無ければ nil)
    public func speaker(forSegment id: UUID) -> Int? {
        guard let speakers, !speakers.isEmpty, segments.contains(where: { $0.id == id }) else { return nil }
        guard let speaker = speakers.last(where: { $0.segmentID == id })?.speaker,
              speaker >= 0, speaker < SpeakerMark.maxSpeakers else { return nil }
        return speaker
    }

    /// 話者の数 (名前の表と印の番号の、大きい方。話者の無い結果は 0)
    public var speakerCount: Int {
        let marked = (validSpeakers.values.max() ?? -1) + 1
        return min(SpeakerMark.maxSpeakers, max(marked, speakerNames?.count ?? 0))
    }

    /// 話者が在るか (印が 1 つでも在る)
    public var hasSpeakers: Bool { !(speakers ?? []).isEmpty }

    /// 話者 speaker の表示の名前 (名前の無い話者は「話者 1」…)
    public func speakerName(_ speaker: Int) -> String {
        if let names = speakerNames, speaker >= 0, speaker < names.count, !names[speaker].isEmpty { return names[speaker] }
        return SpeakerMark.defaultName(speaker)
    }

    /// 区間 id の話者の表示の名前 (無ければ nil)
    public func speakerName(forSegment id: UUID) -> String? {
        speaker(forSegment: id).map { speakerName($0) }
    }

    /// 区間ごとの話者の表示の名前 (書き出しが使う。話者の無い結果は空)
    public var speakerNamesBySegment: [UUID: String] {
        validSpeakers.mapValues { speakerName($0) }
    }

    /// 話者分離の結果を入れる (今の話者の印と名前は、全部置き換える。名前は、在れば番号の場所のまま残す)。
    /// assignment は区間の id → 番号。何か変えたら true
    @discardableResult
    public mutating func setSpeakers(_ assignment: [UUID: Int], keepNames: Bool = true) -> Bool {
        let before = (speakers, speakerNames)
        var marks: [SpeakerMark] = []
        for segment in segments {
            if let speaker = assignment[segment.id], speaker >= 0, speaker < SpeakerMark.maxSpeakers {
                marks.append(SpeakerMark(segmentID: segment.id, speaker: speaker))
            }
        }
        speakers = marks.isEmpty ? nil : marks
        if !keepNames || marks.isEmpty { speakerNames = nil }
        pruneSpeakers()
        return before.0 != speakers || before.1 != speakerNames
    }

    /// 区間 ids の話者を speaker にする (nil なら話者を外す)。何か変えたら true。在らない区間・範囲の外の番号は飛ばす
    @discardableResult
    public mutating func setSpeaker(_ speaker: Int?, forSegments ids: [UUID]) -> Bool {
        if let speaker, speaker < 0 || speaker >= SpeakerMark.maxSpeakers { return false }
        let existing = Set(segments.map(\.id))
        var marks = speakers ?? []
        var changed = false
        var done = Set<UUID>()
        for id in ids where existing.contains(id) && done.insert(id).inserted {
            let current = marks.last(where: { $0.segmentID == id })?.speaker
            guard current != speaker else { continue }
            marks.removeAll { $0.segmentID == id }
            if let speaker { marks.append(SpeakerMark(segmentID: id, speaker: speaker)) }
            changed = true
        }
        guard changed else { return false }
        speakers = marks
        pruneSpeakers()
        return true
    }

    /// 新しい話者の番号 (今の話者の数。上限なら nil)。名前の表も、その番号まで伸ばす
    public mutating func addSpeaker() -> Int? {
        let number = speakerCount
        guard number < SpeakerMark.maxSpeakers else { return nil }
        var names = speakerNames ?? []
        while names.count <= number { names.append("") }
        speakerNames = names
        return number
    }

    /// 話者 speaker の名前を変える (空なら既定の名前に戻す)。何か変えたら true
    @discardableResult
    public mutating func renameSpeaker(_ speaker: Int, to name: String) -> Bool {
        guard speaker >= 0, speaker < SpeakerMark.maxSpeakers else { return false }
        let cleaned = SpeakerMark.cleanName(name)
        var names = speakerNames ?? []
        let current = speaker < names.count ? names[speaker] : ""
        guard current != cleaned else { return false }
        while names.count <= speaker { names.append("") }
        names[speaker] = cleaned
        speakerNames = names
        pruneSpeakers()
        return true
    }

    /// 話者 from を、話者 into にまとめる。from より後の番号は 1 つずつ詰める (名前の表も)。何か変えたら true
    @discardableResult
    public mutating func mergeSpeaker(_ from: Int, into: Int) -> Bool {
        let count = speakerCount
        guard from != into, from >= 0, into >= 0, from < count, into < count else { return false }
        func moved(_ n: Int) -> Int {
            let target = n == from ? into : n
            return target > from ? target - 1 : target
        }
        speakers = speakers?.map { SpeakerMark(segmentID: $0.segmentID, speaker: moved($0.speaker)) }
        if var names = speakerNames {
            if from < names.count { names.remove(at: from) }
            speakerNames = names
        }
        pruneSpeakers()
        return true
    }

    /// 話者の印と名前を全部消す。何か変えたら true
    @discardableResult
    public mutating func clearSpeakers() -> Bool {
        guard speakers != nil || speakerNames != nil else { return false }
        speakers = nil
        speakerNames = nil
        return true
    }

    /// 区間が無くなった印・範囲の外の番号の印・同じ区間の 2 つ目からの印 (前の物) を捨て、名前の表を整える
    /// (印も名前も空になったら nil にする。空の配列を書かないため)
    public mutating func pruneSpeakers() {
        if let marks = speakers {
            let existing = Set(segments.map(\.id))
            var seen = Set<UUID>()
            var kept: [SpeakerMark] = []
            for mark in marks.reversed() where existing.contains(mark.segmentID)
                && mark.speaker >= 0 && mark.speaker < SpeakerMark.maxSpeakers && seen.insert(mark.segmentID).inserted {
                kept.append(mark)
            }
            kept.reverse()
            speakers = kept.isEmpty ? nil : kept
        }
        if var names = speakerNames {
            names = Array(names.prefix(SpeakerMark.maxSpeakers)).map(SpeakerMark.cleanName)
            // 後ろの、名前の無い (既定の名前の) 話者で、印も無い物は、表から落とす
            let used = (speakers?.map(\.speaker).max() ?? -1) + 1
            while let last = names.last, last.isEmpty, names.count > used { names.removeLast() }
            speakerNames = names.isEmpty ? nil : names
        }
        if speakers == nil, let names = speakerNames, names.allSatisfy(\.isEmpty) { speakerNames = nil }
    }
}
