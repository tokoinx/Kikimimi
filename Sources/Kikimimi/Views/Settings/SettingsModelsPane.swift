import KikimimiCore
import SwiftUI

/// 設定の「モデル」(文字起こしのモデル・話者の分離・LLM の取得と削除、手元のファイルの追加、置き場、追加学習 (LoRA))。
/// どのモデルを使うかは、役目の項目 (文字起こし・監査・翻訳・チャット) のピッカーで選ぶ
struct ModelsSettingsForm: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        Form {
            Section {
                ForEach(ModelCatalog.all) { spec in
                    ModelRow(spec: spec)
                }
                // 話者分離のモデル (取得は、ここかシートのボタンを押した時だけ)
                DiarizerModelRow()
                HStack {
                    Button(L("Add a local file…")) { model.importModelFile() }
                    Button(L("Open the models folder")) { model.revealModelsFolder() }
                }
                .selfTestMark("settings.models.whisper")
                // モデルの置き場 (取ったモデルの在りかが分かるように)
                Text(L("Location: %@", model.modelsFolderPath))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                    .textSelection(.enabled)
            } header: {
                SettingsSectionHeader(title: L("Transcription"),
                                      explanation: L("Speech recognition uses whisper.cpp (a C/C++ implementation of OpenAI Whisper), which is free and open source, and runs on the Mac’s GPU (Metal). Neither the audio nor the transcription leaves your Mac. The internet is used only to download a model the first time."))
            }

            Section {
                ForEach(LLMCatalog.all) { spec in
                    LLMModelRow(spec: spec)
                }
                ForEach(model.customLLMFiles, id: \.self) { name in
                    HStack {
                        VStack(alignment: .leading, spacing: 2) {
                            Text(name)
                            Text(L("Added GGUF")).font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        Button(L("Delete")) { model.deleteLLMFile(name) }
                    }
                }
                VStack(alignment: .leading, spacing: 4) {
                    HStack {
                        Button(L("Add a local GGUF…")) { model.importLLMFile() }
                            .selfTestMark("settings.models.llm")
                            .disabled(model.importingLLM)
                        Button(L("Open the LLM folder")) { model.revealLLMFolder() }
                        if model.importingLLM {
                            ProgressView().controlSize(.small)
                            Text(L("Adding…")).foregroundStyle(.secondary)
                        }
                    }
                    Text(L("Location: %@", model.llmFolderPath))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            } header: {
                SettingsSectionHeader(title: L("Local LLMs"),
                                      explanation: L("Audit and translation use llama.cpp and Qwen3.5, which are free and open source, and run on the Mac’s GPU (Metal). The transcription does not leave your Mac. The internet is used only to download an LLM the first time."))
            }

            AdapterSection()
        }
        .formStyle(.grouped)
    }
}

