// 話している言語の判定 (Decision Engine の段 1A) を、結果の画面に出す所:
// 設定の言語と違う言語のようだという知らせ (SpokenLanguageNotice) と、言語の詳しい表示 ((i) のボタンとポップオーバー)。
// どちらも結果の一覧の外 (上の帯) に置く。一覧 (TranscriptListView) の body は、ここの状態を読まない。

import AppKit
import KikimimiCore
import SwiftUI

/// 話している言語のコードから、画面に出す名前を決める
enum SpokenLanguageName {
    /// メニューに在る言語 (自動判定・日本語＋英語も) は、メニューと同じ名前。
    /// 無い言語は、今の画面の言語での名前 (macOS が知らなければ、コードのまま)。whisper の "jw" は "jv" (ジャワ語) と読む
    static func name(for code: String) -> String {
        if Languages.isKnown(code) { return Languages.name(for: code) }
        let normalized = code == "jw" ? "jv" : code
        let locale = Locale(identifier: L10n.language.localeIdentifier)
        guard let name = locale.localizedString(forLanguageCode: normalized), !name.isEmpty else { return code }
        return name
    }

    /// メニューで選べる 1 つの言語か (自動判定と「日本語＋英語」は入れない)
    static func isMenuLanguage(_ code: String) -> Bool {
        Languages.isKnown(code) && code != Languages.auto.code && code != Languages.japaneseEnglish.code
    }

    /// いくつかの言語の名前を、今の画面の言語の並べ方でつなぐ (例: 「韓国語、英語」「Korean and English」)
    static func list(_ codes: [String]) -> String {
        let names = codes.map { name(for: $0) }
        let formatter = ListFormatter()
        formatter.locale = Locale(identifier: L10n.language.localeIdentifier)
        return formatter.string(from: names) ?? names.joined(separator: ", ")
    }
}

/// 音から決めた言語が、設定の言語と違うようだと知らせる (AutoMixedLanguageNotice と同じ見た目)。
/// 文字起こしの最中にも出す。設定の言語は変えない。見つけた言語で文字にし直せる (元の結果は残る)
struct SpokenLanguageNotice: View {
    @Environment(AppModel.self) private var model
    let job: Job
    let analysis: LanguageAnalysis
    /// 音から決めた言語 (analysis.mismatch)
    let detected: String

    var body: some View {
        let running = job.status == .running || job.status == .queued
        let detectedName = SpokenLanguageName.name(for: detected)
        let settingName = SpokenLanguageName.name(for: analysis.setting)
        let title = running
            ? L("This recording sounds like %1$@. It is being transcribed as “%2$@”.", detectedName, settingName)
            : L("This recording sounds like %1$@. It was transcribed as “%2$@”.", detectedName, settingName)
        let detail = L("Your language setting was not changed. You can transcribe it again in the detected language; the current result stays.")
        let buttonTitle = job.url == nil ? nil : Self.buttonTitle(running: running, detected: detected)
        // 確認の最中だけ、描いた字を覚える (状態にはしない)
        if UILoadHooks.isActive {
            UILoadHooks.spokenLanguageNotice = SpokenLanguageNoticeSeen(jobID: job.id, title: title, detail: detail,
                                                                        button: buttonTitle)
        }
        return HStack(spacing: 12) {
            Image(systemName: "globe")
                .font(.title2)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            if let buttonTitle {
                Button(buttonTitle) {
                    transcribeAgain(running: running)
                }
                // 終わった結果は「やり直す」と同じ時だけ押せる。最中の結果は、録音中でなければ押せる
                .disabled(running ? model.isRecording : !model.canRedo(job))
            }
            Button {
                job.languageMismatchNoticeDismissed = true
            } label: {
                Image(systemName: "xmark")
            }
            .buttonStyle(.borderless)
            .help(L("Close"))
            .accessibilityLabel(Text(L("Close")))
        }
        .padding(12)
        .background(Color.accentColor.opacity(0.08), in: RoundedRectangle(cornerRadius: 10))
        .onDisappear {
            if UILoadHooks.isActive, UILoadHooks.spokenLanguageNotice?.jobID == job.id {
                UILoadHooks.spokenLanguageNotice = nil
            }
        }
    }

    /// ボタンの字: メニューに在る言語なら、その言語で。無ければ自動判定で (自動判定が、その言語を whisper に渡す)
    static func buttonTitle(running: Bool, detected: String) -> String {
        if SpokenLanguageName.isMenuLanguage(detected) {
            let name = SpokenLanguageName.name(for: detected)
            return running ? L("Stop and transcribe again in %@", name) : L("Transcribe again in %@", name)
        }
        return running ? L("Stop and transcribe again with Auto-detect") : L("Transcribe again with Auto-detect")
    }

    /// 見つけた言語 (メニューに無ければ自動判定) で、もう一度文字起こしする。最中なら、先に止める
    private func transcribeAgain(running: Bool) {
        let code = SpokenLanguageName.isMenuLanguage(detected) ? detected : Languages.auto.code
        job.languageMismatchNoticeDismissed = true
        if running { model.cancel(job) }
        model.retranscribe(job, languageCode: code)
    }
}

/// 結果の画面の上の帯の、小さい (i) のボタン。押すと、言語の判定の詳しい中身をポップオーバーで出す
struct LanguageDetailsButton: View {
    let analysis: LanguageAnalysis
    @State private var showing = false

