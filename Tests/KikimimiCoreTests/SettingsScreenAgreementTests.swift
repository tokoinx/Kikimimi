import Foundation
import XCTest
@testable import KikimimiCore

/// 設定の画面とチャットが食い違わない事を見る (設定の画面が元。チャットが合わせる)。
/// ソースを読む試験は、片方だけを変えた時に落ちる
final class ChatSettingsLabelGuardTests: XCTestCase {
    override func tearDown() {
        L10n.language = .en
        super.tearDown()
    }

    /// リポジトリの根 (Tests/KikimimiCoreTests/この.swift から 3 つ上)
    static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    static func read(_ path: String) throws -> String {
        try String(contentsOf: root.appendingPathComponent(path), encoding: .utf8)
    }

    /// 画面のコード (Sources/Kikimimi/Views/ の下の全部 (下のフォルダも) と KikimimiApp.swift)。
    /// チャットの窓 (ChatView.swift) は除く (チャットの文が在るので、そこに在っても設定の画面と同じとは言えない)
    static func screenSources() throws -> String {
        let views = root.appendingPathComponent("Sources/Kikimimi/Views")
        guard let walker = FileManager.default.enumerator(at: views, includingPropertiesForKeys: nil) else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        var files: [URL] = []
        for case let url as URL in walker where url.pathExtension == "swift" && url.lastPathComponent != "ChatView.swift" {
            files.append(url)
        }
        XCTAssertFalse(files.isEmpty)
        // 設定の窓のフォルダの中も読んでいる (下のフォルダを読み落とさない)
        XCTAssertTrue(files.contains { $0.lastPathComponent == "SettingsView.swift" }, "the settings window files were not read")
        var text = try files.map { try String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
        text += "\n" + (try read("Sources/Kikimimi/KikimimiApp.swift"))
        return text
    }

    /// 設定の窓のフォルダ
    static let settingsFolder = "Sources/Kikimimi/Views/Settings"

    /// 設定の窓のコード (Sources/Kikimimi/Views/Settings/ の全部。骨組みの SettingsView.swift と、項目ごとのファイル)
    static func settingsSources() throws -> String {
        let folder = root.appendingPathComponent(settingsFolder)
        let files = try FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil)
            .filter { $0.pathExtension == "swift" }
            .sorted { $0.lastPathComponent < $1.lastPathComponent }
        XCTAssertTrue(files.contains { $0.lastPathComponent == "SettingsView.swift" }, "SettingsView.swift must be in \(settingsFolder)")
        XCTAssertGreaterThan(files.count, 1, "the panes of the settings window must be in \(settingsFolder)")
        return try files.map { try String(contentsOf: $0, encoding: .utf8) }.joined(separator: "\n")
    }

    // MARK: 食い違い 1: ラベル

    /// チャットに出す設定のラベルの鍵と、タブの名前の鍵が、画面のコードに文字列として在る (設定の画面と同じ文)。
    /// 訳す先の名前が入る文 (自動の翻訳) は、下の試験で見る
    func testChatLabelsAreTheSettingsScreenLabels() throws {
        let screen = try Self.screenSources()
        var missing: [String] = []
        for key in SettingKey.allCases {
            guard let presentation = key.chatPresentation, presentation.labelKey != SettingLabels.autoTranslateKey else { continue }
            if !screen.contains("\"" + presentation.labelKey + "\"") { missing.append("\(key.rawValue): \(presentation.labelKey)") }
        }
        XCTAssertEqual(missing, [], "a chat label must be the same text as the label in Settings (or on the result screen). Change the chat label (SettingKey.chatPresentation) to the key the screen uses")
    }

