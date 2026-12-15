import KikimimiCore
import SwiftUI

/// 設定の「監査・翻訳」(監査と翻訳のスイッチ・訳す先・監査と翻訳の LLM)。
/// チャットの `[[open settings=llm]]` は、この項目を開く。LLM の取得・削除・追加学習は「モデル」、
/// 学習した直しと覚えた訳は「辞書」の項目に在る
struct LLMSettingsForm: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Toggle(L("Audit after transcription (check for repetitions and mishearings)"), isOn: $model.autoAudit)
                ExplainedRow(title: L("Check same-sounding words against the flow of the talk"),
                             explanation: L("The audit asks the LLM what the recording is about and re-checks words that sound the same (for example 機会 and 機械, or break and brake). The audit takes about three to four times as long.")) {
                    Toggle(L("Check same-sounding words against the flow of the talk"), isOn: $model.auditContextCheck)
                }
                VStack(alignment: .leading, spacing: 4) {
                    // 訳す先の言語 (13 言語)。もう訳してある結果は、その結果の言語のまま (結果の画面で訳し直せる)
                    Picker(L("Translate into"), selection: $model.translationLanguage) {
                        ForEach(TranslationTarget.all, id: \.self) { code in
                            Text(TranslationTarget.displayName(for: code)).tag(code)
                        }
                    }
                    .selfTestMark("settings.llm.target")
                    Text(L("Results that are already translated keep their language. To use another language, translate again on the result screen.")
                         + " " + L("You can choose the language for each result with “Translate into” on the result screen."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(5)
                }
                ExplainedRow(title: SettingLabels.autoTranslate(target: model.translationLanguage),
                             explanation: L("Even when this is off, you can translate only the sentences you want to read, one at a time, with “Translate” on a result line (lighter than translating everything).")) {
                    // ラベルはチャットの札と同じ関数で作る (訳す先の言語の名前が入る)
                    Toggle(SettingLabels.autoTranslate(target: model.translationLanguage), isOn: $model.autoTranslate)
                }
                VStack(alignment: .leading, spacing: 4) {
                    // 名前と一覧は、ツールバー・チャットの窓と同じ所 (AppModel.auditLLMSettingsChoices) から
                    Picker(L("Audit & translation LLM"), selection: $model.llmModelID) {
                        ForEach(model.auditLLMSettingsChoices) { choice in
                            Text(choice.listName).tag(choice.id)
                        }
                    }
                    .selfTestMark("settings.llm.auditLLM")
                    Text(L("Summaries, minutes and questions about results also use the audit & translation LLM."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(4)
                    SettingsJumpButton(title: L("Get or delete models…"), tab: .models)
                }
                SettingsJumpButton(title: L("Write memory (system prompt)…"), tab: .memory)
            } header: {
                SettingsSectionHeader(title: L("Audit & translation (local LLM)"),
                                      explanation: MemoryBudget.isTight
                                        ? L("The auditor finds repeated sentences and mishearings that are clear from the context. Only fixes it is sure of are applied; the rest are kept as “suggestions”, so you can check them before applying. Every fix can be undone. This Mac has %d GB of memory (on the low side, so transcription and the LLM are loaded in turn).", MemoryBudget.physicalGB)
                                        : L("The auditor finds repeated sentences and mishearings that are clear from the context. Only fixes it is sure of are applied; the rest are kept as “suggestions”, so you can check them before applying. Every fix can be undone. This Mac has %d GB of memory.", MemoryBudget.physicalGB))
            }
        }
        .formStyle(.grouped)
    }
}

/// 設定の「チャット」(チャットの LLM・頼んだ事をすぐ行うか)
struct ChatSettingsForm: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section(L("Chat")) {
                // チャットの LLM (既定は「監査・翻訳と同じ」)。チャットの窓のピッカーと同じ値
                VStack(alignment: .leading, spacing: 4) {
                    Picker(L("Chat LLM"), selection: $model.chatLLMModelID) {
                        ForEach(model.chatLLMChoices(allModels: true)) { choice in
                            Text(choice.listName).tag(choice.id)
                        }
                    }
                    .selfTestMark("settings.chat.chatLLM")
                    Text(L("If chat uses a different model, chat waits during audit/translation and reloads each time it switches."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(4)
                    SettingsJumpButton(title: L("Get or delete models…"), tab: .models)
                }
                // チャットで頼んだ設定を、押さずにすぐ変える (チャットの窓のスイッチと同じ値。チャットからは変えない)
                Toggle(L("Do what I ask right away"), isOn: $model.chatAutoApply)
                    .selfTestMark("settings.chat.autoApply")
                SettingsJumpButton(title: L("Write memory (system prompt)…"), tab: .memory)
            }
        }
        .formStyle(.grouped)
    }
}
