import KikimimiCore
import SwiftUI

/// メモリを書く役目 (設定の「メモリ」の 3 つの欄。並びは画面の上から)
enum MemoryRole: String, CaseIterable {
    case chat
    case translation
    case audit

    /// 役目の名前 (今の画面の言語)
    var title: String {
        switch self {
        case .chat: return L("Chat")
        case .translation: return L("Translation")
        case .audit: return L("Audit")
        }
    }

    /// 「?」の中の文: その役目で、メモリがどこへ入り、何に向くか (実際の入れ方と合わせてある:
    /// チャットは system の文の手本の後、翻訳は依頼の用語集の前、監査は見直しの依頼の頭)
    var explanation: String {
        switch self {
        case .chat:
            return L("Added near the end of the chat's system prompt, for every answer. Good for tone, length and the language of the answers. It cannot give the chat new abilities.")
        case .translation:
            return L("Sent with every translation request, before the glossary. Good for tone and wording, such as a polite or a plain style. It is used from the next translation on. Lines already translated stay as they are until you translate them again, and translations the app has remembered are reused as they are.")
        case .audit:
            return L("Sent with every audit request. Good for telling the model what kind of recordings these are, and what to leave alone, such as dialect. The audit still reports only clear recognition errors, and fixes the app has learned are applied as before.")
        }
    }

    /// 欄の下の例
    var example: String {
        switch self {
        case .chat: return L("Example: Answer briefly, and explain technical words in plain language.")
        case .translation: return L("Example: Use a polite style that learners can read easily.")
        case .audit: return L("Example: These are lectures on programming. Leave dialect as it is.")
        }
    }

    /// 設定の鍵
    var key: SettingKey {
        switch self {
        case .chat: return .chatInstructions
        case .translation: return .translationInstructions
        case .audit: return .auditInstructions
        }
    }
}

extension AppModel {
    /// 設定の「メモリ」で見せる、アプリが今の設定でこの役目に渡しているシステム・プロンプト (利用者のメモリを足す前。英語で、訳さない)。
    /// チャットは、今のリサーチの入切・すぐ変えるの入切・設定の一覧で作った、ページを読んでいない回の system の文。
    /// 翻訳は、今の話す言語と訳す先。監査は、今の話す言語 (「日本語＋英語」は混ざる形の文)
    func builtInSystemPrompt(for role: MemoryRole) -> String {
        switch role {
        case .chat:
            return BuiltInInstructions.chat(catalog: chatCatalog, researchOn: chat.researchOn,
                                            autoApply: chatAutoApply && !chat.pagesReadInConversation)
        case .translation:
            return BuiltInInstructions.translation(language: languageCode, target: translationLanguage)
        case .audit:
            return BuiltInInstructions.audit(language: languageCode)
        }
    }

    /// その役目の、利用者が書いたメモリ (設定の値。設定の鍵の名前は …Instructions のまま)
    func memoryText(for role: MemoryRole) -> String {
        switch role {
        case .chat: return chatInstructions
        case .translation: return translationInstructions
        case .audit: return auditInstructions
        }
    }
}

/// 設定の「メモリ」: 役目ごとに、モデルが毎回読む文 (アプリのシステム・プロンプトに足す文) を書く所と、その解説
struct MemorySettingsForm: View {
    @Environment(AppModel.self) private var model
    /// 解説の箱を開いているか (その場に開き、書いている間も開いたまま)
    @State private var showsGuide = false

