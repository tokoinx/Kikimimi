// チャットの声でのやりとりの確認 (VOICE CHECK) と絵 46・47: マイクのボタンで聞き始め、黙ると送り、答えを文ごとに読み上げ、
// 読み終えたら、また聞く道を、アプリの部品 (ChatController・ChatVoiceController) で通す。
// 本物のマイクも、本物の読み上げの音も、本物の Whisper も使わない (決まった音を流す にせ物のマイク・にせ物の聞き取り・
// 音を出さない にせ物の読み上げ)。macOS の許可の窓も出さない。答えは selfTestReply (LLM を呼ばない)。

import AppKit
import Foundation
import KikimimiCore

extension LoadRun {
    /// 出力の行と、失敗したかを返す
    func voiceCheck(screenshots: URL?) async -> (lines: [String], failed: Bool) {
        Self.live("voice check")
        var lines: [String] = []
        var failure: String?
        func step(_ name: String, _ ok: Bool, _ detail: String) {
            lines.append("VOICE: \(name): \(ok ? "ok" : "FAILED") (\(detail))")
            if !ok, failure == nil { failure = name }
        }
        let chat = model.chat
        let voice = chat.voice
        let fm = FileManager.default
        let scratch = fm.temporaryDirectory.appendingPathComponent("kikimimi-ui-load-voice-\(UUID().uuidString)", isDirectory: true)
        let jobIDsBefore = Set(model.jobs.map(\.id))
        let selectedBefore = model.selectedJob
        let makeMicrophoneBefore = model.makeMicrophone
        let livePreviewBefore = model.livePreview

        // にせ物: マイクは、決まった音を順に流す (声の代わりの音 1 秒の前後に無音)。尽きたら無音
        let rate = LiveRecorder.sampleRate
        let speech = [Float](repeating: 0, count: Int(rate * 0.5)) + Self.tone(440, seconds: 1)
            + [Float](repeating: 0, count: Int(rate * 2.5))
        let quiet = [Float](repeating: 0, count: Int(rate * 4))
        var feeds: [[Float]] = []
        var microphonesMade = 0
        voice.makeMicrophone = {
            microphonesMade += 1
            let feed = feeds.isEmpty ? quiet : feeds.removeFirst()
            return LiveRecorder(testFeed: feed)
        }
        // にせ物の聞き取り: 決めた文を順に返す
        var heard: [String] = []
        var heardCalls = 0
        voice.transcribe = { _ in
            heardCalls += 1
            return heard.isEmpty ? "" : heard.removeFirst()
        }
        let speaker = FakeSpeechOutput(seconds: 0.3)
        voice.speaker = speaker
        voice.noSpeechLimit = 1.5
        chat.selfTestReset()
        let vadKey = SettingKey.useVAD.rawValue
        let reply = "First, open the settings window. [[set \(vadKey)=off]]Then **turn on** the switch in the list. "
            + "Finally, check the result again."
        chat.selfTestReply = reply
        defer {
            voice.selfTestRestore()
            chat.selfTestReset()
            model.makeMicrophone = makeMicrophoneBefore
            model.recordedJobHook = nil
            model.recordingsDirectoryOverride = nil
            model.errorMessage = nil
            if model.livePreview != livePreviewBefore { model.livePreview = livePreviewBefore }
            model.jobs.removeAll { !jobIDsBefore.contains($0.id) }
            try? fm.removeItem(at: scratch)
            model.select(selectedBefore)
            for window in ChatWindow.all() { window.close() }
        }

        // 1. 窓を開け、マイクのボタンが押せる
        AppDelegate.shared?.openChatWindow?()
        var window: NSWindow?
        for _ in 0..<40 {
            if let found = ChatWindow.all().first(where: { $0.isVisible }) {
                window = found
                break
            }
            await UILoadSelfTest.sleep(0.25)
        }
        if let window {
            var frame = window.frame
            frame.origin.y += frame.height - 640
            frame.size = CGSize(width: 480, height: 640)
            window.setFrame(frame, display: true)
            window.makeKeyAndOrderFront(nil)
        }
        await settle()
        step("the microphone button can be pressed", window != nil && voice.unavailableReason == nil && voice.state == .off,
             "window \(window != nil), reason \(voice.unavailableReason ?? "none"), state \(voice.state)")

        // 2. 聞き始め → 黙ると自動で止めて、聞き取った文を、利用者の発言として送る (打ちかけの下書きは残す)
        feeds = [speech, quiet]
        heard = ["How do I turn the switch on?"]
        speaker.seconds = 1.2
        chat.draft = "half-typed"
        let messagesBefore = chat.messages.count
        await voice.toggle()
        let listening = voice.state == .listening
        await UILoadSelfTest.sleep(0.8)
        await settle()
        if let window, let screenshots, voice.state == .listening {
            Self.live("scene 46: voice listening")
            lines.append(shot("46-voice-listening", in: window, to: screenshots))
        }
        let sent = await waitUntil(8) { chat.messages.count >= messagesBefore + 1 }
        let user = chat.messages.count > messagesBefore ? chat.messages[messagesBefore] : nil
        step("listening starts, stops after the silence, and sends the heard text as the user's message",
             listening && sent && user?.role == .user && user?.text == "How do I turn the switch on?" && chat.draft == "half-typed",
             "listening \(listening), sent \(sent), role \(user.map { "\($0.role)" } ?? "none"), "
                + "text \(user.map { MonkeyRun.show($0.text) } ?? "none"), draft kept \(chat.draft == "half-typed")")

        // 3. 答えは、文ごとに読み上げへ渡り、印と記号が入っていない (絵 47: 読み上げている帯)
        let speaking = await waitUntil(5) { voice.state == .speaking }
        await settle()
        if let window, let screenshots, voice.state == .speaking {
            Self.live("scene 47: voice speaking")
            lines.append(shot("47-voice-speaking", in: window, to: screenshots))
        }
        let spoken = speaker.spoken.map(\.text)
        let expected = ["First, open the settings window.", "Then turn on the switch in the list.", "Finally, check the result again."]
        let clean = spoken.allSatisfy { !$0.contains("[[") && !$0.contains("*") && !$0.contains(vadKey) }
        step("the answer is read sentence by sentence, without the action marks and the ** marks",
             speaking && spoken == expected && clean,
             "speaking \(speaking), sentences \(spoken.count) \(spoken.map { MonkeyRun.show($0) }.joined(separator: " / "))")

        // 4. 読み終えると、また聞き始める。何も話さないまま (確認では 1.5 秒) → 切
        let again = await waitUntil(6) { voice.state == .listening && !speaker.isSpeaking }
        let off = await waitUntil(6) { voice.state == .off }
        step("after reading it listens again, and turns off when nothing is said",
             again && off && voice.notice == L("Nothing was said, so talking by voice was turned off.")
                && chat.messages.count == messagesBefore + 2,
             "listened again \(again), off \(off), notice \(voice.notice.map { MonkeyRun.show($0) } ?? "none"), "
                + "messages \(chat.messages.count - messagesBefore)")
        chat.draft = ""

        // 5. 「やめる」: 送らずに切
        feeds = [speech]
        heard = ["This must not be sent."]
        let beforeCancel = chat.messages.count
        let heardBeforeCancel = heardCalls
        await voice.toggle()
        await UILoadSelfTest.sleep(0.5)
        voice.cancel()
        await UILoadSelfTest.sleep(3.0)
        step("Stop talking turns it off without sending",
             voice.state == .off && chat.messages.count == beforeCancel && heardCalls == heardBeforeCancel,
             "state \(voice.state), messages \(chat.messages.count - beforeCancel), transcribed \(heardCalls - heardBeforeCancel)")

        // 6. 「読み上げを止める」: 読むのをやめ、また聞く
        feeds = [speech, quiet]
        heard = ["Tell me again."]
        speaker.seconds = 2.0
        await voice.toggle()
        let speakingAgain = await waitUntil(8) { voice.state == .speaking }
        voice.stopSpeaking()
        let silent = !speaker.isSpeaking
        let listensAfterStop = await waitUntil(3) { voice.state == .listening }
        step("Stop reading stops the reading and listens again",
             speakingAgain && silent && listensAfterStop,
             "was speaking \(speakingAgain), stopped \(silent), listening \(listensAfterStop)")
        voice.turnOff()
        speaker.seconds = 0.3

        // 7. 手で打って送った回の答えは、読まない
        speaker.clear()
        chat.draft = "A typed question"
        chat.send()
        let typedDone = await waitUntil(5) { !chat.isAnswering }
        await UILoadSelfTest.sleep(0.5)
        step("the answer to a typed message is not read",
             typedDone && speaker.spoken.isEmpty && voice.state == .off,
             "answered \(typedDone), read \(speaker.spoken.count), state \(voice.state)")

        // 8. 聞き取りが空: 送らずに知らせて、聞き直す。2 回続いたら切
        feeds = [speech, speech]
        heard = ["", ""]
        let beforeEmpty = chat.messages.count
        await voice.toggle()
        let firstEmpty = await waitUntil(8) {
            voice.notice == L("What you said could not be caught. Please say it again.") && voice.state == .listening
        }
        let secondEmpty = await waitUntil(8) { voice.state == .off }
        step("an empty transcription is not sent; twice in a row turns it off",
             firstEmpty && secondEmpty && chat.messages.count == beforeEmpty
                && voice.notice == L("What you said could not be caught, so talking by voice was turned off."),
             "asked again \(firstEmpty), off \(secondEmpty), messages \(chat.messages.count - beforeEmpty), "
                + "notice \(voice.notice.map { MonkeyRun.show($0) } ?? "none")")

        // 9. 録音を始めると切になり、録音中はボタンが押せない (録音も にせ物のマイク。置き場は一時のフォルダ)
        model.recordingsDirectoryOverride = scratch.appendingPathComponent("Recordings", isDirectory: true)
        model.livePreview = false
        var recorded: [Job] = []
        model.recordedJobHook = { job in
            job.status = .cancelled
            recorded.append(job)
        }
        model.makeMicrophone = { LiveRecorder(testFeed: Self.tone(440, seconds: 3)) }
        voice.noSpeechLimit = 30
        feeds = [quiet + quiet]
        await voice.toggle()
        let listeningBeforeRecording = voice.state == .listening
        await model.toggleRecording(.microphone)
        let offByRecording = voice.state == .off && model.isRecording
        let reasonWhileRecording = voice.unavailableReason
        await voice.toggle()
        let staysOff = voice.state == .off
        await UILoadSelfTest.sleep(0.8)
        await model.toggleRecording()
        await settle()
        step("starting a recording turns it off, and the button cannot be pressed while recording",
             listeningBeforeRecording && offByRecording && reasonWhileRecording == L("Talking by voice is not available while recording.")
                && staysOff && !model.isRecording,
             "was listening \(listeningBeforeRecording), off \(offByRecording), "
                + "reason \(reasonWhileRecording.map { MonkeyRun.show($0) } ?? "none"), stays off \(staysOff), "
                + "recordings \(recorded.count)")

        // 10. 確認が作った物を消し、本物の口に戻す (defer)。にせ物のマイクだけを作った事も見る
        step("only the fake microphone was used", microphonesMade >= 6, "fake microphones made \(microphonesMade)")
        return (lines + [failure.map { "VOICE CHECK FAILED: \($0)" } ?? "VOICE CHECK OK"], failure != nil)
    }

    private func waitUntil(_ timeout: Double, _ condition: () -> Bool) async -> Bool {
        let end = Date().addingTimeInterval(timeout)
        while Date() < end {
            if condition() { return true }
            await UILoadSelfTest.sleep(0.05)
        }
        return condition()
    }
}
