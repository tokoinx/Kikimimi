import Foundation

public enum ExportFormat: String, CaseIterable, Identifiable, Sendable {
    case txt, docx, srt, vtt, md, csv, json

    public var id: String { rawValue }
    public var fileExtension: String { rawValue }

    public var displayName: String {
        switch self {
        case .txt: return L("Text (.txt)")
        case .docx: return "Word (.docx)"
        case .srt: return L("Subtitles SRT (.srt)")
        case .vtt: return L("Subtitles WebVTT (.vtt)")
        case .md: return "Markdown (.md)"
        case .csv: return "CSV (.csv)"
        case .json: return "JSON (.json)"
        }
    }
}

/// 何を書き出すか
public enum ExportContent: String, CaseIterable, Identifiable, Sendable {
    /// 原文だけ
    case original
    /// 訳だけ (訳のある区間は訳、もともと訳す先の言語の区間は原文)
    case translation
    /// 原文と訳を並べる (対訳)
    case bilingual

    public var id: String { rawValue }

    /// 画面に出す名前。target は訳した言語のコード (「日本語訳」「対訳 (原文 + 日本語)」の「日本語」の所)
    public func displayName(target: String) -> String {
        switch self {
        case .original: return L("Original")
        case .translation: return L("%@ translation", TranslationTarget.displayName(for: target))
        case .bilingual: return L("Bilingual (original + %@)", TranslationTarget.displayName(for: target))
        }
    }

    /// ファイル名に付ける印 (訳は言語のコード。日本語なら「.ja」)
    public func fileSuffix(target: String) -> String {
        switch self {
        case .original: return ""
        case .translation: return ".\(target)"
        case .bilingual: return ".bilingual"
        }
    }

    /// この形式で選べるか (JSON はいつも全部入り)
    public static func available(for format: ExportFormat) -> [ExportContent] {
        format == .json ? [.original] : allCases
    }
}

/// 書き出し。訳・対訳の訳す先の言語 (target) は、渡さなければ結果が訳した言語 (`Transcript.translationTarget(default: "ja")`)
public enum Exporter {
    /// 文の形式の書き出し。hideFillers なら、区間の文と訳から言いよどみを除いた写しで書く (JSON は、いつも保存したままの全部入り)。
    /// docx は、文書の本文の XML (`word/document.xml`) を返す (ファイルに書くのは `renderData`)
    public static func render(_ t: Transcript, as format: ExportFormat, content: ExportContent = .original,
                              target: String? = nil, hideFillers: Bool = false) -> String {
        let shown = format == .json ? t : withoutFillers(t, hideFillers)
        switch format {
        case .txt: return txt(shown, content: content, target: target)
        case .docx: return DocxWriter.documentXML(docxBlocks(shown, content: content, target: target))
        case .srt: return srt(shown, content: content, target: target)
        case .vtt: return vtt(shown, content: content, target: target)
        case .md: return markdown(shown, content: content, target: target)
        case .csv: return csv(shown, content: content, target: target)
        case .json: return json(t)
        }
    }

    /// ファイルに書くバイト列。文の形式は `render` の UTF-8、docx は Word の文書 (zip)
    public static func renderData(_ t: Transcript, as format: ExportFormat, content: ExportContent = .original,
                                  target: String? = nil, hideFillers: Bool = false) -> Data {
        switch format {
        case .docx:
            return docx(withoutFillers(t, hideFillers), content: content, target: target)
        case .txt, .srt, .vtt, .md, .csv, .json:
            return Data(render(t, as: format, content: content, target: target, hideFillers: hideFillers).utf8)
        }
    }

    /// 言いよどみを除いた写し (区間の文と訳に `FillerFilter.strip` を掛ける)。hide が false なら、そのまま。
    /// 書き出しの行 (rows) も、原文だけの txt (t.text) も、この写しから作るので、どの形式でも同じ文になる
    static func withoutFillers(_ t: Transcript, _ hide: Bool) -> Transcript {
        guard hide else { return t }
        var copy = t
        for i in copy.segments.indices {
            copy.segments[i].text = FillerFilter.strip(copy.segments[i].text)
            if let translation = copy.segments[i].translation {
                copy.segments[i].translation = FillerFilter.strip(translation)
            }
        }
        return copy
    }

    // MARK: Word (.docx)

    /// Word の文書。1 行目に題 (元の名前。太字)。原文・訳は 1 行 = 1 段落 (`[mm:ss] 文`)、対訳は表 (時刻・原文・訳)
    public static func docx(_ t: Transcript, content: ExportContent = .original, target: String? = nil) -> Data {
        DocxWriter.document(docxBlocks(t, content: content, target: target))
    }

