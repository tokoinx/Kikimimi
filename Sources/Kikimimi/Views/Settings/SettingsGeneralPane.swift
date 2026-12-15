import KikimimiCore
import SwiftUI

/// 設定の「一般」(画面の言語と、開き直しの案内)
struct GeneralSettingsForm: View {
    @Environment(AppModel.self) private var model

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                Picker(L("Display language"), selection: $model.uiLanguage) {
                    ForEach(UILanguage.allCases) { language in
                        Text(language.nativeName).tag(language)
                    }
                }
                .selfTestMark("settings.general.language")
                if model.needsReopenForLanguage {
                    // 言語を変えてから、まだ開き直していない (元の言語に戻すと消える)
                    VStack(alignment: .leading, spacing: 6) {
                        Text(L("The text on screen has already changed. Standard menu bar items (Edit, Window, and so on) change when you reopen Kikimimi."))
                            .font(.callout)
                            .fixedSize(horizontal: false, vertical: true)
                            .lineLimit(6)
                        if AppDelegate.canReopen {
                            Button(L("Reopen now")) { AppDelegate.shared?.reopenApp() }
                                .disabled(model.isBusy)
                        }
                        if model.isBusy && AppDelegate.canReopen {
                            Text(L("Work is in progress (transcription, audit, translation, recording, or download). You can reopen after it finishes."))
                                .font(.caption)
                                .foregroundStyle(.secondary)
                                .fixedSize(horizontal: false, vertical: true)
                                .lineLimit(6)
                        }
                    }
                }
                if !model.needsReopenForLanguage {
                    // 上の案内が出ている間は、同じ事を 2 度言わないように隠す
                    Text(L("Standard menu bar items (Edit, Window, and so on) change after you reopen the app."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                }
                Text(L("The spoken language for transcription is chosen in “Transcription” in Settings."))
                    .font(.callout)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
    }
}