    var body: some View {
        @Bindable var model = model
        Form {
            Section {
                VStack(alignment: .leading, spacing: 8) {
                    HStack(alignment: .firstTextBaseline, spacing: 8) {
                        Text(L("Memory (system prompt)"))
                            .font(.title3.weight(.semibold))
                            .fixedSize(horizontal: false, vertical: true)
                            .lineLimit(3)
                        Spacer(minLength: 8)
                        Button {
                            showsGuide.toggle()
                        } label: {
                            Label(showsGuide ? L("Hide the explanation") : L("Show the explanation"), systemImage: "book")
                        }
                        .fixedSize()
                        .selfTestMark("settings.memory.guide")
                    }
                    Text(L("What you write here is what the model keeps in mind for every request. The app adds it to its own system prompt for each role. Leave a field empty to keep the app's own behavior."))
                        .font(.callout)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(5)
                    if showsGuide {
                        MemoryGuide()
                    }
                }
            }
            MemoryRoleSection(role: .chat, text: $model.chatInstructions)
            MemoryRoleSection(role: .translation, text: $model.translationInstructions)
            MemoryRoleSection(role: .audit, text: $model.auditInstructions)
            Section {
                HStack(spacing: 10) {
                    Text(L("Names and terms have their own fields:"))
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(3)
                    SettingsJumpButton(title: L("Vocabulary hints"), tab: .transcription)
                        .fixedSize()
                    SettingsJumpButton(title: L("Terms"), tab: .dictionary)
                        .fixedSize()
                    Spacer(minLength: 0)
                }
            }
        }
        .formStyle(.grouped)
        // 欄の決まり (600 字・改行可・ほかの制御文字は空白) は設定の定義の物。返る文が違う時だけ入れ直す
        // (上限に届かない間の入力は、日本語の変換の途中も、そのまま返るので入れ直さない。入れ直すと変換が切れる)。
        // 読み込みの時や didSet では切らない (保存してある値を、読んだだけで変えない)
        .onChange(of: model.chatInstructions) { old, new in
            guard let rule = SettingKey.chatInstructions.textRule else { return }
            let kept = rule.fieldValue(new: new, old: old)
            if kept != new { model.chatInstructions = kept }
        }
        .onChange(of: model.translationInstructions) { old, new in
            guard let rule = SettingKey.translationInstructions.textRule else { return }
            let kept = rule.fieldValue(new: new, old: old)
            if kept != new { model.translationInstructions = kept }
        }
        .onChange(of: model.auditInstructions) { old, new in
            guard let rule = SettingKey.auditInstructions.textRule else { return }
            let kept = rule.fieldValue(new: new, old: old)
            if kept != new { model.auditInstructions = kept }
        }
        .onAppear {
            if UILoadHooks.isActive {
                let binding = $showsGuide
                UILoadHooks.setMemoryGuideShown = { binding.wrappedValue = $0 }
            }
        }
        .onDisappear {
            if UILoadHooks.isActive { UILoadHooks.setMemoryGuideShown = nil }
        }
    }
}

/// 「メモリ」の解説の箱 (メモリとは・使い方・書き方のこつ)
struct MemoryGuide: View {
    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            part(L("What memory is"), [
                L("Memory is the text a model reads before every request. It is often called a system prompt: it tells the model its role, what to do, and the form of the answer. In this app, each role (chat, translation, audit) has its own.")
            ])
            part(L("How to use it"), [
                L("1. Choose the role you want to adjust."),
                L("2. Write what you want in one or two short sentences."),
                L("3. Try it: ask in the chat, translate again, or audit again."),
                L("4. If the results get worse, clear the field. The app's own behavior comes back.")
            ], bullets: false)
            part(L("Tips for writing"), [
                L("Write one thing per sentence. Say what you want, rather than what you do not want."),
                L("Keep it short. Every request carries it, so a long memory makes the work slower."),
                L("For names and terms, use %1$@ and %2$@ instead. They are made for that.", L("Vocabulary hints"), L("Terms")),
                L("When what you write conflicts with the app's own rules, such as the form of the output, the model is told to keep the app's rules.")
            ])
        }
        .padding(12)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.07)))
        .overlay(RoundedRectangle(cornerRadius: 8).strokeBorder(Color.accentColor.opacity(0.25)))
        // 確認の最中だけ、出ているかを覚える
        .onAppear { if UILoadHooks.isActive { UILoadHooks.memoryGuideShown = true } }
        .onDisappear { if UILoadHooks.isActive { UILoadHooks.memoryGuideShown = false } }
        .selfTestMark("settings.memory.guideBox")
    }

    /// 見出しと、文の並び (bullets が true なら頭に「•」)
    private func part(_ title: String, _ lines: [String], bullets: Bool = true) -> some View {
        VStack(alignment: .leading, spacing: 4) {
            Text(title)
                .font(.callout.weight(.semibold))
            ForEach(Array(lines.enumerated()), id: \.offset) { _, line in
                HStack(alignment: .firstTextBaseline, spacing: 6) {
                    if bullets {
                        Text(verbatim: "•")
                            .foregroundStyle(.secondary)
                    }
                    Text(line)
                        .font(.callout)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(6)
                }
            }
        }
    }
}

