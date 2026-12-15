import KikimimiCore
import SwiftUI

/// 設定の「文字起こし」(話す言語・文字起こしのモデル・7 つのスイッチ・語彙のヒント)。
/// モデルの取得と削除は「モデル」の項目に在る
struct TranscriptionSettingsForm: View {
    @Environment(AppModel.self) private var model
    /// 語彙のヒントの欄の例 (固有の語なので、どの言語の画面でも同じ)
    static let hintExample = "ロブロックス, Roblox Studio, ききみみ" // l10n: keep (固有の語の例)

    var body: some View {
        @Bindable var model = model
        Form {
            Section(L("Transcription")) {
                HStack(spacing: 8) {
                    Picker(L("Spoken language"), selection: $model.languageCode) {
                        ForEach(Languages.all) { language in
                            Text(language.name).tag(language.code)
                        }
                    }
                    // 「日本語＋英語」の長い説明は、選んでいる時だけ「?」に入れて出す
                    if model.languageCode == Languages.japaneseEnglish.code {
                        ExplainButton(title: Languages.japaneseEnglish.name,
                                      text: L("For recordings that switch between Japanese and English. Each stretch of speech is checked to see whether it is Japanese or English, and is transcribed in that language. Because of the check, it takes about 2–4 times as long as the “Japanese” setting (longer when the language changes often or there are many short remarks in the other language). For a recording in only one of the two, choose that language."))
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    // 名前と一覧は、ツールバーと同じ所 (AppModel.transcriptionChoices) から
                    Picker(L("Transcription model"), selection: $model.modelID) {
                        ForEach(model.transcriptionChoices) { choice in
                            Text(choice.listName).tag(choice.id)
                        }
                    }
                    .selfTestMark("settings.transcription.model")
                    SettingsJumpButton(title: L("Get or delete models…"), tab: .models)
                }
                Toggle(L("Prefer accuracy (beam search)"), isOn: $model.preferAccuracy)
                Toggle(L("Skip silence (VAD)"), isOn: $model.useVAD)
                ExplainedRow(title: L("When there is continuous sound but very little text, transcribe again without skipping silence"),
                             explanation: L("With songs and music, skipping silence may not treat singing as speech, so the lyrics may be missing. When that happens, the audio is transcribed again automatically without skipping silence (this takes longer).")) {
                    Toggle(L("When there is continuous sound but very little text, transcribe again without skipping silence"), isOn: $model.autoVADOff)
                        .disabled(model.unavailableReason(for: .autoVADOff) != nil)
                }
                Toggle(L("Remove common misrecognitions and repeated sentences"), isOn: $model.filterHallucinations)
                VStack(alignment: .leading, spacing: 4) {
                    Toggle(L("Hide fillers in results and exports"), isOn: $model.hideFillers)
                    Text(L("Sounds such as “um”, “uh”, “えー” and “あのー” are hidden. The saved transcript is not changed. Japanese and English only."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(4)
                }
                ExplainedRow(title: L("Automatically transcribe recordings that mix Japanese and English as “Japanese + English”"),
                             explanation: L("With “Japanese”, “English”, or “Auto-detect”, the language is checked at several points in the recording before transcribing (a few seconds to a few tens of seconds). When the recording is mixed and the setting is switched, it takes about 2–4 times as long as “Japanese”. A recording in only one language takes no longer, apart from the check. “Skip silence (VAD)” must be on.")) {
                    Toggle(L("Automatically transcribe recordings that mix Japanese and English as “Japanese + English”"), isOn: $model.autoMixedLanguage)
                }
                Toggle(L("Show a preview while recording"), isOn: $model.livePreview)
                VStack(alignment: .leading, spacing: 4) {
                    TextField(L("Vocabulary hints"), text: $model.initialPrompt, prompt: Text(L("Example: %@", Self.hintExample)))
                        // 決まり (上限・制御文字) は設定の定義の物 (チャットの案と同じ)。返る文が違う時だけ入れ直す。
                        // 上限に届かない間の入力 (日本語の変換の途中も) は、そのまま返るので入れ直さない (入れ直すと変換が切れる)。
                        // 読み込みの時や didSet では切らない (保存してある値を、読んだだけで変えない)
                        .onChange(of: model.initialPrompt) { old, new in
                            guard let rule = SettingKey.initialPrompt.textRule else { return }
                            let kept = rule.fieldValue(new: new, old: old)
                            if kept != new { model.initialPrompt = kept }
                        }
                        .selfTestMark("settings.transcription.hints")
                    HStack(alignment: .firstTextBaseline) {
                        Text(L("Write proper nouns and technical terms here, and they are more likely to come out with that spelling. You can leave this empty."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .lineLimit(4)
                        Spacer(minLength: 8)
                        if let rule = SettingKey.initialPrompt.textRule {
                            SettingsCharacterCount(count: model.initialPrompt.count, limit: rule.maxLength)
                        }
                    }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// 欄の今の字数 / 上限 (数字と / だけ。上限を超えている時は赤)
struct SettingsCharacterCount: View {
    let count: Int
    let limit: Int

    var body: some View {
        Text(verbatim: "\(count) / \(limit)")
            .font(.caption)
            .monospacedDigit()
            .foregroundStyle(count > limit ? Color.red : Color.secondary)
            .fixedSize()
    }
}
