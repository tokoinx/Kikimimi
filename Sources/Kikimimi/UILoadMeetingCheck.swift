// オンライン会議の音の確認 (MEETING CHECK) と絵 44・45: 会議の録音 (マイク + この Mac の音)・この Mac の音だけ・
// マイクだけの録音を、アプリの道 (AppModel.toggleRecording → stopRecording → 保存 → 結果) で通す。
// 本物のマイクも、本物の画面収録も使わない (どちらも、決まった音を時刻つきで流す にせ物)。macOS の許可の窓も出さない。
// 録音の置き場は、確認の一時のフォルダ (本物の Recordings に書かない)。「システム設定を開く」は、本当には開かない。

import AppKit
import Foundation
import KikimimiCore

extension LoadRun {
    /// (a) 会議の録音 → 帯 → 止める → 結果の長さと、2 つの音が合う時刻に入っているか → (b) 保存した WAV →
    /// (g) 録音中に無効な物 → (c) Mac の音だけ → (d) 許可が無い → (e) Mac の音が途中で止まる → (f) マイクだけの録音が
    /// 入力と同じ → (h) 確認が作った物を全部消す、を見る。出力の行と、失敗したかを返す
    func meetingCheck(screenshots: URL?) async -> (lines: [String], failed: Bool) {
        Self.live("meeting check")
        var lines: [String] = []
        var failure: String?
        func step(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("MEETING: \(name): \(ok ? "ok" : "FAILED") (\(detail))")
            if !ok, failure == nil { failure = name }
        }
        let fm = FileManager.default
        let scratch = fm.temporaryDirectory.appendingPathComponent("kikimimi-ui-load-meeting-\(UUID().uuidString)", isDirectory: true)
        let recordings = scratch.appendingPathComponent("Recordings", isDirectory: true)
        let selectedBefore = model.selectedJob
        let jobIDsBefore = Set(model.jobs.map(\.id))
        let livePreviewBefore = model.livePreview
        let makeMicrophoneBefore = model.makeMicrophone
        let makeSystemAudioBefore = model.makeSystemAudio
        let openSettingsBefore = model.openScreenCaptureSettingsAction
        var made: [Job] = []
        var settingsOpened = 0
        // 本物の置き場・本物の取り込みに触らないようにする
        model.recordingsDirectoryOverride = recordings
        model.openScreenCaptureSettingsAction = { settingsOpened += 1 }
        // 録音の結果は、文字起こしを始めずに止めておく (確認の終わりに一覧から外す)
        model.recordedJobHook = { job in
            job.status = .cancelled
            made.append(job)
        }
        // プレビュー (Whisper) は走らせない (混ぜた音の直近 12 秒は、係から直に見る)
        model.livePreview = false
        defer {
            if model.isRecording { Task { await model.toggleRecording() } }
            model.recordedJobHook = nil
            model.recordingsDirectoryOverride = nil
            model.makeMicrophone = makeMicrophoneBefore
            model.makeSystemAudio = makeSystemAudioBefore
            model.openScreenCaptureSettingsAction = openSettingsBefore
            model.errorMessage = nil
            model.showsScreenCaptureSettingsButton = false
            if model.livePreview != livePreviewBefore { model.livePreview = livePreviewBefore }
            model.jobs.removeAll { !jobIDsBefore.contains($0.id) }
            try? fm.removeItem(at: scratch)
            model.select(selectedBefore)
        }
        let rate = LiveRecorder.sampleRate
        let mic440 = Self.tone(440, seconds: 3)
        let system880 = Self.tone(880, seconds: 3)
        var microphones: [LiveRecorder] = []
        func useFakes(microphone: [Float], system: FakeSystemAudioSource) {
            model.makeMicrophone = {
                let recorder = LiveRecorder(testFeed: microphone)
                microphones.append(recorder)
                return recorder
            }
            model.makeSystemAudio = { system }
        }
        model.errorMessage = nil
        await settle()

        // (a) 会議の録音: マイク (440 Hz、0〜3 秒) と Mac の音 (880 Hz、0.5〜3.5 秒)
        let meetingSystem = FakeSystemAudioSource(samples: system880, startsAt: 0.5)
        useFakes(microphone: mic440, system: meetingSystem)
        await model.toggleRecording(.meeting)
        let started = model.isRecording && model.recordingKind == .meeting
        await UILoadSelfTest.sleep(1.3)
        await settle()
        let recent = model.recorder?.recentSamples(seconds: 12).count ?? 0
        let bandTitle = model.recordingKind == .meeting && model.recordingNotice == nil
        // 絵 44: 会議を録っている時の帯
        if let screenshots, let window = MainWindow.all().first(where: { $0.isVisible }) {
            Self.live("scene 44: meeting recording")
            try? fm.createDirectory(at: screenshots, withIntermediateDirectories: true)
            lines.append(shot("44-meeting-recording", in: window, to: screenshots))
        }
        // (g) 録音中は、前と同じ物が無効 (読み込み・やり直す・ゴミ箱)
        let dropped = model.importDropped([scratch.appendingPathComponent("x.wav")])
        let redo = model.canRedo(donePlain)
        model.requestDelete(donePlain)
        let deleteAsked = model.pendingDeleteJobID != nil
        model.pendingDeleteJobID = nil
        step("while recording, opening, redoing and moving to the Trash are off",
             !dropped && !redo && !deleteAsked,
             "import \(dropped), redo \(redo), delete asked \(deleteAsked)")
        await UILoadSelfTest.sleep(2.6)
        await model.toggleRecording()
        await settle()
        let meetingJob = made.last
        let samples = meetingJob?.samples ?? []
        let length = Double(samples.count) / rate
        let early440 = Self.strength(samples, 440, from: 0.1, to: 0.4)
        let early880 = Self.strength(samples, 880, from: 0.1, to: 0.4)
        let both440 = Self.strength(samples, 440, from: 1.0, to: 2.5)
        let both880 = Self.strength(samples, 880, from: 1.0, to: 2.5)
        let late440 = Self.strength(samples, 440, from: 3.1, to: 3.4)
        let late880 = Self.strength(samples, 880, from: 3.1, to: 3.4)
        let microphoneStarted = microphones.last?.isRunning == false && microphones.count == 1
        step("a meeting recording mixes the microphone and this Mac’s sound at the right times",
             started && bandTitle && recent > 0 && made.count == 1 && abs(length - 3.5) < 0.1
                && early440 > 0.2 && early880 < 0.05 && both440 > 0.2 && both880 > 0.2 && late440 < 0.05 && late880 > 0.2
                && !model.isRecording && model.recordingKind == nil && microphoneStarted && meetingSystem.stops >= 1,
             "started \(started), band \(bandTitle), recent \(recent) samples, results \(made.count), length "
                + String(format: "%.2f s (expected 3.50), 440/880 Hz at 0.1–0.4 s %.2f/%.2f, 1.0–2.5 s %.2f/%.2f, 3.1–3.4 s %.2f/%.2f",
                         length, early440, early880, both440, both880, late440, late880)
                + ", microphone made \(microphones.count), system stopped \(meetingSystem.stops)")

        // (b) 保存した WAV を読み直すと、同じ音 (16 ビットに丸めた分だけ違う)
        var wavOK = false
        var wavDetail = "no file"
        if let url = meetingJob?.url, let data = try? Data(contentsOf: url), let decoded = try? WAV.decode(data) {
            let difference = zip(decoded.samples, samples).map { abs($0 - $1) }.max() ?? 0
            wavOK = decoded.sampleRate == Int(rate) && decoded.samples.count == samples.count && difference < 0.0001
                && url.path.hasPrefix(recordings.path)
            wavDetail = "\(decoded.samples.count) samples at \(decoded.sampleRate) Hz, largest difference "
                + String(format: "%.5f", difference) + ", in the check folder \(url.path.hasPrefix(recordings.path))"
        }
        step("the saved WAV reads back the same", wavOK, wavDetail)

        // (c) この Mac の音だけ (880 Hz、0.3〜2.3 秒)
        microphones = []
        let onlySystem = FakeSystemAudioSource(samples: Self.tone(880, seconds: 2), startsAt: 0.3)
        useFakes(microphone: mic440, system: onlySystem)
        await model.toggleRecording(.systemOnly)
        let onlyStarted = model.isRecording && model.recordingKind == .systemOnly
        await UILoadSelfTest.sleep(2.6)
        await model.toggleRecording()
        await settle()
        let onlySamples = made.count == 2 ? (made.last?.samples ?? []) : []
        let onlyLength = Double(onlySamples.count) / rate
        let onlyStart880 = Self.strength(onlySamples, 880, from: 0.0, to: 0.25)
        let onlyMiddle880 = Self.strength(onlySamples, 880, from: 0.8, to: 2.0)
        let onlyMiddle440 = Self.strength(onlySamples, 440, from: 0.8, to: 2.0)
        step("recording only this Mac’s sound",
             onlyStarted && abs(onlyLength - 2.3) < 0.1 && onlyStart880 < 0.05 && onlyMiddle880 > 0.2 && onlyMiddle440 < 0.05
                && microphones.isEmpty,
             "started \(onlyStarted), length " + String(format: "%.2f s (expected 2.30), 880 Hz at 0–0.25 s %.2f, 0.8–2.0 s %.2f, 440 Hz %.2f",
                                                         onlyLength, onlyStart880, onlyMiddle880, onlyMiddle440)
                + ", microphones made \(microphones.count)")

        // (c2) Mac の音の時刻が、別の時計の物 (約 11 日先) でも、録音は何日ぶんにもならず、流した長さに近い
        //      (時計の差を 1 度だけ測り、後は時刻の間隔を信じる。RecordingStamp)
        //      6 つめのバッファを、わざと 0.15 秒遅れて渡す。2026-12-08 の CI の混んだ Mac では、前の決まり
        //      (バッファごとに届いた時を使う) で、遅れた分の無音が入って録音が伸び、ここが落ちた。音の中に無音が無い事を見る
        let skewed = FakeSystemAudioSource(samples: Self.tone(880, seconds: 1.5), startsAt: 0.3, stampOffset: 1_000_000,
                                           lateChunks: [5: 0.15])
        useFakes(microphone: mic440, system: skewed)
        await model.toggleRecording(.systemOnly)
        let skewedStarted = model.isRecording && model.recordingKind == .systemOnly
        await UILoadSelfTest.sleep(2.0)
        await model.toggleRecording()
        await settle()
        let skewedSamples = made.count == 3 ? (made.last?.samples ?? []) : []
        let skewedLength = Double(skewedSamples.count) / rate
        let skewedHead = Double(Self.firstSound(skewedSamples) ?? 0) / rate
        let skewedSilence = Self.longestSilence(skewedSamples)
        let skewed880 = Self.strength(skewedSamples, 880, from: skewedHead + 0.3, to: skewedHead + 1.2)
        step("this Mac’s sound with time stamps on another clock (11 days ahead) still records about the time played",
             skewedStarted && abs(skewedLength - 1.8) < 0.5 && skewedSilence < 160 && skewed880 > 0.25 && microphones.isEmpty,
             "started \(skewedStarted), length " + String(format: "%.2f s (expected 1.80 ± 0.50)", skewedLength)
                + ", one buffer handed over 150 ms late, longest silence inside the sound "
                + String(format: "%.0f ms, 880 Hz at 0.3–1.2 s of the sound %.2f", Double(skewedSilence) / rate * 1000, skewed880)
                + ", microphones made \(microphones.count)")

        // (d) 許可が無い: 始まらず (マイクだけでも始めない)、知らせと「システム設定を開く」が出る
        microphones = []
        let denied = FakeSystemAudioSource(samples: system880, denies: true)
        useFakes(microphone: mic440, system: denied)
        let madeBefore = made.count
        await model.toggleRecording(.meeting)
        await settle()
        let notice = model.errorMessage
        let deniedOK = !model.isRecording && notice == SystemAudioError.permissionDenied.localizedDescription
            && model.showsScreenCaptureSettingsButton && microphones.allSatisfy { !$0.isRunning } && made.count == madeBefore
        // 絵 45: 許可が無い時の知らせ
        if let screenshots, let window = MainWindow.all().first(where: { $0.isVisible }) {
            Self.live("scene 45: meeting permission")
            await UILoadSelfTest.sleep(0.6)
            await settle()
            lines.append(shot("45-meeting-permission", in: window.attachedSheet ?? window, to: screenshots))
        }
        model.openScreenCaptureSettings()
        step("without permission, recording does not start and the notice offers System Settings",
             deniedOK && settingsOpened == 1 && denied.starts == 1,
             "recording \(model.isRecording), notice \(notice == nil ? "none" : "shown"), settings button "
                + "\(model.showsScreenCaptureSettingsButton), microphone running \(microphones.contains { $0.isRunning }), "
                + "results \(made.count - madeBefore), settings opened \(settingsOpened) (not really)")
        model.errorMessage = nil
        model.showsScreenCaptureSettingsButton = false
        await settle()
        await UILoadSelfTest.sleep(0.6)

        // (e) Mac の音が 1.5 秒で止まる: 録音は続き、帯に知らせが出て、止めた時にそこまでの音が残る
        microphones = []
        let stopping = FakeSystemAudioSource(samples: system880, startsAt: 0.5, stopsAt: 1.5)
        useFakes(microphone: mic440, system: stopping)
        await model.toggleRecording(.meeting)
        await UILoadSelfTest.sleep(2.2)
        let stillRecording = model.isRecording
        let bandNotice = model.recordingNotice == L("This Mac’s sound stopped partway. The microphone is still being recorded.")
        // 知らせが出ている所を、窓の中身の見張りにも見せる (録音中は時計が動くので、settle() で落ち着くのは待たない)
        LayoutWatch.look(fitting: true, scene: "meeting: the notice that this Mac’s sound stopped")
        await UILoadSelfTest.sleep(1.1)
        await model.toggleRecording()
        await settle()
        let cutSamples = made.count == madeBefore + 1 ? (made.last?.samples ?? []) : []
        let cutLength = Double(cutSamples.count) / rate
        let cut880 = Self.strength(cutSamples, 880, from: 0.6, to: 1.4)
        let after880 = Self.strength(cutSamples, 880, from: 1.7, to: 2.9)
        let after440 = Self.strength(cutSamples, 440, from: 1.7, to: 2.9)
        step("when this Mac’s sound stops partway, the microphone goes on and the sound so far is kept",
             stillRecording && bandNotice && abs(cutLength - 3.0) < 0.1 && cut880 > 0.2 && after880 < 0.05 && after440 > 0.2
                && model.recordingNotice == nil,
             "still recording \(stillRecording), notice \(bandNotice), length "
                + String(format: "%.2f s (expected 3.00), 880 Hz at 0.6–1.4 s %.2f, 1.7–2.9 s %.2f, 440 Hz at 1.7–2.9 s %.2f",
                         cutLength, cut880, after880, after440))

        // (f) マイクだけの録音は、前の道のまま: 入力と同じサンプルが出る
        microphones = []
        let pattern: [Float] = (0..<Int(rate)).map { Float(($0 * 37) % 200 - 100) / 400 }
        let untouched = FakeSystemAudioSource(samples: system880)
        useFakes(microphone: pattern, system: untouched)
        await model.toggleRecording(.microphone)
        let micKind = model.recordingKind == .microphone
        await UILoadSelfTest.sleep(1.4)
        await model.toggleRecording()
        await settle()
        let micSamples = made.count == madeBefore + 2 ? (made.last?.samples ?? []) : []
        step("a microphone-only recording gives the same samples as its input",
             micKind && micSamples == pattern && untouched.starts == 0 && microphones.count == 1,
             "kind \(micKind), samples \(micSamples.count) (expected \(pattern.count)), same \(micSamples == pattern), "
                + "this Mac’s sound started \(untouched.starts)")

        // (h) 確認が作った物を全部消す (結果・録音のファイル・一時のフォルダ)
        model.jobs.removeAll { !jobIDsBefore.contains($0.id) }
        try? fm.removeItem(at: scratch)
        let leftJobs = model.jobs.filter { !jobIDsBefore.contains($0.id) }.count
        step("everything the check made is removed",
             leftJobs == 0 && !fm.fileExists(atPath: scratch.path) && made.count == 5,
             "results left \(leftJobs), folder left \(fm.fileExists(atPath: scratch.path)), recordings made \(made.count)")
        return (lines + [failure.map { "MEETING CHECK FAILED: \($0)" } ?? "MEETING CHECK OK"], failure != nil)
    }

