// 話者分離の所: 始める・作業役の結果を行に付ける・話者の数を変える (残した speakers.json から分け直す)・
// 名前を変える・行の話者を変える・まとめる・全部消す・モデルの取得と削除。走らせるのは runPost(.speakers) → runSpeakers。

import Foundation
import KikimimiCore

extension AppModel {
    // MARK: モデル

    func refreshDiarizerInstalled() {
        let installed = diarizerStore.isInstalled
        if isDiarizerInstalled != installed { isDiarizerInstalled = installed }
    }

    /// 話者分離のモデルを取得する (シートと設定のボタンから。勝手には取得しない)
    func downloadDiarizer() {
        guard diarizerDownloadTask == nil else { return }
        let store = diarizerStore
        diarizerDownload = 0
        diarizerDownloadTask = Task {
            defer {
                diarizerDownload = nil
                diarizerDownloadTask = nil
                refreshDiarizerInstalled()
            }
            do {
                try await store.download { [weak self] fraction in
                    Task { @MainActor in
                        guard let self, self.diarizerDownload != nil else { return }
                        self.diarizerDownload = fraction
                    }
                }
            } catch is CancellationError {
            } catch let error as URLError where error.code == .cancelled {
            } catch {
                errorMessage = L("Could not download the speaker separation models: %@", error.localizedDescription)
            }
        }
    }

    func cancelDiarizerDownload() {
        diarizerDownloadTask?.cancel()
    }

    func deleteDiarizer() {
        do {
            try diarizerStore.delete()
        } catch {
            errorMessage = L("Could not delete: %@", error.localizedDescription)
        }
        refreshDiarizerInstalled()
    }

    // MARK: 始める

    /// 話者分離を始められない理由 (始められるなら nil)。シートに出す
    func speakersBlockedReason(_ job: Job) -> String? {
        guard job.status == .done, let transcript = job.transcript, !transcript.segments.isEmpty else {
            return L("Speakers can be separated after the transcription has finished.")
        }
        guard let url = job.url, FileManager.default.fileExists(atPath: url.path) else {
            return L("The audio file of this result was not found, so speakers cannot be separated.")
        }
        guard isDiarizerInstalled || DiarizeRunner.testMode != nil else {
            return L("Download the speaker separation models first.")
        }
        return nil
    }

    /// 話者分離が待っている・動いている
    func isSeparatingSpeakers(_ job: Job) -> Bool {
        job.postQueue.contains(.speakers) || job.postState.task == .speakers
    }

    /// 話者を分ける (シートの「始める」)。count は話者の数 (nil = 自動)
    func separateSpeakers(_ job: Job, count: Int?) {
        guard speakersBlockedReason(job) == nil, !isSeparatingSpeakers(job) else { return }
        job.speakerCountRequest = count.map { min(max($0, 1), SpeakerMark.maxSpeakers) }
        schedulePostTasks(for: job, automatic: false, tasks: [.speakers])
    }

    /// 話者の数を変える (シートの「話者の数を変える」)。残した speakers.json が読めれば、作業役を起こさずに分け直す。
    /// 無い・壊れている時は、作業役を走らせ直す。手で直した行の話者は、分け直しで消える (シートに書いてある)
    func changeSpeakerCount(_ job: Job, count: Int?) {
        guard job.status == .done, !isSeparatingSpeakers(job) else { return }
        if let saved = savedSpeakers(for: job) {
            applySpeakers(saved, count: count, to: job)
        } else {
            separateSpeakers(job, count: count)
        }
    }

    /// 作業役の結果を残す所 (`<結果のフォルダ>/speakers.json`。保存した結果だけ。ゴミ箱に入れる時に一緒に動く)
    func speakersFileURL(for job: Job) -> URL? {
        guard job.inLibrary, let store = library?.store else { return nil }
        return store.folder(for: job.id).appendingPathComponent("speakers.json")
    }

    /// 残した作業役の結果 (無い・壊れている時は nil)
    func savedSpeakers(for job: Job) -> DiarizationOutput? {
        guard let url = speakersFileURL(for: job), let data = try? Data(contentsOf: url) else { return nil }
        return DiarizationOutput.decode(data)
    }

    /// 作業役の結果を行に付ける (count が在れば、その数に分け直す)。job.transcript への代入は 1 回だけ
    func applySpeakers(_ output: DiarizationOutput, count: Int?, to job: Job) {
        guard var transcript = job.transcript else { return }
        clearSpeakersNote(job)
        let labels = count.map { SpeakerClustering.cluster(output.spans, count: $0) }
        let assignment = SpeakerAssign.assign(transcript.segments, spans: output.spans, labels: labels)
        guard transcript.setSpeakers(assignment, keepNames: false) else { return }
        job.transcript = transcript
    }