    /// 設定の窓の左の列の名前は、チャットの札・チャットの指示の文と同じ所 (ChatSettingsPage.labelKey) から引く。
    /// 見逃す形: 左の列に名前を出す所が、title のほかに増えた時 (この試験は title の書き方と、項目の対応だけを見る)
    func testSidebarNamesComeFromTheChatPages() throws {
        let view = try Self.read("Sources/Kikimimi/Views/Settings/SettingsView.swift")
        XCTAssertTrue(view.contains("var title: String { page.label }"),
                      "the sidebar name (SettingsTab.title) must be ChatSettingsPage.label, so the chat names the panes as the screen does")
        XCTAssertTrue(view.contains("SettingsSidebarName(text: tab.title)"), "the sidebar must show SettingsTab.title")
        for page in ChatSettingsPage.allCases {
            XCTAssertTrue(view.contains("case .\(page.rawValue): return .\(page.rawValue)"),
                          "SettingsTab.page must map .\(page.rawValue) to the page of the same name")
        }
    }

    /// チャットの指示の文は、設定の 7 つの項目を、今の画面の言語の名前で渡す (日本語の画面なら「メモリ」「辞書」)
    func testChatSystemTextNamesThePanesInTheScreenLanguage() {
        let before = L10n.language
        defer { L10n.language = before }
        for language in [UILanguage.ja, .en, .de] {
            L10n.language = language
            let text = ChatPromptBuilder.systemText(catalog: ChatSettingsCatalog.items(), researchOn: false, hasPages: false)
            for page in ChatSettingsPage.allCases {
                let name = L10n.text(page.labelKey, in: language)
                XCTAssertTrue(text.contains("\(page.rawValue) = \"\(name)\""), "\(language): the chat must be told the name \(name)")
            }
            XCTAssertEqual(text, ChatPromptBuilder.systemText(catalog: ChatSettingsCatalog.items(), researchOn: false, hasPages: false),
                           "the same screen language must give the same text (prewarm and the real turn)")
        }
        L10n.language = .ja
        let ja = ChatPromptBuilder.systemText(catalog: ChatSettingsCatalog.items(), researchOn: false, hasPages: false)
        XCTAssertTrue(ja.contains("memory = \"メモリ\"") && ja.contains("dictionary = \"辞書\"") && ja.contains("models = \"モデル\""))
    }

    /// 訳す先の名前が入る文は、設定の画面のスイッチも、チャットの札も、同じ関数 (SettingLabels.autoTranslate) で作る
    func testAutoTranslateLabelIsBuiltInOnePlace() throws {
        let settings = try Self.settingsSources()
        let chatView = try Self.read("Sources/Kikimimi/Views/ChatView.swift")
        XCTAssertTrue(settings.contains("Toggle(SettingLabels.autoTranslate(target: model.translationLanguage), isOn: $model.autoTranslate)"),
                      "the auto-translate switch in Settings must use SettingLabels.autoTranslate(target:)")
        XCTAssertTrue(chatView.contains("item.label(translationLanguage: model.translationLanguage)"),
                      "the chat card must make its label with ChatSettingItem.label(translationLanguage:)")
        // アプリの側で、同じ文を別に組み立てていない
        let app = try Self.appSources()
        XCTAssertFalse(app.contains("\"Translate segments that are not in %1$@ into %2$@\""),
                       "build this label only with SettingLabels.autoTranslate(target:) (KikimimiCore)")
        // 札のラベルは、その関数の文と同じ。訳す先を変えると、文も変わる
        let item = try XCTUnwrap(ChatSettingsCatalog.items().first { $0.key == "autoTranslate" })
        for language in [UILanguage.ja, .en] {
            L10n.language = language
            for target in TranslationTarget.all {
                XCTAssertEqual(item.label(translationLanguage: target), SettingLabels.autoTranslate(target: target))
            }
        }
        L10n.language = .ja
        XCTAssertEqual(item.label(translationLanguage: "ja"), "日本語以外の区間を、日本語に翻訳する")
        XCTAssertEqual(item.label(translationLanguage: "ko"), "韓国語以外の区間を、韓国語に翻訳する")
    }

