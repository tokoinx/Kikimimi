// 結果を直す道具: すべて置き換える (と、その元に戻す)・行の色の印 (ハイライト)・ハイライトの書き出し。
// 中身の決まりは KikimimiCore の ReplaceAll.swift・LineMark.swift・HighlightsExport.swift。

import AppKit
import Foundation
import KikimimiCore
import UniformTypeIdentifiers

/// すべて置き換える画面で置き換えている結果と、開いた時の 2 つの欄の文
struct ReplaceRequest: Equatable {
    let jobID: UUID
    /// 「探す語」の初めの文 (結果の検索の欄の語)
    var find: String
    /// 「置き換える語」の初めの文 (ふだんは空。確認用の起動が、見通しの絵を撮るのに入れる)
    var replacement: String = ""
}

/// 最後のすべて置き換えるを、元に戻すための記録 (結果ごとに 1 つ。メモリの中だけ)
struct ReplaceUndo {
    /// 置き換える前の結果 (そのまま戻す)
    let before: Transcript
    /// 置き換えた直後の結果 (今の結果がこれと同じ時だけ戻す。ほかの直しが入った後は戻さない)
    let after: Transcript
    /// 置き換えで台帳に当てた変更 (戻す時に、逆に当てる)
    let ledger: [AppModel.LedgerChange]
}

/// すべて置き換えた結果 (当たりの数と、変えた行の数)
struct ReplaceOutcome: Equatable {
    var matches: Int
    var lines: Int
}

extension AppModel {
    // MARK: すべて置き換える

    /// すべて置き換えるを使えるか (行を直す時と同じ守り: 文字起こしが終わった結果だけ)
    func canReplace(_ job: Job) -> Bool {
        job.status == .done && job.transcript != nil
    }

    /// すべて置き換える画面を開く。探す語は、結果の検索の欄の語から始める
    func requestReplace(in job: Job) {
        guard canReplace(job) else { return }
        replaceRequest = ReplaceRequest(jobID: job.id, find: searchText.trimmingCharacters(in: .whitespaces))
    }

    /// 「探す語 → 置き換える語」を、学習した直しの組にできるなら、その組 (前後の空白を除く。どちらも空でなく、違い、
    /// 行を直す画面の組と同じ長さの上限 `LineEdit.pairMaxLength` に収まる時だけ)
    static func replacePair(find: String, replacement: String) -> AuditChange.Pair? {
        let wrong = find.trimmingCharacters(in: .whitespacesAndNewlines)
        let right = replacement.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !wrong.isEmpty, !right.isEmpty, wrong != right,
              wrong.count <= LineEdit.pairMaxLength, right.count <= LineEdit.pairMaxLength,
              !wrong.contains(where: \.isNewline), !right.contains(where: \.isNewline) else { return nil }
        return AuditChange.Pair(wrong: wrong, right: right)
    }

    /// すべて置き換える (画面の「置き換える」)。見通しは、押した時の結果から作り直す。
    /// 置き換えは、行を直す道 (`applyLineTexts`) を 1 回だけ通す (結果への代入・保存・一覧の作り直しは 1 回)。
    /// 置き換えた行の、前の直しで覚えた組は残す (keepLearned)。
    /// remember で、学習した直しを使う設定の時は、組 (探す語 → 置き換える語) を台帳に 1 回分だけ覚えさせる:
    /// 組は、置き換えた後も直しの記録が残る初めの行の記録 (`LineEdit.learned`) にだけ付ける
    /// (後でその行を直し直す・聞き取った文に戻すと、行を直す画面と同じく、その 1 回分を取り消す)。
    /// 元に戻すための記録を残す。何も変えなければ nil
    @discardableResult
    func applyReplace(find: String, replacement: String, matchCase: Bool, remember: Bool, in job: Job) -> ReplaceOutcome? {
        guard canReplace(job), let before = job.transcript else { return nil }
        let plan = ReplaceAll.plan(segments: before.segments, find: find, replacement: replacement, matchCase: matchCase)
        guard !plan.isEmpty else { return nil }
        var learning: [UUID: AuditChange.Pair] = [:]
        if remember, useLedger, let pair = Self.replacePair(find: find, replacement: replacement) {
            // 聞き取った文は、表で 1 回だけ引く (行ごとに区間をなめると、行の数の 2 乗の時間がかかる)
            let heard = before.heardTexts(forSegments: plan.lines.map(\.segmentID))
            if let line = plan.lines.first(where: { line in
                // 置き換えた文が聞き取った文と同じになる行は、直しの記録が無くなるので、組を付けられない
                LineEdit.normalized(heard[line.segmentID] ?? line.before) != line.after
            }) {
                learning[line.segmentID] = pair
            }
        }
        guard let changes = applyLineTexts(plan.texts, learning: learning, keepLearned: true, in: job),
              let after = job.transcript else { return nil }
        replaceUndo[job.id] = ReplaceUndo(before: before, after: after, ledger: changes)
        return ReplaceOutcome(matches: plan.matchCount, lines: plan.lineCount)
    }

    /// 最後のすべて置き換えるを元に戻せるか (今の結果が、置き換えた直後と同じ時だけ)
    func canUndoReplace(_ job: Job) -> Bool {
        guard let undo = replaceUndo[job.id], let transcript = job.transcript else { return false }
        return transcript == undo.after
    }

    /// 最後のすべて置き換えるを元に戻す: 置き換える前の結果をそのまま戻し、台帳に当てた変更を逆に当てる。
    /// 置き換えた後にほかの直しが入っていれば、戻さず、記録を捨てる (false)。記録は 1 度使うと無くなる
    @discardableResult
    func undoReplace(in job: Job) -> Bool {
        guard let undo = replaceUndo[job.id] else { return false }
        replaceUndo[job.id] = nil
        guard let transcript = job.transcript, transcript == undo.after else { return false }
        job.transcript = undo.before
        if reverse(undo.ledger) { saveLedger() }
        return true
    }

    // MARK: 行の色の印

    /// 区間 ids に色の印を付ける (nil なら外す)。行の右クリックの「ハイライト」。
    /// 行を直す時と同じ守り (文字起こしが終わった結果だけ)。結果への代入は 1 回。変えたら true
    @discardableResult
    func setMark(_ color: LineMark.Color?, segments ids: [UUID], in job: Job) -> Bool {
        guard job.status == .done, var transcript = job.transcript,
              transcript.setMark(color, forSegments: ids) else { return false }
        job.transcript = transcript
        return true
    }

    /// 結果のハイライトの書き出しの文 (Markdown)。一覧と同じく、対訳で出している時は訳も書き、フィラーを隠す設定に従う
    func highlightsMarkdown(of job: Job) -> String? {
        guard let transcript = job.transcript else { return nil }
        let target = translationTarget(for: transcript, in: job)
        let stats = transcript.translationStats(target: target)
        let bilingual = isBilingual(stats, in: job) && stats.hasTranslation
        return Exporter.highlightsMarkdown(transcript, title: job.name, bilingual: bilingual, target: target,
                                           hideFillers: hideFillers)
    }

    /// ハイライトを書き出す (.md)
    func exportHighlights() {
        guard let job = selectedJob, let text = highlightsMarkdown(of: job) else { return }
        let panel = NSSavePanel()
        let base = (job.name as NSString).deletingPathExtension
        panel.nameFieldStringValue = "\(base.isEmpty ? "transcript" : base)-highlights.md"
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try text.write(to: url, atomically: true, encoding: .utf8)
        } catch {
            errorMessage = L("Could not save: %@", error.localizedDescription)
        }
    }
}