    /// 決まった高さの音 (16 kHz、強さ 0.3)
    static func tone(_ hertz: Double, seconds: Double) -> [Float] {
        let rate = LiveRecorder.sampleRate
        return (0..<Int(seconds * rate)).map { Float(0.3 * sin(2 * Double.pi * hertz * Double($0) / rate)) }
    }

    /// 初めの 0 でないサンプルの位置 (音が 1 つも無ければ nil)
    static func firstSound(_ samples: [Float]) -> Int? {
        samples.firstIndex { $0 != 0 }
    }

    /// 初めの 0 でないサンプルから終わりの 0 でないサンプルまでの間で、ちょうど 0 が続く最も長い数。
    /// 音が 1 つも無ければ、全体の長さを返す (確かめが落ちる側に倒す)
    static func longestSilence(_ samples: [Float]) -> Int {
        guard let first = firstSound(samples), let last = samples.lastIndex(where: { $0 != 0 }) else { return samples.count }
        var longest = 0
        var run = 0
        for i in first...last {
            if samples[i] == 0 {
                run += 1
                longest = max(longest, run)
            } else {
                run = 0
            }
        }
        return longest
    }

    /// samples の from〜to 秒の、hertz の音の強さ (Goertzel。正弦波なら、その振幅)
    static func strength(_ samples: [Float], _ hertz: Double, from: Double, to: Double) -> Double {
        let rate = LiveRecorder.sampleRate
        let start = max(0, Int(from * rate))
        let end = min(samples.count, Int(to * rate))
        guard end > start else { return 0 }
        let coefficient = 2 * cos(2 * Double.pi * hertz / rate)
        var previous = 0.0
        var beforePrevious = 0.0
        for i in start..<end {
            let value = Double(samples[i]) + coefficient * previous - beforePrevious
            beforePrevious = previous
            previous = value
        }
        let power = previous * previous + beforePrevious * beforePrevious - coefficient * previous * beforePrevious
        return 2 * power.squareRoot() / Double(end - start)
    }
}
