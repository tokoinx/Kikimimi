// 要約とチャプターの所: 要約の行へ跳ぶ・書き出す・コピーする。作るのは AppModel+PostTasks.swift の runPost(.summarize)。

import AppKit
import Foundation
import KikimimiCore
import UniformTypeIdentifiers

extension AppModel {
    /// 要約の見出し・要点を押した: 横断検索の当たりと同じ動き。その結果を選び、音声が開けていれば再生位置を区間の始まりへ動かし
    /// (再生はしない)、その区間の行が一覧の中ほどに来るように頼む。区間がもう無い時 (後から監査で消した時など) は、
    /// 覚えておいた時刻で、いちばん近い行へ跳ぶ (一覧の CurrentLineTracker が、時刻で行を探す)
    func jumpToOutlineLine(in job: Job, segmentID: UUID, time: TimeInterval) {
        guard job.status == .done else { return }
        let start = Self.outlineJumpTime(segmentID: segmentID, time: time, in: job.transcript?.segments ?? [])
        if selectedJob !== job { select(job) }
        if job.url != nil, player.url == job.url {
            player.seek(to: start)
        }
        practice.requestListJump(jobID: job.id, segmentID: segmentID, start: start)
    }

    /// 跳ぶ先の時刻: 区間が在れば、その始まり。無ければ、覚えておいた時刻
    static func outlineJumpTime(segmentID: UUID, time: TimeInterval, in segments: [TranscriptSegment]) -> TimeInterval {
        segments.first { $0.id == segmentID }?.start ?? time
    }

    /// 選んでいる結果の要約を書き出す (.md)
    func exportOutline() {
        guard let job = selectedJob, let outline = job.outline else { return }
        let panel = NSSavePanel()
        let base = (job.name as NSString).deletingPathExtension
        panel.nameFieldStringValue = "\(base.isEmpty ? "summary" : base)-要約.md" // l10n: keep (保存するファイルの名前)
        panel.allowedContentTypes = [UTType(filenameExtension: "md") ?? .plainText]
        panel.canCreateDirectories = true
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try outline.markdown(title: job.name).write(to: url, atomically: true, encoding: .utf8)
        } catch {
            errorMessage = L("Could not save: %@", error.localizedDescription)
        }
    }

    /// 要約を Markdown の文でコピーする。確認用の起動では、利用者のクリップボードに書かず、確認用の口に残す
    func copyOutline(of job: Job) {
        guard let outline = job.outline else { return }
        let text = outline.markdown(title: job.name)
        if UILoadHooks.isActive || LaunchMode.current.isSelfTest {
            UILoadHooks.lastCopiedOutline = text
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }
}
