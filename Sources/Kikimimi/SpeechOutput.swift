// 声でのやりとりの読み上げ: 本物 = macOS の AVSpeechSynthesizer (この Mac の中で読む)、確認用 = 音を出さない にせ物。

import AVFoundation
import Foundation
import KikimimiCore
import NaturalLanguage

/// 読み上げの口
@MainActor
protocol SpeechOutput: AnyObject {
    /// 読んでいる・読む文が待っている
    var isSpeaking: Bool { get }
    /// 待っている文を全部読み終えた時 (stop で止めた時は呼ばない)
    var onFinished: (() -> Void)? { get set }
    /// 文を読む待ちに足す。language は BCP 47 の言語 (「ja」「en-US」など)
    func speak(_ text: String, language: String)
    /// 読むのをやめ、待っている文も捨てる
    func stop()
}

/// 読む声の言語を決める: 文の言語を見て、自信が低い・短い時は、画面の言語
enum SpeechLanguage {
    /// これより短い文は、言語を見ない (短い文の見分けは、当たりにくい)
    static let minimumLength = 12
    /// これより自信が低い時は、画面の言語
    static let minimumConfidence = 0.6

    static func pick(for text: String, fallback: String) -> String {
        guard text.count >= minimumLength else { return fallback }
        let recognizer = NLLanguageRecognizer()
        recognizer.processString(text)
        guard let (language, confidence) = recognizer.languageHypotheses(withMaximum: 1).first,
              confidence >= minimumConfidence else { return fallback }
        return language.rawValue
    }

    /// 言語の声 (その言語の声が無い時は、既定の声 = nil)
    static func voice(for language: String) -> AVSpeechSynthesisVoice? {
        AVSpeechSynthesisVoice(language: language)
    }
}

/// 本物: AVSpeechSynthesizer で読む (この Mac の中で読む。外へは送らない)
@MainActor
final class SystemSpeechOutput: NSObject, SpeechOutput, AVSpeechSynthesizerDelegate {
    var onFinished: (() -> Void)?
    private let synthesizer = AVSpeechSynthesizer()
    /// 読み終えていない文 (読み終えた・止めた時に外す)
    private var pending: Set<ObjectIdentifier> = []

    override init() {
        super.init()
        synthesizer.delegate = self
    }

    var isSpeaking: Bool { !pending.isEmpty }

    func speak(_ text: String, language: String) {
        let utterance = AVSpeechUtterance(string: text)
        utterance.voice = SpeechLanguage.voice(for: language)
        pending.insert(ObjectIdentifier(utterance))
        synthesizer.speak(utterance)
    }

    func stop() {
        pending.removeAll()
        synthesizer.stopSpeaking(at: .immediate)
    }

    // 読み上げの係は、メインでない糸から呼ぶ事が在るので、メインへ戻してから数える
    nonisolated func speechSynthesizer(_ synthesizer: AVSpeechSynthesizer, didFinish utterance: AVSpeechUtterance) {
        let id = ObjectIdentifier(utterance)
        Task { @MainActor in self.finished(id) }
    }

    private func finished(_ id: ObjectIdentifier) {
        // 止めた後に届いた知らせ (待ちから外してある) は数えない
        guard pending.remove(id) != nil, pending.isEmpty else { return }
        onFinished?()
    }
}

/// 確認用の にせ物: 渡された文を控え、1 文ごとに seconds 秒たったら読み終えた事にする (音は出さない)
@MainActor
final class FakeSpeechOutput: SpeechOutput {
    var onFinished: (() -> Void)?
    /// 1 文を読むのにかかる事にする秒
    var seconds: Double
    /// 渡された文と言語 (読み終えたかに関わらず、渡された順)
    private(set) var spoken: [(text: String, language: String)] = []
    private var queue = 0
    private var task: Task<Void, Never>?

    init(seconds: Double = 0.3) {
        self.seconds = seconds
    }

    var isSpeaking: Bool { queue > 0 }

    func speak(_ text: String, language: String) {
        spoken.append((text, language))
        queue += 1
        guard task == nil else { return }
        task = Task { @MainActor [weak self] in
            while let self, self.queue > 0, !Task.isCancelled {
                try? await Task.sleep(for: .seconds(self.seconds))
                guard !Task.isCancelled else { return }
                self.queue -= 1
            }
            guard let self, !Task.isCancelled else { return }
            self.task = nil
            self.onFinished?()
        }
    }

    func stop() {
        task?.cancel()
        task = nil
        queue = 0
    }

    /// 確認用: 控えを空にする
    func clear() {
        stop()
        spoken = []
    }
}
