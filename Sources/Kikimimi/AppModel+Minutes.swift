// 議事録の所: 項目の元の行へ跳ぶ・書き出す・コピーする。作るのは AppModel+PostTasks.swift の runPost(.minutes)。

import AppKit
import Foundation
import KikimimiCore
import UniformTypeIdentifiers

/// 議事録の書き出しの形
enum MinutesExportFormat {
    case markdown
    case docx

    var fileExtension: String {
        switch self {
        case .markdown: return "md"
        case .docx: return "docx"
        }
    }
}

extension AppModel {
    /// 議事録の項目の時刻を押した: 要約の要点と同じく、その結果を選び、その行が一覧の中ほどに来るように頼む
    func jumpToMinutesSource(in job: Job, source: TranscriptAnswer.Source) {
        jumpToOutlineLine(in: job, segmentID: source.id, time: source.time)
    }

    /// 議事録を入れる (上限に切る) か、外す (nil)。作った議事録は、runPost(.minutes) がここを通して入れる
    func setMinutes(_ minutes: Minutes?, in job: Job) {
        job.minutes = minutes?.clipped()
    }

    /// 議事録の書き出しのファイルの名前 (`<元の名前>-議事録.md`)
    static func minutesFileName(for job: Job, format: MinutesExportFormat) -> String {
        let base = (job.name as NSString).deletingPathExtension
        return "\(base.isEmpty ? "minutes" : base)-議事録.\(format.fileExtension)" // l10n: keep (保存するファイルの名前)
    }

    /// 選んでいる結果の議事録を書き出す (.md か .docx)。確認用の起動では、保存の窓を出さずに、決めた置き場に書く
    func exportMinutes(as format: MinutesExportFormat) {
        guard let job = selectedJob, let minutes = job.minutes else { return }
        let name = Self.minutesFileName(for: job, format: format)
        let url: URL
        if let hook = UILoadHooks.minutesExportDirectory, UILoadHooks.isActive || LaunchMode.current.isSelfTest {
            url = hook.appendingPathComponent(name)
        } else {
            let panel = NSSavePanel()
            panel.nameFieldStringValue = name
            panel.allowedContentTypes = [UTType(filenameExtension: format.fileExtension) ?? .data]
            panel.canCreateDirectories = true
            guard panel.runModal() == .OK, let chosen = panel.url else { return }
            url = chosen
        }
        do {
            switch format {
            case .markdown:
                try minutes.markdown(title: job.name).write(to: url, atomically: true, encoding: .utf8)
            case .docx:
                try minutes.docx(title: job.name).write(to: url, options: .atomic)
            }
        } catch {
            errorMessage = L("Could not save: %@", error.localizedDescription)
        }
    }

    /// 議事録を Markdown の文でコピーする。確認用の起動では、利用者のクリップボードに書かず、確認用の口に残す
    func copyMinutes(of job: Job) {
        guard let minutes = job.minutes else { return }
        let text = minutes.markdown(title: job.name)
        if UILoadHooks.isActive || LaunchMode.current.isSelfTest {
            UILoadHooks.lastCopiedMinutes = text
            return
        }
        let pb = NSPasteboard.general
        pb.clearContents()
        pb.setString(text, forType: .string)
    }
}
