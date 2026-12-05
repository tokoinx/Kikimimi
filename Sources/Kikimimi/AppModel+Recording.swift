// 録音の所: 録音を始める・止める・保存する。

import Foundation
import KikimimiCore
import KikimimiWhisper

extension AppModel {
    // MARK: 録音
    func toggleRecording() async {
        if isRecording {
            stopRecording()
        } else {
            await startRecording()
        }
    }

    /// 録音を始める (録音中なら止める)。kind は録る物 (マイク・会議・この Mac の音だけ)。毎回選び、覚えない
    func toggleRecording(_ kind: RecordingKind) async {
        if isRecording {
            stopRecording()
        } else {
            await startRecording(kind)
        }
    }

    /// 「システム設定を開く」(Mac の音の許可が無い時の知らせのボタン)
    func openScreenCaptureSettings() {
        openScreenCaptureSettingsAction()
    }

    private func startRecording(_ kind: RecordingKind = .microphone) async {
        // チャットの声でのやりとりは、切にする (マイクを同時に 2 つ動かさない)
        chat.voice.turnOff()
        let session: any RecordingSession
        if kind == .microphone {
            let recorder = makeMicrophone()
            recorder.onLevel = { [weak self] level in
                self?.recordingLevel = level
            }
            recorder.onInterrupted = { [weak self] error in
                guard let self else { return }
                self.stopRecording()
                self.errorMessage = L("Recording stopped because the input device changed. The recording so far will be transcribed. (%@)", error.localizedDescription)
            }
            do {
                try await recorder.start()
            } catch {
                errorMessage = error.localizedDescription
                return
            }
            session = recorder
        } else {
            guard let meeting = await startMeetingRecorder(kind) else { return }
            session = meeting
        }
        self.recorder = session
        recordingKind = kind
        recordingNotice = nil
        // 録音を始めたら、練習の続きは終わりにする
        practice.stop()
        isRecording = true
        recordingStartedAt = Date()
        livePreviewText = ""

        // プレビューのために、取得済みならモデルを先に読み込んでおく (メモリの少ない Mac では LLM を先に手放す)
        let spec = currentModel
        if MemoryBudget.isTight {
            pausePostTasksForRecording()
            llm.unload()
        }
        if store.isInstalled(spec) {
            let path = store.url(for: spec).path
            Task { try? await service.preload(modelPath: path) }
        }
        previewTask = Task { [weak self] in
            await self?.previewLoop()
        }
    }

    private func previewLoop() async {
        while isRecording, !Task.isCancelled {
            try? await Task.sleep(for: .seconds(2))
            guard isRecording, livePreview, let recorder else { continue }
            // 会議の録音では、混ぜた音の直近 12 秒
            let window = recorder.recentSamples(seconds: 12)
            guard window.count >= Int(LiveRecorder.sampleRate) else { continue }
            let spec = currentModel
            guard store.isInstalled(spec) else { continue }
            let candidates = Languages.candidates(for: languageCode) ?? []
            let options = WhisperOptions(
                language: candidates.first ?? languageCode,
                languageCandidates: candidates,
                useBeamSearch: false,
                singleSegment: true,
                noTimestamps: true,
                filterHallucinations: true
            )
            if let text = await service.preview(samples: window, modelPath: store.url(for: spec).path, options: options),
               isRecording, !text.isEmpty {
                livePreviewText = text
            }
        }
    }