struct LLMModelRow: View {
    @Environment(AppModel.self) private var model
    let spec: LLMModelSpec

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(spec.recommended ? L("%@ (recommended)", spec.displayName) : spec.displayName)
                Text(L("%1$@ About %2$@ · %3$@", spec.summary, TimeFormat.bytes(Int64(spec.approxMB) * 1_000_000), spec.license))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if spec.recommendedMemoryGB > MemoryBudget.physicalGB {
                    Text(L("May be too heavy for this Mac (%d GB of memory)", MemoryBudget.physicalGB))
                        .font(.caption)
                        .foregroundStyle(.orange)
                }
                if case .downloading = model.llmAvailability(of: spec) {
                    // 取っている途中の物は、macOS の一時の場所に在るので、フォルダには見えない
                    Text(L("When the download finishes, the file goes into this folder."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            switch model.llmAvailability(of: spec) {
            case .installed:
                Label(L("Downloaded"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .labelStyle(.titleAndIcon)
                Button(L("Delete")) { model.deleteLLM(spec) }
            case .notInstalled:
                Button(L("Download")) {
                    // 取る入口は、チャットの札と同じ 1 か所 (使える LLM をまだ選んでいなければ、取る物を選ぶ。
                    // 始めの画面・結果の画面の案内がこの取得を示し、取得後の監査・翻訳もこれを使う)
                    model.downloadModel(id: spec.id)
                }
            case .downloading(let fraction):
                ProgressView(value: fraction)
                    .frame(width: 90)
                Text("\(Int(fraction * 100))%")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Button(L("Cancel download")) { model.cancelLLMDownload(spec) }
            }
        }
    }
}

struct ModelRow: View {
    @Environment(AppModel.self) private var model
    let spec: WhisperModelSpec

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                // 名前は「Whisper …」(ツールバー・設定のピッカーと同じ)
                Text(spec.recommended ? L("%@ (recommended)", spec.productName) : spec.productName)
                Text(L("%1$@ About %2$@", spec.summary, TimeFormat.bytes(Int64(spec.approxMB) * 1_000_000)))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                if case .downloading = model.availability(of: spec) {
                    // 取っている途中の物は、macOS の一時の場所に在るので、フォルダには見えない
                    Text(L("When the download finishes, the file goes into this folder."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            switch model.availability(of: spec) {
            case .installed:
                Label(L("Downloaded"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .labelStyle(.titleAndIcon)
                Button(L("Delete")) { model.deleteModel(spec) }
            case .notInstalled:
                Button(L("Download")) { model.downloadModel(id: spec.id) }
            case .downloading(let fraction):
                ProgressView(value: fraction)
                    .frame(width: 90)
                Text("\(Int(fraction * 100))%")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
            }
        }
    }
}

/// 設定のモデルの所の、話者分離のモデルの行 (入っている・取得・削除と、使用条件の 1 行)
struct DiarizerModelRow: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        HStack(spacing: 12) {
            VStack(alignment: .leading, spacing: 2) {
                Text(L("Speaker separation"))
                Text(L("About %d MB. Used by “Separate speakers…”.", DiarizerModelSpec.approximateMegabytes))
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Text(DiarizerModelSpec.licenseLine)
                    .font(.caption2)
                    .foregroundStyle(.secondary)
                    .fixedSize(horizontal: false, vertical: true)
                    .lineLimit(4)
                if model.diarizerDownload != nil {
                    // 取っている途中の物は、macOS の一時の場所に在るので、フォルダには見えない
                    Text(L("When the download finishes, the file goes into this folder."))
                        .font(.caption)
                        .foregroundStyle(.secondary)
                }
            }
            Spacer()
            if let fraction = model.diarizerDownload {
                ProgressView(value: fraction)
                    .frame(width: 90)
                Text("\(Int(fraction * 100))%")
                    .monospacedDigit()
                    .foregroundStyle(.secondary)
                Button(L("Stop")) { model.cancelDiarizerDownload() }
            } else if model.isDiarizerInstalled {
                Label(L("Downloaded"), systemImage: "checkmark.circle.fill")
                    .foregroundStyle(.green)
                    .labelStyle(.titleAndIcon)
                Button(L("Delete")) { model.deleteDiarizer() }
            } else {
                Button(L("Download")) { model.downloadModel(id: ChatActions.speakersID) }
            }
        }
    }
}

/// 設定の「追加学習 (LoRA)」: 学習用のデータの書き出しと、学習した差分を入れる・外す・使う
struct AdapterSection: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Section {
            // 差分は、監査用と翻訳用の 2 つ。翻訳には翻訳用だけを使う (`AppModel.activeAdapterPath(for:)`)
            row(L("Audit adapter for %@", model.currentLLM.name), kind: .audit, added: model.hasAdapter)
            row(L("Translation adapter for %@", model.currentLLM.name), kind: .translation, added: model.hasTranslationAdapter)
            if model.importingAdapter {
                ProgressView().controlSize(.small)
            }
            Toggle(L("Use the adapters (the audit adapter for audit, the translation adapter for translation)"), isOn: $model.useAdapter)
                .disabled(model.unavailableReason(for: .useAdapter) != nil)
            Text(L("Translation uses only the translation adapter. Without one, translation runs without an adapter (an adapter trained for audit can garble names in translations)."))
                .font(.caption)
                .foregroundStyle(.secondary)
                .fixedSize(horizontal: false, vertical: true)
                .lineLimit(5)
            HStack {
                Button(L("Export training data…")) { model.exportTrainingData() }
                    .selfTestMark("settings.models.adapter")
                Text(LPlural(model.ledger.corrections.count, one: "%d learned correction", other: "%d learned corrections"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        } header: {
            SettingsSectionHeader(title: L("Fine-tuning (LoRA)"),
                                  explanation: L("When learned corrections build up, you can teach them to the LLM itself (fine-tuning). Export the training data and run tools/finetune/finetune.py in Terminal: it trains on this Mac and makes an “adapter” (….lora.gguf). An adapter is a small file used on top of the original LLM without changing it, and you can remove it at any time. Compare before and after training on the same cases, and add only an adapter that fixes more lines and makes nothing worse. The steps are in “Fine-tuning” in the README. For just a few corrections, “Learned corrections” in “Dictionary” in Settings applies them as they are, without fine-tuning."))
        }
    }

    /// 差分 1 つの行: 名前・入っているか・[外す]・[追加…] か [入れ替える…]
    private func row(_ title: String, kind: AdapterKind, added: Bool) -> some View {
        HStack {
            VStack(alignment: .leading, spacing: 2) {
                Text(title)
                Text(added ? L("Added") : L("Not added"))
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
            Spacer()
            if added {
                Button(L("Remove")) { model.removeAdapter(kind: kind) }
            }
            Button(added ? L("Replace…") : L("Add adapter…")) { model.importAdapter(kind: kind) }
                .disabled(model.importingAdapter)
        }
    }
}