    static func docxBlocks(_ t: Transcript, content: ExportContent, target: String?) -> [DocxWriter.Block] {
        let target = resolvedTarget(t, target)
        var blocks: [DocxWriter.Block] = [.paragraph(t.sourceName, bold: true)]
        let all = rows(t, content, target: target)
        switch content {
        case .original, .translation:
            for row in all {
                let text = lines(row, content)[0]
                if text.isEmpty { continue }
                blocks.append(.paragraph("[\(TimeFormat.short(row.start))] " + said(row, text), bold: false))
            }
        case .bilingual:
            blocks.append(.table(header: docxTableHeader(target: target),
                                 rows: all.map { [TimeFormat.short($0.start), said($0, $0.original), $0.translation ?? ""] }))
        }
        return blocks
    }

    /// 対訳の表の見出し (時刻・原文・〇〇語訳)。Markdown の書き出しの見出しの鍵を、列ごとに分けて使う
    static func docxTableHeader(target: String) -> [String] {
        let heading = L("| Time | Original | %@ translation |", TranslationTarget.displayName(for: target))
        let cells = heading.split(separator: "|").map { $0.trimmingCharacters(in: .whitespaces) }.filter { !$0.isEmpty }
        return cells.count == 3 ? cells : ["Time", "Original", "Translation"]
    }

    /// 訳す先の言語 (渡されなければ、結果が訳した言語)
    static func resolvedTarget(_ t: Transcript, _ target: String?) -> String {
        target ?? t.translationTarget(default: "ja")
    }

    private static func clean(_ s: String) -> String {
        s.trimmingCharacters(in: .whitespacesAndNewlines)
    }

    /// 書き出す 1 行 (字幕なら 1 枚)。原文は区間ごと、訳・対訳は訳ごと (文が区間をまたぐときは 1 つにまとめる)
    struct Row {
        var start: TimeInterval
        var end: TimeInterval
        var original: String
        /// 訳、またはもともと訳す先の言語の原文。まだ訳がなければ nil
        var translation: String?
        /// 原文の言語 (「日本語＋英語」で文字にしたときだけ)
        var language: String? = nil
        /// 話者の表示の名前 (話者の在る結果だけ。訳のまとまりは、話者の在る初めの区間の話者)
        var speaker: String? = nil
    }

    static func rows(_ t: Transcript, _ content: ExportContent, target: String) -> [Row] {
        // 話者の無い結果では、空の表 (行には何も足さない。出力は前と同じバイト)
        let names = t.speakerNamesBySegment
        switch content {
        case .original:
            return t.segments.map {
                Row(start: $0.start, end: $0.end, original: clean($0.text), translation: nil, language: $0.language,
                    speaker: names[$0.id])
            }
        case .translation, .bilingual:
            return t.bilingualUnits(target: target).map { unit in
                Row(start: unit.start, end: unit.end, original: clean(unit.text), translation: unit.translation.map(clean),
                    language: unit.language, speaker: unit.segments.lazy.compactMap { names[$0.id] }.first)
            }
        }
    }

    /// 行の頭に話者の名前を付けた文 (「名前: 文」。話者の無い行は、文のまま)。txt・md・docx が使う (字幕には付けない)
    static func said(_ row: Row, _ text: String) -> String {
        guard let speaker = row.speaker, !text.isEmpty else { return text }
        return L("%1$@: %2$@", speaker, text)
    }

    /// 1 行に書く文
    static func lines(_ row: Row, _ content: ExportContent) -> [String] {
        switch content {
        case .original:
            return [row.original]
        case .translation:
            return [row.translation ?? row.original]
        case .bilingual:
            guard let tr = row.translation, tr != row.original else { return [row.original] }
            return [row.original, tr]
        }
    }

    public static func txt(_ t: Transcript, content: ExportContent = .original, target: String? = nil) -> String {
        let target = resolvedTarget(t, target)
        switch content {
        case .original:
            // 話者の在る結果は、行ごとに名前を付ける (空の行は、本文 (t.text) と同じく飛ばす)
            guard t.hasSpeakers else { return t.text + "\n" }
            return rows(t, content, target: target).map { said($0, $0.original) }.filter { !$0.isEmpty }
                .joined(separator: "\n") + "\n"
        case .translation:
            return rows(t, content, target: target).map { said($0, lines($0, content)[0]) }.filter { !$0.isEmpty }
                .joined(separator: "\n") + "\n"
        case .bilingual:
            return rows(t, content, target: target).map { row in
                let l = lines(row, content)
                return "[\(TimeFormat.short(row.start))] " + said(row, l[0]) + (l.count > 1 ? "\n        " + l[1] : "")
            }.joined(separator: "\n") + "\n"
        }
    }

