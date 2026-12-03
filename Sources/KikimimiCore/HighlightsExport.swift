import Foundation

extension Exporter {
    /// 色の印を付けた行の書き出し (書き出しのメニューの「ハイライト (.md)」)。
    /// 1 行目に題 (`# title`)、そのあと印の在る行を時刻の順に `- [mm:ss] 文` で 1 行ずつ。
    /// 対訳 (bilingual) なら、行は訳ごと (一覧の対訳の行と同じまとめ方) で、訳が在れば次の行に字下げして書く。
    /// 色を 2 つ以上使っていれば、色ごとの見出し (`## 黄色`) の下に分ける (1 つだけなら見出しは付けない)。
    /// hideFillers なら、ほかの書き出しと同じく、文と訳から言いよどみを除く。印が 1 つも無ければ、題だけ
    public static func highlightsMarkdown(_ t: Transcript, title: String, bilingual: Bool, target: String? = nil,
                                          hideFillers: Bool = false) -> String {
        let shown = withoutFillers(t, hideFillers)
        let marks = shown.validMarks
        var out = ["# \(title)", ""]
        guard !marks.isEmpty else { return out.joined(separator: "\n") + "\n" }
        // 印の在る行 (時刻の順。対訳なら訳ごと)
        var marked: [(row: Row, color: LineMark.Color)] = []
        if bilingual {
            for unit in shown.bilingualUnits(target: resolvedTarget(shown, target)) {
                guard let color = unit.segments.lazy.compactMap({ marks[$0.id] }).first else { continue }
                marked.append((Row(start: unit.start, end: unit.end, original: markClean(unit.text),
                                   translation: unit.translation.map(markClean)), color))
            }
        } else {
            for segment in shown.segments {
                guard let color = marks[segment.id] else { continue }
                marked.append((Row(start: segment.start, end: segment.end, original: markClean(segment.text), translation: nil),
                               color))
            }
        }
        // 時刻の順 (同じ時刻は、結果の順のまま)
        marked = marked.filter { !$0.row.original.isEmpty }.enumerated()
            .sorted { ($0.element.row.start, $0.offset) < ($1.element.row.start, $1.offset) }
            .map(\.element)
        func line(_ row: Row) -> [String] {
            var lines = ["- [\(TimeFormat.short(row.start))] \(oneLine(row.original))"]
            if bilingual, let translation = row.translation, !translation.isEmpty, translation != row.original {
                lines.append("  " + oneLine(translation))
            }
            return lines
        }
        let used = LineMark.Color.allCases.filter { color in marked.contains { $0.color == color } }
        if used.count > 1 {
            for color in used {
                out += ["## \(color.displayName)", ""]
                out += marked.filter { $0.color == color }.flatMap { line($0.row) }
                out.append("")
            }
            // 最後の空の行は 1 つにする
            while out.last == "" { out.removeLast() }
        } else {
            out += marked.flatMap { line($0.row) }
        }
        return out.joined(separator: "\n") + "\n"
    }

    /// 文の中の改行を空白にする (Markdown の 1 行を崩さない)
    private static func oneLine(_ s: String) -> String {
        s.split(whereSeparator: \.isNewline).joined(separator: " ")
    }

    private static func markClean(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
    }
}