    /// 札のラベル: 役目の名前つき (「文字起こしのモデル」「監査・翻訳の LLM」「チャットの LLM」)。設定の画面のピッカーと同じ文
    func testRenamedLabels() throws {
        let items = ChatSettingsCatalog.items()
        L10n.language = .ja
        XCTAssertEqual(items.first { $0.key == "modelID" }?.label(translationLanguage: "ja"), "文字起こしのモデル")
        XCTAssertEqual(items.first { $0.key == "llmModelID" }?.label(translationLanguage: "ja"), "監査・翻訳の LLM")
        XCTAssertEqual(items.first { $0.key == "chatLLMModelID" }?.label(translationLanguage: "ja"), "チャットの LLM")
        let settings = try Self.settingsSources()
        XCTAssertTrue(settings.contains("Picker(L(\"Transcription model\"), selection: $model.modelID)"))
        XCTAssertTrue(settings.contains("Picker(L(\"Audit & translation LLM\"), selection: $model.llmModelID)"))
        XCTAssertTrue(settings.contains("Picker(L(\"Chat LLM\"), selection: $model.chatLLMModelID)"))
        // 頼んだ事をすぐ行うスイッチは、設定の画面にも在る (チャットの一覧には入れない)
        XCTAssertTrue(settings.contains("Toggle(L(\"Do what I ask right away\"), isOn: $model.chatAutoApply)"))
    }

    static func appSources() throws -> String {
        let folder = root.appendingPathComponent("Sources/Kikimimi")
        guard let walker = FileManager.default.enumerator(at: folder, includingPropertiesForKeys: nil) else {
            throw CocoaError(.fileReadNoSuchFile)
        }
        var text = ""
        for case let url as URL in walker where url.pathExtension == "swift" {
            text += try String(contentsOf: url, encoding: .utf8) + "\n"
        }
        return text
    }

    // MARK: 食い違い 3: 変えられない時