/// 役目 1 つの箱: 題と「?」・欄・例と字数と「消す」・アプリのシステム・プロンプト (読むだけ)
struct MemoryRoleSection: View {
    @Environment(AppModel.self) private var model
    let role: MemoryRole
    @Binding var text: String
    /// アプリのシステム・プロンプトを開いているか
    @State private var showsBuiltIn = false

    /// 欄の高さ (本文の字で 5 行ほど)
    static let editorHeight: CGFloat = 92
    /// アプリのシステム・プロンプトの、スクロールの高さ
    static let builtInHeight: CGFloat = 160

    var body: some View {
        let limit = role.key.textRule?.maxLength ?? UserInstructions.maxLength
        Section {
            VStack(alignment: .leading, spacing: 6) {
                HStack(spacing: 6) {
                    Text(role.title)
                        .font(.headline)
                    ExplainButton(title: role.title, text: role.explanation)
                    Spacer(minLength: 0)
                }
                TextEditor(text: $text)
                    .font(.body)
                    .scrollContentBackground(.hidden)
                    .padding(4)
                    .frame(height: Self.editorHeight)
                    .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor)))
                    .overlay(RoundedRectangle(cornerRadius: 6).strokeBorder(Color(nsColor: .separatorColor)))
                    .accessibilityLabel(Text(role.title))
                    .selfTestMark("settings.memory.editor." + role.rawValue)
                HStack(alignment: .firstTextBaseline, spacing: 8) {
                    Text(role.example)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .fixedSize(horizontal: false, vertical: true)
                        .lineLimit(3)
                    Spacer(minLength: 8)
                    SettingsCharacterCount(count: text.count, limit: limit)
                    // 空の時は出さない (押せない形にはしない)
                    if !text.isEmpty {
                        Button(L("Clear")) { text = "" }
                            .fixedSize()
                            .selfTestMark("settings.memory.clear." + role.rawValue)
                    }
                }
                DisclosureGroup(isExpanded: $showsBuiltIn) {
                    VStack(alignment: .leading, spacing: 4) {
                        let builtIn = model.builtInSystemPrompt(for: role)
                        ScrollView {
                            Text(builtIn)
                                .font(.system(.caption, design: .monospaced))
                                .textSelection(.enabled)
                                .frame(maxWidth: .infinity, alignment: .leading)
                                .padding(6)
                        }
                        .frame(height: Self.builtInHeight)
                        .background(RoundedRectangle(cornerRadius: 6).fill(Color(nsColor: .textBackgroundColor).opacity(0.6)))
                        .onAppear {
                            if UILoadHooks.isActive { UILoadHooks.builtInSeen[role.rawValue] = builtIn }
                        }
                        Text(L("This is what the app sends for this role with the current settings. It is in English and is not translated."))
                            .font(.caption)
                            .foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                            .lineLimit(4)
                    }
                    .padding(.top, 4)
                } label: {
                    Text(L("Show the app's system prompt (read-only)"))
                        .font(.callout)
                }
            }
        }
        .onAppear {
            if UILoadHooks.isActive {
                let binding = $showsBuiltIn
                UILoadHooks.setBuiltInShown[role.rawValue] = { binding.wrappedValue = $0 }
            }
        }
        .onDisappear {
            if UILoadHooks.isActive {
                UILoadHooks.setBuiltInShown[role.rawValue] = nil
                UILoadHooks.builtInSeen[role.rawValue] = nil
            }
        }
    }
}