    var body: some View {
        Button {
            showing.toggle()
        } label: {
            Image(systemName: "info.circle")
        }
        .buttonStyle(.borderless)
        .help(L("Language details"))
        .accessibilityLabel(Text(L("Language details")))
        .popover(isPresented: $showing, arrowEdge: .bottom) {
            LanguageDetailsView(analysis: analysis)
        }
        .onAppear {
            // 確認の最中だけ、ポップオーバーを出し入れする口を入れる (本物のボタンを押せなかった時に使う)
            if UILoadHooks.isActive {
                let binding = $showing
                UILoadHooks.setLanguageDetailsShown = { binding.wrappedValue = $0 }
            }
        }
        .onDisappear {
            if UILoadHooks.isActive { UILoadHooks.setLanguageDetailsShown = nil }
        }
    }
}

/// 言語の判定の詳しい中身。実際に取れた値だけを出す (確率は 0.98 の形。% の「自信」とは書かない)
struct LanguageDetailsView: View {
    let analysis: LanguageAnalysis
    /// 窓の表に出す、いちばん多い数 (残りは「ほか N 個」)
    static let maxWindowRows = 12

    var body: some View {
        let headline = Self.headline(analysis)
        let setting = L("Setting: %@", SpokenLanguageName.name(for: analysis.setting))
        let windows = analysis.windows.sorted { $0.start != $1.start ? $0.start < $1.start : $0.end < $1.end }
        let shown = Array(windows.prefix(Self.maxWindowRows))
        let rest = windows.count - shown.count
        let more = rest > 0 ? LPlural(rest, one: "and %d more", other: "and %d more") : nil
        let footer = Self.footer(analysis)
        // 確認の最中だけ、描いた中身を覚える (状態にはしない)
        if UILoadHooks.isActive {
            UILoadHooks.languageDetails = LanguageDetailsSeen(headline: headline, setting: setting,
                                                              scoreRows: analysis.scores.count, windowRows: shown.count,
                                                              more: more, footer: footer)
        }
        return VStack(alignment: .leading, spacing: 10) {
            VStack(alignment: .leading, spacing: 3) {
                Text(headline)
                    .font(.callout.weight(.semibold))
                Text(setting)
                if let used = analysis.used {
                    Text(L("Transcribed as: %@", SpokenLanguageName.name(for: used)))
                }
            }
            .font(.callout)
            if !analysis.scores.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("Raw model probability (not a calibrated confidence)"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 2) {
                        ForEach(Array(analysis.scores.enumerated()), id: \.offset) { _, score in
                            GridRow {
                                Text(SpokenLanguageName.name(for: score.code))
                                Text(Self.probability(score.probability))
                                    .monospacedDigit()
                                    .gridColumnAlignment(.trailing)
                            }
                        }
                    }
                    .font(.callout)
                }
            }
            if !shown.isEmpty {
                Divider()
                VStack(alignment: .leading, spacing: 4) {
                    Text(L("Parts of the audio that were checked"))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                    Grid(alignment: .leading, horizontalSpacing: 18, verticalSpacing: 2) {
                        ForEach(Array(shown.enumerated()), id: \.offset) { _, window in
                            GridRow {
                                Text(Self.time(window.start) + "–" + Self.time(window.end))
                                    .monospacedDigit()
                                Text(window.top.first.map { SpokenLanguageName.name(for: $0.code) } ?? "—")
                                Text(window.top.first.map { Self.probability($0.probability) } ?? "")
                                    .monospacedDigit()
                                    .gridColumnAlignment(.trailing)
                            }
                        }
                    }
                    .font(.callout)
                    if let more {
                        Text(more)
                            .font(.caption)
                            .foregroundStyle(.secondary)
                    }
                }
            }
            if let footer {
                Divider()
                Text(footer)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            }
        }
        .padding(14)
        .frame(minWidth: 260, alignment: .leading)
        .fixedSize()
    }

    /// 1 行目: どう決まったか (決まらなかったか)
    static func headline(_ analysis: LanguageAnalysis) -> String {
        switch analysis.outcome {
        case .single:
            return L("Decided from the audio: %@", SpokenLanguageName.list(analysis.languages))
        case .mixed:
            return L("Languages alternate: %@", SpokenLanguageName.list(analysis.languages))
        case .uncertain:
            return L("Could not decide from the audio")
        case .noSpeech:
            return L("No speech was found")
        case .notChecked:
            if analysis.reasons.contains("TOO_SHORT") { return L("Not checked (the recording is short)") }
            if analysis.reasons.contains("NO_VAD") { return L("Not checked (no VAD)") }
            return L("Not checked")
        @unknown default:
            return L("Not checked")
        }
    }

    /// 終わりの 1 行: 判定に使ったモデルのファイル名と、掛かった時間 (判定を走らせなかった時は、時間を出さない)
    static func footer(_ analysis: LanguageAnalysis) -> String? {
        var parts: [String] = []
        let prefix = "whisper-lid:"
        let model = analysis.provider.hasPrefix(prefix) ? String(analysis.provider.dropFirst(prefix.count)) : analysis.provider
        if !model.isEmpty { parts.append(model) }
        if analysis.elapsedMs > 0 { parts.append(L("%d ms", analysis.elapsedMs)) }
        return parts.isEmpty ? nil : parts.joined(separator: " · ")
    }

    /// 確率を 0.98 の形で (% にしない)
    static func probability(_ value: Double) -> String {
        String(format: "%.2f", value)
    }

    /// 秒を m:ss の形で
    static func time(_ seconds: Double) -> String {
        let total = max(0, Int(seconds.isFinite ? seconds.rounded(.down) : 0))
        return String(format: "%d:%02d", total / 60, total % 60)
    }
}
