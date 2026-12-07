// チャットの LLM に見せる、アプリの今の状態 (ChatAppState) を、今のモデル・結果・仕事から作る。
// 文にするのは Core (ChatAppState.text)。ここは値を集めるだけ (メインで読む)

import Foundation
import KikimimiCore

extension AppModel {
    /// 今の状態。`lastActions` は、前の回の動作の結果 (英語の短い文。3 つまで)。
    /// 結果は新しい順に 8 つまで (番号 1〜8)。番号から結果の ID への表は `chatResultNumbers()` が同じ順で返す
    func chatAppState(lastActions: [String]) -> ChatAppState {
        let whisper = ModelCatalog.all.map { spec -> ChatAppState.Model in
            let availability = availability(of: spec)
            return ChatAppState.Model(id: spec.id, name: spec.englishProductName,
                                      downloaded: availability == .installed, sizeMB: spec.approxMB,
                                      downloadingPercent: Self.percent(availability))
        }
        let llms = LLMCatalog.all.map { spec -> ChatAppState.Model in
            let availability = llmAvailability(of: spec)
            return ChatAppState.Model(id: spec.id, name: spec.englishName, downloaded: availability == .installed,
                                      sizeMB: spec.approxMB, downloadingPercent: Self.percent(availability),
                                      recommendedMemoryGB: spec.recommendedMemoryGB)
        }
        let speakers = ChatAppState.SpeakerModel(downloaded: isDiarizerInstalled,
                                                 downloadingPercent: diarizerDownload.map { Int(($0 * 100).rounded()) })
        let ordered = chatOrderedJobs()
        let listed = Array(ordered.prefix(ChatAppState.maxResults))
        let open = selectedJob
        let results = listed.map { chatResult($0, isOpen: $0.id == open?.id) }
        let outside = open.flatMap { job in listed.contains { $0.id == job.id } ? nil : chatResult(job, isOpen: true) }
        return ChatAppState(transcriptionModels: whisper, transcriptionInUse: modelID, llms: llms, importedLLMs: customLLMFiles,
                            auditLLM: llmModelID, chatLLM: chatLLMModelID.isEmpty ? nil : chatLLMModelID,
                            speakers: speakers, memoryGB: MemoryBudget.physicalGB, libraryCount: jobs.count,
                            results: results, openResultOutside: outside, busy: chatBusy(), lastTurn: lastActions,
                            blockedSettings: chatBlockedSettings())
    }

    /// 状況の文の番号 (1〜8) の順の、結果の ID (この回の「番号 → ID」の表)
    func chatResultNumbers() -> [UUID] {
        chatOrderedJobs().prefix(ChatAppState.maxResults).map(\.id)
    }

    /// 新しい順の結果
    private func chatOrderedJobs() -> [Job] {
        jobs.sorted { $0.createdAt > $1.createdAt }
    }

    private func chatResult(_ job: Job, isOpen: Bool) -> ChatAppState.Result {
        let transcript = job.transcript
        let status: ChatAppState.ResultStatus
        switch job.status {
        case .done: status = .done
        case .running: status = .transcribing(percent: Int((job.progress * 100).rounded()))
        case .queued: status = .waiting
        case .failed, .cancelled: status = .failed
        }
        let language = (transcript?.language ?? job.languageCode).map(Self.englishLanguageName)
        // 訳の言語は、訳が本当に在る時だけ (訳し直しを止めた・失敗した結果は、言語だけが入っていて訳が無い事が在る)
        return ChatAppState.Result(title: job.name, durationSeconds: transcript?.duration, language: language,
                                   lineCount: transcript?.segments.count ?? 0,
                                   translatedInto: transcript.flatMap { $0.hasTranslation ? $0.translationLanguage : nil }.map(TranslationTarget.englishName(for:)),
                                   hasSummary: job.hasOutline, hasMinutes: job.hasMinutes, status: status, isOpen: isOpen)
    }

    /// 今している事 (英語の短い文)
    private func chatBusy() -> [String] {
        var busy: [String] = []
        if isRecording {
            busy.append("recording (" + (recordingKind?.rawValue ?? RecordingKind.microphone.rawValue) + ")")
        }
        for job in jobs where job.status == .running {
            busy.append("transcribing \"\(ChatAppState.clean(job.name))\" (\(Int((job.progress * 100).rounded()))%)")
        }
        for job in jobs {
            if case .running(let task, _, _) = job.postState {
                busy.append("\(Self.taskName(task)) of \"\(ChatAppState.clean(job.name))\"")
            }
        }
        let downloading = downloads.keys.sorted() + llmDownloads.keys.sorted() + (diarizerDownload == nil ? [] : [ChatActions.speakersID])
        if !downloading.isEmpty { busy.append("downloading " + downloading.joined(separator: ", ")) }
        return busy
    }

    /// 今は変えられない設定と、その訳 (英語)
    private func chatBlockedSettings() -> [ChatAppState.BlockedSetting] {
        chatCatalog.compactMap { item in
            guard let key = SettingKey(rawValue: item.key), let reason = unavailableReason(for: key) else { return nil }
            switch reason {
            case .needsOn(let other): return ChatAppState.BlockedSetting(key: item.key, reason: "turn on \(other.rawValue) first")
            case .noAdapter: return ChatAppState.BlockedSetting(key: item.key, reason: "no adapter is added")
            default: return ChatAppState.BlockedSetting(key: item.key, reason: "not available now")
            }
        }
    }

    private static func percent(_ availability: ModelAvailability) -> Int? {
        if case .downloading(let fraction) = availability { return Int((fraction * 100).rounded()) }
        return nil
    }

    /// 言語の英語の名前 (13 言語は名前、ほかは符号のまま)
    private static func englishLanguageName(_ code: String) -> String {
        TranslationTarget.all.contains(code.lowercased()) ? TranslationTarget.englishName(for: code) : code
    }

    private static func taskName(_ task: PostTask) -> String {
        switch task {
        case .audit: return "auditing"
        case .translate, .translateLines: return "translating"
        case .summarize: return "summarizing"
        case .minutes: return "writing minutes"
        case .speakers: return "separating speakers"
        }
    }
}