    /// 設定を止める物ではない `.disabled(` (取り込み中のボタン・空の欄の「追加」など)。中身は空白を 1 つにつめた形
    static let notSettingDisables: [String] = [
        "model.isBusy",
        "model.importingLLM",
        "model.importingAdapter",
        "newTermSource.trimmingCharacters(in: .whitespaces).isEmpty || newTermTranslation.trimmingCharacters(in: .whitespaces).isEmpty",
        "newWrong.trimmingCharacters(in: .whitespaces).isEmpty || newRight.trimmingCharacters(in: .whitespaces).isEmpty"
    ]
    /// 設定の部品を止める形 (AppModel の 1 つの関数を通す)
    static let availabilityDisable = try! NSRegularExpression(pattern: #"^model\.unavailableReason\(for: \.(\w+)\) != nil$"#)

    /// `.disabled(` の中身を集める (括弧の対を数え、行をまたいでもよい。行の注釈は外す)
    static func disabledArguments(in source: String) -> [String] {
        let text = source.components(separatedBy: "\n").map { line -> String in
            guard let range = line.range(of: "//") else { return line }
            return String(line[..<range.lowerBound])
        }.joined(separator: "\n")
        var found: [String] = []
        var rest = Substring(text)
        while let start = rest.range(of: ".disabled(") {
            var depth = 1
            var index = start.upperBound
            var inner = ""
            while index < rest.endIndex {
                let c = rest[index]
                if c == "(" { depth += 1 }
                if c == ")" { depth -= 1 }
                if depth == 0 { break }
                inner.append(c)
                index = rest.index(after: index)
            }
            found.append(inner.split(whereSeparator: { $0 == " " || $0 == "\n" || $0 == "\t" }).joined(separator: " "))
            rest = index < rest.endIndex ? rest[rest.index(after: index)...] : rest[rest.endIndex...]
        }
        return found
    }

    func testSettingsViewDisablesSettingsOnlyThroughTheAvailabilityFunction() throws {
        let source = try Self.settingsSources()
        var unknown: [String] = []
        var throughFunction: [String] = []
        for argument in Self.disabledArguments(in: source) {
            let ns = argument as NSString
            if let match = Self.availabilityDisable.firstMatch(in: argument, range: NSRange(location: 0, length: ns.length)) {
                throughFunction.append(ns.substring(with: match.range(at: 1)))
            } else if !Self.notSettingDisables.contains(argument) {
                unknown.append(argument)
            }
        }
        XCTAssertEqual(unknown, [], "a new .disabled( in the settings window (Sources/Kikimimi/Views/Settings). If it stops a setting's control, use model.unavailableReason(for: .<setting>) != nil (AppModel+Chat.swift), so the chat card follows it too. If it does not stop a setting, add it to ChatSettingsLabelGuardTests.notSettingDisables")
        XCTAssertEqual(Set(throughFunction), ["autoVADOff", "useAdapter"])
        for name in throughFunction { XCTAssertNotNil(SettingKey(rawValue: name), name) }
    }

    func testDisabledScannerItself() {
        let sample = """
            Toggle("a", isOn: $x)
                .disabled(model.unavailableReason(for: .useVAD) != nil)
            Button("b") {}
                .disabled(a.isEmpty
                          || f(b).isEmpty) // .disabled(not this)
            """
        XCTAssertEqual(Self.disabledArguments(in: sample), ["model.unavailableReason(for: .useVAD) != nil", "a.isEmpty || f(b).isEmpty"])
    }

    func testUnavailableReasonMessages() {
        L10n.language = .ja
        XCTAssertEqual(SettingUnavailableReason.needsOn(.useVAD).message, "先に「無音を飛ばす (VAD)」をオンにしてください。")
        XCTAssertEqual(SettingUnavailableReason.noAdapter.message, "差分が入っていません。先に設定で差分を追加してください。")
        L10n.language = .en
        XCTAssertEqual(SettingUnavailableReason.needsOn(.useVAD).message, "Turn on “Skip silence (VAD)” first.")
    }

    // MARK: 食い違い 2: 語彙のヒントの決まり

    func testInitialPromptRuleIsInTheDefinition() throws {
        let rule = try XCTUnwrap(SettingKey.initialPrompt.textRule)
        XCTAssertEqual(rule.maxLength, 400)
        XCTAssertEqual(ChatSettingsCatalog.initialPromptMaxLength, 400)
        let item = try XCTUnwrap(ChatSettingsCatalog.items().first { $0.key == "initialPrompt" })
        XCTAssertEqual(item.kind, .text(rule))
        XCTAssertNil(SettingKey.useVAD.textRule)
    }

    func testTextRuleForTheChat() throws {
        let rule = SettingTextRule(maxLength: 5)
        XCTAssertTrue(rule.accepts(""))
        XCTAssertTrue(rule.accepts("abcde"))
        XCTAssertTrue(rule.accepts("ききみみ語"))
        XCTAssertFalse(rule.accepts("abcdef"))
        XCTAssertFalse(rule.accepts("a\nb"))
        XCTAssertFalse(rule.accepts("a\tb"))
        XCTAssertFalse(rule.accepts("a\u{202E}b"))
        // 数え方は String.count (結合した 1 文字は 1)
        XCTAssertTrue(rule.accepts("e\u{301}e\u{301}e\u{301}e\u{301}e\u{301}"))
        let real = try XCTUnwrap(SettingKey.initialPrompt.textRule)
        XCTAssertTrue(real.accepts(String(repeating: "あ", count: 400)))
        XCTAssertFalse(real.accepts(String(repeating: "あ", count: 401)))
    }

    func testTextRuleForTheSettingsField() {
        let rule = SettingTextRule(maxLength: 5)
        // ふつうの入力は、そのまま
        XCTAssertEqual(rule.fieldValue(new: "abc", old: "ab"), "abc")
        XCTAssertEqual(rule.fieldValue(new: "abcde", old: "abcd"), "abcde")
        // 制御文字は空白 1 つに替える
        XCTAssertEqual(rule.fieldValue(new: "a\nb", old: "a"), "a b")
        XCTAssertEqual(rule.fieldValue(new: "a\tb\u{7}", old: ""), "a b ")
        // 上限を超えて長くなる入力は受けない (前の文のまま)
        XCTAssertEqual(rule.fieldValue(new: "abcdef", old: "abcde"), "abcde")
        XCTAssertEqual(rule.fieldValue(new: "abcdefgh", old: "ab"), "ab")
        // 替えた後で上限を超える物も
        XCTAssertEqual(rule.fieldValue(new: "abc\nde", old: "abc"), "abc")
        // 前から上限を超えている値: 短くする編集は受ける。長くする入力は受けない。同じ長さも受ける
        XCTAssertEqual(rule.fieldValue(new: "abcdefg", old: "abcdefgh"), "abcdefg")
        XCTAssertEqual(rule.fieldValue(new: "abcdefghi", old: "abcdefgh"), "abcdefgh")
        XCTAssertEqual(rule.fieldValue(new: "xbcdefgh", old: "abcdefgh"), "xbcdefgh")
        // 返した文を入れ直した後の 2 回目 (old と new が入れ替わる) は、そのまま返る (繰り返さない)
        XCTAssertEqual(rule.fieldValue(new: "abcde", old: "abcdef"), "abcde")
    }

    func testSettingsFieldUsesTheRuleOnChange() throws {
        let settings = try Self.settingsSources()
        XCTAssertTrue(settings.contains(".onChange(of: model.initialPrompt) { old, new in"))
        XCTAssertTrue(settings.contains("rule.fieldValue(new: new, old: old)"))
        XCTAssertTrue(settings.contains("if kept != new { model.initialPrompt = kept }"))
        // 保存の時・読む時には切らない
        let model = try Self.read("Sources/Kikimimi/AppModel.swift")
        XCTAssertTrue(model.contains("var initialPrompt: String { didSet { save(initialPrompt, .initialPrompt) } }"))
    }

    /// 「メモリ」の 3 つの欄 (チャット・翻訳・監査。設定の鍵は …Instructions) も、語彙のヒントと同じに、設定の定義の決まりを onChange で通す。
    /// 保存の時・読む時には切らない
    func testMemoryFieldsUseTheRuleOnChange() throws {
        let settings = try Self.settingsSources()
        let model = try Self.read("Sources/Kikimimi/AppModel.swift")
        for key in [SettingKey.chatInstructions, .translationInstructions, .auditInstructions] {
            let name = key.rawValue
            XCTAssertTrue(settings.contains(".onChange(of: model.\(name)) { old, new in"), name)
            XCTAssertTrue(settings.contains("guard let rule = SettingKey.\(name).textRule else { return }"), name)
            XCTAssertTrue(settings.contains("if kept != new { model.\(name) = kept }"), name)
            // 保存は didSet で (チャットのメモリは、その後に、待ってから先読みする)
            XCTAssertTrue(model.contains("var \(name): String { didSet { save(\(name), .\(name))"), name)
            // 欄は、その値に束ねてある
            XCTAssertTrue(settings.contains("text: $model.\(name), refused:"), name)
            // 決まりは 600 字・改行可
            let rule = try XCTUnwrap(key.textRule, name)
            XCTAssertEqual(rule.maxLength, 600, name)
            XCTAssertTrue(rule.allowsNewlines, name)
        }
    }

    // MARK: 食い違い 4: 画面の部品の置き忘れ

    /// 書き方が `$model.<鍵の名前>` でない設定の、画面の部品の書き方 (そのまま探す)
    static let otherControls: [SettingKey: [String]] = [
        // 結果の画面の「対訳」のチェック。読むのも書くのも AppModel の関数を通す (行の「訳」の印も見るため)
        .showBilingual: ["get: { model.showsBilingual(job) }", "set: { model.setShowsBilingual($0, for: job) }"],
        // 「練習」のメニューの「書き取りの欄を出す」。練習の係 (model.practice) の値を、その場で束ねて操作する
        .practiceDictation: ["@Bindable var practice = model.practice",
                             "Toggle(L(\"Show the dictation box\"), isOn: $practice.showsDictation)"]
    ]

    /// チャットから変えられる設定の 1 つ 1 つに、画面 (ChatView.swift を除く) の部品が在る。
    /// 部品を消して、チャットの札だけが残る形を止める。行の注釈 (// の後) は除いてから見る
    func testEveryChatSettingHasAControlOnScreen() throws {
        let screen = try Self.screenSources().components(separatedBy: "\n").map { line -> String in
            guard let range = line.range(of: "//") else { return line }
            return String(line[..<range.lowerBound])
        }.joined(separator: "\n")
        var missing: [String] = []
        for key in SettingKey.allCases where key.chatPresentation != nil {
            if let forms = Self.otherControls[key] {
                for form in forms where !screen.contains(form) { missing.append("\(key.rawValue): \(form)") }
            } else {
                let pattern = #"\$model\."# + key.rawValue + #"\b"#
                if screen.range(of: pattern, options: .regularExpression) == nil {
                    missing.append("\(key.rawValue): $model.\(key.rawValue)")
                }
            }
        }
        XCTAssertEqual(missing, [], "a setting the chat can change has no control on the screen (Sources/Kikimimi/Views, ChatView.swift excluded). Put the control back, or, if it is written another way, add that form to otherControls")
        // 書き方の表は、チャットから変えられる設定だけ
        for key in Self.otherControls.keys { XCTAssertNotNil(key.chatPresentation, key.rawValue) }
    }

    // MARK: 食い違い 5: 確認用の起動の画面の言語

    func testSelfTestUILanguageComesFromTheDefinition() throws {
        let language = try XCTUnwrap(UILanguage.selfTest, "SettingKey.uiLanguage selfTestValue must be one of the 13 UI languages")
        XCTAssertTrue(UILanguage.allCases.contains(language))
        guard case .string(let code)? = SettingKey.uiLanguage.definition.selfTestValue else { return XCTFail() }
        XCTAssertEqual(language.rawValue, code)
        let source = try Self.read("Sources/Kikimimi/UILanguageSetting.swift")
        XCTAssertTrue(source.contains("UILanguage.selfTest"))
        XCTAssertFalse(source.contains(".ja"), "read the self-test language from SettingKey.uiLanguage (UILanguage.selfTest)")
    }

    // MARK: 食い違い 5: 文が名指しする設定の窓の場所

    /// 設定の窓の項目の名前の鍵 (左の列と同じ。チャットの「設定を開く」の札も同じ鍵)
    static var paneNames: Set<String> { Set(ChatSettingsPage.allCases.map(\.labelKey)) }

    /// 画面の文が設定の窓の場所を言う時は「“<項目の名前>” in Settings」の形で、名前は今の 7 つの項目のどれか。
    /// ボタンも言う時は「with “<ボタン>” in “<項目>” in Settings」。設定の窓を "tab" と呼ばない (日本語は「タブ」と呼ばない)。
    /// 見逃す物: 場所を "above"・"below"・"here" (上の・下の・ここ) で言う文 (「?」の小さな窓は部品から離れて出るので、
    /// 指す物の名前で言う。2026-12-15 に直した)、項目の名前を言わない "in Settings" だけの文、ほかの言語の表の中の言い方
    /// (11 言語は、日本語と英語に合わせて人が直す)
    func testTextsNameTheCurrentSettingsPanes() throws {
        let ja = try XCTUnwrap(L10nTables.tables[.ja])
        let named = try NSRegularExpression(pattern: "“([^”]+)” in Settings")
        var wrong: [String] = []
        for key in ja.keys.sorted() where key.contains("Settings") && !key.contains("System Settings") {
            let range = NSRange(key.startIndex..., in: key)
            for match in named.matches(in: key, range: range) {
                guard let r = Range(match.range(at: 1), in: key) else { continue }
                let name = String(key[r])
                if name != "%@" && !Self.paneNames.contains(name) { wrong.append("\(name): \(key)") }
            }
        }
        XCTAssertEqual(wrong, [], "a text names a place in Settings that is not one of the panes \(Self.paneNames.sorted()). Use “<pane>” in Settings")
    }

    func testSettingsAreNotCalledTabs() throws {
        let ja = try XCTUnwrap(L10nTables.tables[.ja])
        let tab = try NSRegularExpression(pattern: "\\btabs?\\b", options: [.caseInsensitive])
        var wrong: [String] = []
        for (key, value) in ja where key.contains("Settings") && !key.contains("System Settings") {
            if tab.firstMatch(in: key, range: NSRange(key.startIndex..., in: key)) != nil { wrong.append(key) }
            if value.contains("タブ") { wrong.append(value) }
        }
        // 設定の窓の中の文 (鍵に "Settings" が無くても、設定の窓の場所を言う物)
        for (key, value) in ja where value.contains("」タブ") || value.contains("のタブ") {
            wrong.append(key)
        }
        XCTAssertEqual(wrong.sorted(), [], "Settings has panes, not tabs. Write “<pane>” in Settings (ja: 設定の「<項目>」)")
    }

    // MARK: 食い違い 6: チャットの札が開く項目

    /// 項目 → その項目の中身を描く型 (設定の窓のフォルダの中)。SettingsDetail が、この型を出す
    static let paneViews: [ChatSettingsPage: [String]] = [
        .general: ["GeneralSettingsForm"],
        .transcription: ["TranscriptionSettingsForm"],
        .llm: ["LLMSettingsForm"],
        .chat: ["ChatSettingsForm"],
        .memory: ["MemorySettingsForm", "MemoryRoleSection"],
        .dictionary: ["DictionarySettingsForm", "RememberedTranslationsSection", "LearnedCorrectionsSection"],
        .models: ["ModelsSettingsForm", "AdapterSection"]
    ]

    /// 型の本体の文 (struct の行から、次の行頭の struct・extension・enum の前まで)
    static func body(of name: String, in source: String) -> String? {
        guard let start = source.range(of: "\nstruct \(name)") else { return nil }
        let rest = source[start.upperBound...]
        let ends = ["\nstruct ", "\nextension ", "\nenum ", "\nprivate struct ", "\nfinal class "].compactMap { rest.range(of: $0)?.lowerBound }
        return String(rest[..<(ends.min() ?? rest.endIndex)])
    }

    /// チャットの一覧の各設定の page は、その設定の部品 ($model.<鍵>) が在る項目。
    /// チャットの「設定を開く」の札が、部品の無い項目を開かないように
    func testChatPagesAreWhereTheControlsAre() throws {
        let settings = try Self.settingsSources()
        let detail = try XCTUnwrap(Self.body(of: "SettingsDetail", in: settings))
        // 項目と、項目が出す型が、SettingsDetail と同じ
        for (page, views) in Self.paneViews {
            XCTAssertTrue(detail.contains(views[0] + "()"), "SettingsDetail must show \(views[0]) for \(page.rawValue)")
        }
        var wrong: [String] = []
        for key in SettingKey.allCases {
            guard let page = key.chatPresentation?.page else { continue }
            let owners = Self.paneViews.filter { _, views in
                views.contains { view in
                    guard let text = Self.body(of: view, in: settings) else { return false }
                    return text.range(of: "\\$model\\." + key.rawValue + "(?![A-Za-z0-9_])", options: .regularExpression) != nil
                }
            }.map(\.key)
            if owners != [page] {
                wrong.append("\(key.rawValue): page \(page.rawValue), control in \(owners.map(\.rawValue).sorted())")
            }
        }
        XCTAssertEqual(wrong, [], "SettingKey.chatPresentation.page must be the pane that has the control")
        // チャットの項目と、設定の窓の項目は 1 対 1
        XCTAssertEqual(ChatSettingsPage.allCases.count, Self.paneViews.count)
    }

    /// 読み上げ: 「?」は題を、「消す」は役目の名前を言う
    func testExplainAndClearButtonsSayWhatTheyAreFor() throws {
        let settings = try Self.settingsSources()
        let explain = try XCTUnwrap(Self.body(of: "ExplainButton", in: settings))
        XCTAssertTrue(explain.contains(".accessibilityLabel(Text(title))"))
        XCTAssertTrue(explain.contains(".accessibilityHint(Text(L(\"Show the explanation\")))"))
        let section = try XCTUnwrap(Self.body(of: "MemoryRoleSection", in: settings))
        XCTAssertTrue(section.contains(".accessibilityLabel(Text(L(\"%1$@. %2$@\", L(\"Clear\"), role.title)))"))
    }
}