    /// 話者分離の仕事 (runPost から)。作業役を別のプロセスで起こし、終わったら行に付ける。
    /// 失敗・中止の時は、前の話者をそのまま残す
    func runSpeakers(for job: Job, flag: CancelFlag) async {
        job.postState = .running(.speakers, message: L("Separating speakers…"), progress: nil)
        if let reason = speakersBlockedReason(job) {
            job.postNote = reason
            return
        }
        guard let audio = job.url else { return }
        let count = job.speakerCountRequest
        let output = FileManager.default.temporaryDirectory
            .appendingPathComponent("kikimimi-speakers-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: output) }
        let arguments = DiarizeRunner.arguments(audio: audio, segmentation: diarizerStore.segmentationURL,
                                                embedding: diarizerStore.embeddingURL, output: output)
        // 進みは、1 % 変わった時だけ帯に出す (作業役は細かく出す)
        let shown = LockedBox<Int>()
        let outcome = await DiarizeRunner.run(arguments: arguments, output: output, cancel: flag) { fraction in
            let percent = Int(fraction * 100)
            guard shown.value != percent else { return }
            shown.value = percent
            Task { @MainActor in
                guard case .running(.speakers, _, _) = job.postState, job.postCancel === flag else { return }
                job.postState = .running(.speakers, message: L("Separating speakers %d%%", percent), progress: fraction)
            }
        }
        switch outcome {
        case .finished(let result):
            // 残す (話者の数を変える時に、作業役を起こさずに分け直す)。残せなくても、話者は付ける
            if let url = speakersFileURL(for: job), let data = try? result.encoded() {
                try? FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
                try? data.write(to: url, options: .atomic)
            }
            if result.spans.isEmpty {
                job.postNote = L("No speech was found for speaker separation. The previous speakers are kept.")
                return
            }
            applySpeakers(result, count: count, to: job)
        case .cancelled:
            job.postNote = L("Speaker separation was canceled. The previous speakers are kept.")
        case .crashed:
            job.postNote = L("Speaker separation stopped partway. The previous speakers are kept.") + " "
                + L("On macOS 14, the speech models sometimes stop like this; trying again often works.")
        case .failed(let reason):
            job.postNote = L("Could not separate speakers: %@", reason.isEmpty ? L("Unknown error") : reason)
        }
    }

    /// 前の話者分離の知らせ (中止・失敗・話が無い・始められない) が出ていれば消す。話者を直す・付け直すのが
    /// うまくいった時に呼ぶ (「前の話者のままです」が、話者を変えた後も残らないように)。ほかの仕事の知らせは消さない
    func clearSpeakersNote(_ job: Job) {
        if let note = job.postNote, Self.isSpeakersNote(note) { job.postNote = nil }
    }

    /// 話者分離の知らせか (文で見分ける。保存して読み直した知らせも見分けられる)
    static func isSpeakersNote(_ note: String) -> Bool {
        let fixed = [
            L("Speaker separation was canceled. The previous speakers are kept."),
            L("No speech was found for speaker separation. The previous speakers are kept."),
            L("Speakers can be separated after the transcription has finished."),
            L("The audio file of this result was not found, so speakers cannot be separated."),
            L("Download the speaker separation models first.")
        ]
        if fixed.contains(note) { return true }
        if note.hasPrefix(L("Speaker separation stopped partway. The previous speakers are kept.")) { return true }
        // 「分けられませんでした: 理由」は、理由の前と後ろの文で見分ける
        let marker = "\u{1}"
        let failed = L("Could not separate speakers: %@", marker).components(separatedBy: marker)
        guard failed.count == 2 else { return false }
        return note.count > failed[0].count + failed[1].count && note.hasPrefix(failed[0]) && note.hasSuffix(failed[1])
    }

    // MARK: 手で直す

    /// 話者を手で直せるか (話者分離の最中は直さない。終わった時に置き換わるため)
    func canEditSpeakers(_ job: Job) -> Bool {
        job.status == .done && job.transcript != nil && !isSeparatingSpeakers(job)
    }

    /// 話者の一覧 (シートと右クリックのメニュー): 番号・名前・行の数
    func speakerSummary(_ job: Job) -> [SpeakerSummary] {
        guard let transcript = job.transcript else { return [] }
        var lines = [Int](repeating: 0, count: transcript.speakerCount)
        for speaker in transcript.validSpeakers.values where speaker < lines.count { lines[speaker] += 1 }
        return lines.indices.map { SpeakerSummary(number: $0, name: transcript.speakerName($0), lines: lines[$0]) }
    }

    /// 話者 number の名前を変える (空なら既定の名前)
    @discardableResult
    func renameSpeaker(_ number: Int, to name: String, in job: Job) -> Bool {
        guard canEditSpeakers(job), var transcript = job.transcript, transcript.renameSpeaker(number, to: name) else { return false }
        job.transcript = transcript
        clearSpeakersNote(job)
        return true
    }

    /// 区間 ids の話者を number にする (nil で話者を外す)
    func setSpeaker(_ number: Int?, segments ids: [UUID], in job: Job) {
        guard canEditSpeakers(job), var transcript = job.transcript, transcript.setSpeaker(number, forSegments: ids) else { return }
        job.transcript = transcript
        clearSpeakersNote(job)
    }

    /// 新しい話者を作って、区間 ids に付ける
    func setNewSpeaker(segments ids: [UUID], in job: Job) {
        guard canEditSpeakers(job), var transcript = job.transcript, let number = transcript.addSpeaker() else { return }
        transcript.setSpeaker(number, forSegments: ids)
        job.transcript = transcript
        clearSpeakersNote(job)
    }

    /// 話者 from を into にまとめる
    func mergeSpeaker(_ from: Int, into: Int, in job: Job) {
        guard canEditSpeakers(job), var transcript = job.transcript, transcript.mergeSpeaker(from, into: into) else { return }
        job.transcript = transcript
        clearSpeakersNote(job)
    }

    /// 話者の印と名前を全部消す (残した speakers.json は残す。もう一度「話者の数を変える」で戻せる)
    func clearSpeakers(in job: Job) {
        guard canEditSpeakers(job), var transcript = job.transcript, transcript.clearSpeakers() else { return }
        job.transcript = transcript
        clearSpeakersNote(job)
    }
}

/// 話者の一覧の 1 行
struct SpeakerSummary: Identifiable, Equatable {
    let number: Int
    let name: String
    let lines: Int
    var id: Int { number }
}
