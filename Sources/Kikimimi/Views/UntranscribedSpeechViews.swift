// 「話し声が在るのに、文字にならなかった所」の知らせ (UntranscribedSpeechNotice)。結果の画面の上の帯に出す。
// 数えるのは KikimimiCore の UntranscribedSpeech、記録は Job.untranscribedSpeech (保存する)。
// 一覧 (TranscriptListView) の body は、ここの状態を読まない。所へ跳ぶのは AppModel.jumpToUntranscribed。

import KikimimiCore
import SwiftUI

/// 話し声が在るのに文字にならなかった所が多い結果に出す知らせ (ほかの知らせと同じ見た目)。
/// 「その時刻へ」で所へ跳べる。日本語だけ・英語だけで文字にした結果には、「日本語＋英語」でやり直すボタンも出す。
/// 結果は変えない。閉じると、閉じたことを保存する
struct UntranscribedSpeechNotice: View {
    @Environment(AppModel.self) private var model
    let job: Job
    let record: UntranscribedSpeech.Record

    var body: some View {
        let title = LPlural(record.holeCount,
                            one: "Speech was found in %d place, but no text was written there.",
                            other: "Speech was found in %d places, but no text was written there.")
        let detail = L("About %d seconds of speech in total. Choose a time in “Go to a time” to jump there and listen. The result was not changed.",
                       Int(record.holeSeconds.rounded()))
        let showsRetry = Self.offersRetry(job)
        let hint: String? = showsRetry
            ? L("If Japanese and English are mixed, transcribing again with “Japanese + English” may write these parts.")
            : nil
        let items = record.holes.map { Self.itemTitle($0) }
        let rest = record.holeCount - record.holes.count
        let more: String? = rest > 0 ? L("…and %d more", rest) : nil
        // 確認の最中だけ、描いた字を覚える (状態にはしない)
        if UILoadHooks.isActive {
            UILoadHooks.untranscribedNotice = UntranscribedNoticeSeen(jobID: job.id, title: title, detail: detail, hint: hint,
                                                                      menuItems: items + (more.map { [$0] } ?? []),
                                                                      showsRetry: showsRetry)
        }
        return HStack(alignment: .top, spacing: 12) {
            Image(systemName: "exclamationmark.bubble")
                .font(.title2)
                .foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                    .font(.callout.weight(.semibold))
                Text(detail)
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if let hint {
                    Text(hint)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
                // ボタンは文の下の列に置く (狭い窓でも、文が押しつぶされないように)
                HStack(spacing: 12) {
                    Menu(L("Go to a time")) {
                        ForEach(Array(record.holes.enumerated()), id: \.offset) { index, hole in
                            Button(items[index]) {
                                model.jumpToUntranscribed(in: job, hole: hole)
                            }
                        }
                        if let more {
                            Button(more) {}
                                .disabled(true)
                        }
                    }
                    .fixedSize()
                    if showsRetry {
                        Button(L("Transcribe again with Japanese + English")) {
                            model.retranscribe(job, languageCode: Languages.japaneseEnglish.code)
                            job.untranscribedNoticeDismissed = true
                        }
                        .disabled(!model.canRedo(job))
                    }
                }
                .padding(.top, 6)
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            Button {
                job.untranscribedNoticeDismissed = true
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
            if UILoadHooks.isActive, UILoadHooks.untranscribedNotice?.jobID == job.id {
                UILoadHooks.untranscribedNotice = nil
            }
        }
    }

    /// メニューの 1 項目の字: 所の始まりの時刻 (行と同じ書き方) と、話し声のおおよその秒 (1 秒より短くは書かない)
    static func itemTitle(_ hole: UntranscribedSpeech.Hole) -> String {
        L("%1$@ (about %2$d seconds)", TimeFormat.short(hole.start), max(1, Int(hole.speech.rounded())))
    }

    /// 「日本語＋英語」でやり直すボタンを出すか: 音声が在り、本当に文字にした言語が日本語だけか英語だけの時。
    /// 本当に文字にした言語は、選んだ言語 (job.languageCode。自動で「日本語＋英語」に切り替えた時は、それが入る)。
    /// 自動判定 (または言語が無い) の時は、判定した言語 (transcript.language)
    static func offersRetry(_ job: Job) -> Bool {
        guard job.url != nil else { return false }
        let chosen = job.languageCode ?? Languages.auto.code
        let used = chosen == Languages.auto.code ? job.transcript?.language : chosen
        return used == "ja" || used == "en"
    }
}