    /// 会議の録音 (マイク + この Mac の音) か、この Mac の音だけの録音を始める。始められなければ nil (知らせを出す)。
    /// Mac の音の許可が無い時は、マイクだけで始めてしまわない
    private func startMeetingRecorder(_ kind: RecordingKind) async -> MeetingRecorder? {
        // 始める操作が、続けて 2 回届いても、2 つめは始めない (取り込みの用意を待つ間に押された時)
        guard !isStartingRecording else { return nil }
        isStartingRecording = true
        defer { isStartingRecording = false }
        let meeting = MeetingRecorder(kind: kind, microphone: kind == .meeting ? makeMicrophone() : nil,
                                      system: makeSystemAudio())
        meeting.onLevel = { [weak self] level in
            self?.recordingLevel = level
        }
        meeting.onMicrophoneInterrupted = { [weak self] error in
            guard let self else { return }
            self.stopRecording()
            self.errorMessage = L("Recording stopped because the input device changed. The recording so far will be transcribed. (%@)", error.localizedDescription)
        }
        meeting.onSystemInterrupted = { [weak self] error in
            guard let self, self.recorder === meeting else { return }
            if kind == .systemOnly {
                // 録る物が無くなった: そこまでの音を文字起こしする
                self.stopRecording()
                self.errorMessage = L("Recording stopped because this Mac’s sound stopped. The recording so far will be transcribed. (%@)", error.localizedDescription)
            } else {
                self.recordingNotice = L("This Mac’s sound stopped partway. The microphone is still being recorded.")
            }
        }
        do {
            try await meeting.start()
        } catch SystemAudioError.permissionDenied {
            errorMessage = SystemAudioError.permissionDenied.localizedDescription
            showsScreenCaptureSettingsButton = true
            return nil
        } catch {
            errorMessage = error.localizedDescription
            return nil
        }
        return meeting
    }

    private func stopRecording() {
        guard let recorder else { return }
        previewTask?.cancel()
        previewTask = nil
        let samples = recorder.stop()
        self.recorder = nil
        isRecording = false
        recordingLevel = 0
        livePreviewText = ""
        recordingKind = nil
        recordingNotice = nil
        let started = recordingStartedAt ?? Date()
        recordingStartedAt = nil
        // 録音中に止めておいた監査・翻訳 (メモリの少ない Mac) を続ける
        defer { ensureWorker() }

        guard samples.count >= Int(LiveRecorder.sampleRate / 2) else {
            errorMessage = L("The recording is too short (under 0.5 seconds).")
            return
        }
        let url = try? saveRecording(samples, startedAt: started)
        let job = Job(name: L("Recording %@", Self.displayStamp.string(from: started)), url: url, isRecording: true, samples: samples)
        adopt(job)
        select(job)
        recordedJobHook?(job)
        ensureWorker()
    }

    /// 録音を置くフォルダ (モデルのフォルダのとなり: ~/Library/Application Support/Kikimimi/Recordings)
    var recordingsDirectory: URL {
        if let recordingsDirectoryOverride { return recordingsDirectoryOverride }
        return store.directory.deletingLastPathComponent().appendingPathComponent("Recordings", isDirectory: true)
    }

    private func saveRecording(_ samples: [Float], startedAt: Date) throws -> URL {
        let dir = recordingsDirectory
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        let url = dir.appendingPathComponent("録音-\(Self.fileStamp.string(from: startedAt)).wav") // l10n: keep (保存するファイルの名前)
        try WAV.encode(samples: samples, sampleRate: Int(LiveRecorder.sampleRate)).write(to: url)
        return url
    }

    private static let displayStamp: DateFormatter = {
        let f = DateFormatter()
        // 数だけの書式なので、言語に左右されない形にする (見た目は ja_JP の時と同じ)
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "M/d HH:mm"
        return f
    }()

    private static let fileStamp: DateFormatter = {
        let f = DateFormatter()
        f.locale = Locale(identifier: "en_US_POSIX")
        f.dateFormat = "yyyyMMdd-HHmmss"
        return f
    }()

    /// メモリの少ない Mac で録音を始めるとき: 動いている監査・翻訳を止めて順番待ちの先頭に戻す
    /// (LLM を手放してから Whisper を読み込む。訳せた所・監査で見終えた所までの結果は残る。録音を止めると再開する:
    /// 翻訳は残りだけを訳し、監査は始めから見直す)
    private func pausePostTasksForRecording() {
        guard MemoryBudget.isTight else { return }
        for job in jobs {
            guard let task = job.postState.task else { continue }
            if !job.postQueue.contains(task) { job.postQueue.insert(task, at: 0) }
            job.pausedForRecording = true
            job.postCancel.set()
        }
    }
}