    /// 字幕 1 枚の文 (SRT と WebVTT だけ)。字幕を読む道具は、空の行を字幕の区切りと、`-->` を時刻の印と見るので、
    /// 文の中の `-->` は `->` に替え (替えた後に、また `-->` ができる `--->` も)、空の行 (空白だけの行も) は取り除いて、
    /// 残った行を改行 1 つでつなぐ。全部が空なら、空の文 (今までと同じ)
    static func subtitleText(_ lines: [String]) -> String {
        let kept = lines.joined(separator: "\n")
            .split(omittingEmptySubsequences: false, whereSeparator: \.isNewline)
            .filter { !$0.trimmingCharacters(in: .whitespaces).isEmpty }
        var text = kept.joined(separator: "\n")
        while text.contains("-->") {
            text = text.replacingOccurrences(of: "-->", with: "->")
        }
        return text
    }

    public static func srt(_ t: Transcript, content: ExportContent = .original, target: String? = nil) -> String {
        rows(t, content, target: resolvedTarget(t, target)).enumerated().map { i, row in
            "\(i + 1)\n\(TimeFormat.srt(row.start)) --> \(TimeFormat.srt(row.end))\n\(subtitleText(lines(row, content)))\n"
        }.joined(separator: "\n")
    }

    public static func vtt(_ t: Transcript, content: ExportContent = .original, target: String? = nil) -> String {
        let body = rows(t, content, target: resolvedTarget(t, target)).map { row in
            "\(TimeFormat.vtt(row.start)) --> \(TimeFormat.vtt(row.end))\n\(subtitleText(lines(row, content)))\n"
        }.joined(separator: "\n")
        return "WEBVTT\n\n" + body
    }

    public static func markdown(_ t: Transcript, content: ExportContent = .original, target: String? = nil) -> String {
        let target = resolvedTarget(t, target)
        var out = ["# \(t.sourceName)", ""]
        var meta: [String] = []
        if let l = t.languageLabel { meta.append(L("Language: %@", l)) }
        if t.duration > 0 { meta.append(L("Length: %@", TimeFormat.short(t.duration))) }
        if let m = t.model { meta.append(L("Model: %@", m)) }
        if content != .original, let m = t.translationModel { meta.append(L("Translation: %@", m)) }
        if !meta.isEmpty { out += [meta.joined(separator: " / "), ""] }
        switch content {
        case .bilingual:
            func cell(_ s: String) -> String {
                s.replacingOccurrences(of: "|", with: "\\|").replacingOccurrences(of: "\n", with: " ")
            }
            out += [L("| Time | Original | %@ translation |", TranslationTarget.displayName(for: target)), "| --- | --- | --- |"]
            out += rows(t, content, target: target).map { row in
                "| \(TimeFormat.short(row.start)) | \(cell(said(row, row.original))) | \(cell(row.translation ?? "")) |"
            }
        case .original, .translation:
            out += rows(t, content, target: target).map { "- **\(TimeFormat.short($0.start))** \(said($0, lines($0, content)[0]))" }
        }
        return out.joined(separator: "\n") + "\n"
    }

    public static func csv(_ t: Transcript, content: ExportContent = .original, target: String? = nil) -> String {
        let target = resolvedTarget(t, target)
        func q(_ s: String) -> String { "\"" + s.replacingOccurrences(of: "\"", with: "\"\"") + "\"" }
        // 2 つ以上の言語が混ざるとき (「日本語＋英語」) だけ、最後に原文の言語の列を足す (ほかはこれまでと同じ形)
        let mixed = t.spokenLanguages.count >= 2
        let languageHeader = mixed ? ",language" : ""
        // 話者の在る結果だけ、いちばん最後に話者の列を足す
        let speakers = t.hasSpeakers
        func language(_ row: Row) -> String {
            (mixed ? "," + (row.language ?? "") : "") + (speakers ? "," + q(row.speaker ?? "") : "")
        }
        let speakerHeader = speakers ? ",speaker" : ""
        switch content {
        case .original, .translation:
            var out = ["start,end,text" + languageHeader + speakerHeader]
            out += rows(t, content, target: target).map {
                String(format: "%.3f,%.3f,", $0.start, $0.end) + q(lines($0, content)[0]) + language($0)
            }
            return out.joined(separator: "\n") + "\n"
        case .bilingual:
            // 訳の列の名前: 日本語へ訳した時は、これまでと同じ「japanese」
            let column = target == "ja" ? "japanese" : "translation"
            var out = ["start,end,text,\(column)" + languageHeader + speakerHeader]
            out += rows(t, content, target: target).map {
                String(format: "%.3f,%.3f,", $0.start, $0.end) + q($0.original) + "," + q($0.translation ?? "") + language($0)
            }
            return out.joined(separator: "\n") + "\n"
        }
    }

    public static func json(_ t: Transcript) -> String {
        let enc = JSONEncoder()
        enc.outputFormatting = [.prettyPrinted, .sortedKeys, .withoutEscapingSlashes]
        enc.dateEncodingStrategy = .iso8601
        guard let data = try? enc.encode(t), let s = String(data: data, encoding: .utf8) else { return "{}" }
        return s + "\n"
    }
}
