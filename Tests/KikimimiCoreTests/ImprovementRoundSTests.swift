import XCTest
@testable import KikimimiCore

/// 区切り S (読み直しで見つかった事の直し)
final class ImprovementTermsSpeedTests: XCTestCase {
    /// 作り物の 500 組 (原文 12 語ほど・訳 60 字ほど)。同じ種なら同じ物
    static func entries(_ count: Int) -> [RememberedTranslation] {
        var seed: UInt64 = 42
        func next(_ n: Int) -> Int {
            seed = seed &* 6364136223846793005 &+ 1442695040888963407
            return Int((seed >> 33) % UInt64(n))
        }
        let words = ["audit", "revenue", "contract", "team", "report", "partner", "review", "client", "risk", "sample",
                     "control", "payroll", "inventory", "subsidiary", "estimate", "goodwill", "impairment", "letter",
                     "bank", "confirm", "meeting", "monday", "friday", "plan", "budget", "test", "evidence", "file"]
        let pieces = ["監査", "収益", "契約", "チーム", "報告書", "担当者", "見直し", "顧客", "リスク", "サンプル", "統制",
                      "給与", "棚卸", "子会社", "見積り", "のれん", "減損", "確認状", "銀行", "会議", "計画", "予算", "証拠"] // l10n: keep
        let joints = ["を", "の", "は", "に", "で", "と", "が"] // l10n: keep
        func japanese() -> String {
            var s = ""
            while s.count < 58 { s += pieces[next(pieces.count)] + joints[next(joints.count)] }
            return s + "した。" // l10n: keep
        }
        return (0..<count).map { i in
            let source = (0..<12).map { _ in words[next(words.count)] }.joined(separator: " ") + "."
            return RememberedTranslation(source: source, sourceLanguage: "en", target: "ja", translation: japanese(),
                                         machine: japanese(), heldOut: false,
                                         updated: Date(timeIntervalSince1970: 1_800_000_000 + Double(i)))
        }
    }

    /// 500 組の数え方が、ゆるい上限 (20 秒) の中で終わる (分の単位に戻るのを止めるため)。かかった秒を印刷する
    func testFindOn500PairsIsBounded() {
        let entries = Self.entries(500)
        let started = Date()
        _ = ImprovementTerms.find(entries, target: "ja")
        let seconds = Date().timeIntervalSince(started)
        print(String(format: "TERMS-500: find took %.2f s", seconds))
        XCTAssertLessThan(seconds, 20)
    }
}

/// 区切り S の直し (S1〜S4・S6〜S10)
final class ImprovementRoundSTests: XCTestCase {
    private var dir: URL!

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("improve-s-" + UUID().uuidString)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    private func run(_ entries: [RememberedTranslation], generator: FakeGenerator) throws -> ImprovementRun {
        let state = ModelState(settings: [.reuseTranslationMemory: .bool(true)],
                               memory: TranslationMemory(sentences: entries))
        return try ImprovementRunner.run(ImprovementRequest(
            state: state, exams: [], language: .ja, generator: generator, modelName: "fake.gguf",
            proposals: ImprovementProposalStore(directory: dir.appendingPathComponent("p")),
            results: ExamResultStore(directory: dir.appendingPathComponent("r")), measure: false,
            date: ImprovementFixtures.date, detector: nil, promptVersion: .v2, llmRules: true, styleDetectors: []))
    }

    static func en(_ source: String, _ machine: String, _ person: String, minute: Int) -> RememberedTranslation {
        RememberedTranslation(source: source, sourceLanguage: "fr", target: "en", translation: person, machine: machine,
                              heldOut: false, updated: ImprovementFixtures.date.addingTimeInterval(Double(minute) * 60))
    }

    /// ほかの直し (原文の語はどれも 1 回だけ)。利用者は、いつも文の頭に Kindly を足す (文体の癖)
    static let outside: [RememberedTranslation] = [
        ("Alpha bravo charlie.", "See alpha.", "Kindly see alpha now."),
        ("Delta echo foxtrot.", "Call delta.", "Kindly call delta soon."),
        ("Golf hotel india.", "Book golf.", "Kindly book golf first."),
        ("Juliet kilo lima.", "Meet juliet.", "Kindly meet juliet there."),
        ("Mike november oscar.", "Ask mike.", "Kindly ask mike again."),
        ("Papa quebec romeo.", "Pay papa.", "Kindly pay papa back."),
        ("Sierra tango uniform.", "Visit sierra.", "Kindly visit sierra later.")
    ].enumerated().map { en($0.element.0, $0.element.1, $0.element.2, minute: 100 + $0.offset) }

    // MARK: S1

    /// 組が 3 つに足りない時: 訳せなかった行が原因なら untranslated だけ。全部訳せて直しと同じなら nearlySame
    func testNearlySameOnlyWhenTheTranslationsMatch() throws {
        let entries = ImprovementFixtures.termEntries()
        let none = FakeGenerator { p in p.system.hasPrefix("You study how") ? "- A rule.\n" : "nothing" }
        let a = try run(entries, generator: none)
        XCTAssertTrue(a.notices.contains(.untranslated(lines: 7, of: 7)))
        XCTAssertFalse(a.notices.contains { if case .nearlySame = $0 { return true } else { return false } }, "\(a.notices)")
        // 全部訳せて、どの訳も利用者の訳と同じ
        let persons = Dictionary(uniqueKeysWithValues: entries.map { ($0.source, $0.translation) })
        let same = FakeGenerator { p in
            if p.system.hasPrefix("You study how") { return "NONE" }
            var out = ""
            for line in p.user.components(separatedBy: "\n") {
                guard line.hasPrefix("["), let close = line.firstIndex(of: "]"),
                      let n = Int(line[line.index(after: line.startIndex)..<close]) else { continue }
                let source = line[line.index(after: close)...].trimmingCharacters(in: .whitespaces)
                out += "[\(n)] \(persons[source] ?? "?")\n"
            }
            return out
        }
        try? FileManager.default.removeItem(at: dir)
        let b = try run(entries, generator: same)
        XCTAssertTrue(b.notices.contains(.nearlySame(pairs: 0)), "\(b.notices)")
    }

    // MARK: S2 (訳す先が en の見本で、訳語の数え方の 3 つの条件)

    /// 文体の癖 (ほかの直しにも 3 割を超えて出る Kindly) は落ち、訳語 report が残る (落とさないと、同じ長さで見送りになる)
    func testStyleHabitIsDroppedForEnglish() {
        let members = [
            Self.en("Le rapport est en retard.", "The account is late.", "Kindly, the report is late.", minute: 1),
            Self.en("Envoyez ce rapport aujourd'hui.", "Send this account today.", "Kindly send this report today.", minute: 2),
            Self.en("Déposez un rapport maintenant.", "File an account now.", "Kindly file one report now.", minute: 3)
        ]
        let r = ImprovementTerms.find(members + Self.outside, target: "en")
        XCTAssertEqual(r.found.map { $0.source + " => " + $0.translation }, ["rapport => report"])
        XCTAssertEqual(r.skipped, [])
    }

    /// 同じ長さの候補が 2 つ残る時は、見送る
    func testAmbiguousForEnglish() {
        let members = [
            Self.en("La facture arrive.", "The bill comes.", "invoice ok; billing done", minute: 1),
            Self.en("Facture puis reçu.", "Bill then receipt.", "billing then invoice", minute: 2),
            Self.en("La facture et le reçu.", "The receipt and bill.", "the invoice and billing", minute: 3)
        ]
        let r = ImprovementTerms.find(members + Self.outside, target: "en")
        XCTAssertFalse(r.found.contains { $0.source == "facture" })
        XCTAssertTrue(r.skipped.contains(ImprovementTerms.Skipped(source: "facture", candidates: ["billing", "invoice"])),
                      "\(r.skipped)")
    }

    /// 材料の原文の半分を超えて出る原語は、外す (ほかの直しを足して半分以下になると、見つかる)
    func testCommonSourceIsSkippedForEnglish() {
        let merci = ["Anna", "Bob", "Carl", "Dora"].enumerated().map {
            Self.en("Merci, \($0.element).", "Thank you, \($0.element).", "Thanks, \($0.element).", minute: $0.offset)
        }
        XCTAssertFalse(ImprovementTerms.find(merci, target: "en").found.contains { $0.source == "merci" })
        let mixed = ImprovementTerms.find(merci + Array(Self.outside.prefix(4)), target: "en")
        XCTAssertEqual(mixed.found.first { $0.source == "merci" }?.translation, "Thanks")
    }

    // MARK: S3

    func testJapaneseTermCharacters() {
        for ok in ["Roblox Studio", "R&D", "Q&A", "監査手数料", "ロブロックス", "ＡＢＣ", "5%", "Ver.2", "A/B"] {
            XCTAssertTrue(ImprovementTerms.isJapaneseTerm(ok), ok)
        }
        for ng in ["確かめた", "監査 報酬", "監査、報酬", "「監査」", "監査・報酬", "Roblox  Studio", " R&D", "（監査）"] { // l10n: keep
            XCTAssertFalse(ImprovementTerms.isJapaneseTerm(ng), ng)
        }
        XCTAssertFalse(ImprovementTerms.isUsableTerm("a => b"))
        XCTAssertFalse(ImprovementTerms.isUsableTerm("a\nb"))
        XCTAssertFalse(ImprovementTerms.isUsableTerm("a\u{0007}b"))
        XCTAssertTrue(ImprovementTerms.isUsableTerm("R&D"))
    }

    // MARK: S9

    /// 英語へ訳す時、大文字と小文字を 1 つに数える (案の書き方は、いちばん多い書き方)
    func testCaseIsFoldedForEnglish() {
        let members = [
            Self.en("Le seuil est fixé.", "The threshold is set.", "Materiality is set.", minute: 1),
            Self.en("Ce seuil était bas.", "This threshold was low.", "This materiality was low.", minute: 2),
            Self.en("Le niveau du seuil.", "The level of the threshold.", "The materiality level.", minute: 3)
        ]
        let f = ImprovementTerms.find(members + Self.outside, target: "en").found.first { $0.source == "seuil" }
        XCTAssertEqual(f?.translation, "materiality")
        XCTAssertEqual(f?.personHits, 3)
        XCTAssertEqual(f?.support, 3)
    }

    // MARK: S6

    /// 手で書き換えたファイルでも、読むと上限の中に収まる。正しいファイルは、読んでも変わらない
    func testRulesAreLimitedWhenRead() throws {
        var rules: [[String: Any]] = (0..<12).map { ["text": "Rule \($0).", "target": "ja"] }
        rules.insert(["text": String(repeating: "a", count: 201), "target": "ja"], at: 0)
        rules.insert(["text": "Line one.\nLine two.", "target": "ja"], at: 0)
        rules.insert(["text": "rule 0", "target": "JA"], at: 1)
        rules.append(["text": "Unknown target.", "target": "xx"])
        rules.append(["text": "Mit Beispielen.", "target": "de",
                      "examples": ["a", "b", "c", "d", String(repeating: "x", count: 101)]])
        let data = try JSONSerialization.data(withJSONObject: ["version": 1, "rules": rules])
        let m = try JSONDecoder().decode(TranslationMemory.self, from: data)
        let ja = m.ruleList(target: "ja")
        XCTAssertEqual(ja.count, TranslationRule.maxPerTarget)
        XCTAssertEqual(ja.first?.text, "Line one. Line two.")
        XCTAssertFalse(ja.contains { $0.text.count > TranslationRule.maxLength })
        XCTAssertEqual(ja.filter { TranslationRule.normalized($0.text) == "rule 0" }.count, 1)
        XCTAssertTrue(m.rules.allSatisfy { TranslationTarget.known($0.target) != nil })
        XCTAssertEqual(m.ruleList(target: "de").first?.examples, ["a", "b", "c"])
        // 正しいファイルは、読んでも変わらない
        var good = TranslationMemory()
        good.setRule(text: "Use the plain form.", target: "ja", examples: ["It is done.", "We checked it."], origin: "x.y")
        let back = try JSONDecoder().decode(TranslationMemory.self, from: JSONEncoder().encode(good))
        XCTAssertEqual(back.rules, good.rules)
    }

    // MARK: S7

    /// 書く先の守り: 中・リンク越しの中・まだ無いファイル・外
    func testToolPathGuard() throws {
        let root = dir.appendingPathComponent("guard")
        let app = root.appendingPathComponent("app")
        try FileManager.default.createDirectory(at: app, withIntermediateDirectories: true)
        let link = root.appendingPathComponent("link")
        try FileManager.default.createSymbolicLink(at: link, withDestinationURL: app)
        XCTAssertTrue(ToolPaths.isInside(app.appendingPathComponent("report.json").path, folder: app.path))
        XCTAssertTrue(ToolPaths.isInside(link.appendingPathComponent("report.json").path, folder: app.path))
        XCTAssertTrue(ToolPaths.isInside(link.appendingPathComponent("new/deeper/report.json").path, folder: app.path))
        XCTAssertTrue(ToolPaths.isInside(app.path, folder: link.path))
        XCTAssertFalse(ToolPaths.isInside(root.appendingPathComponent("other/report.json").path, folder: app.path))
        XCTAssertFalse(ToolPaths.isInside(root.appendingPathComponent("app2/report.json").path, folder: app.path))
    }

    // MARK: S8

    func testExamToolArguments() throws {
        func parse(_ args: [String]) -> Result<ExamToolArguments, ExamToolArguments.UsageError> {
            ExamToolArguments.parse(["Kikimimi"] + args)
        }
        func message(_ args: [String]) -> String? {
            if case .failure(let e) = parse(args) { return e.message }
            return nil
        }
        let ok = try parse(["--exam", "standard-short", "--model", "m.gguf", "--roles", "translation",
                            "--rule", "fr-FR=Tutoyer.", "--rule", "en=Use contractions.", "--instructions", "Be brief."]).get()
        XCTAssertEqual(ok.roles, [.translation])
        XCTAssertEqual(ok.rules, [ExamToolArguments.Rule(target: "fr", text: "Tutoyer."),
                                  ExamToolArguments.Rule(target: "en", text: "Use contractions.")])
        XCTAssertEqual(ok.instructions, "Be brief.")
        XCTAssertNil(ok.auditInstructions)
        XCTAssertEqual(try parse(["--exam", "standard-short", "--rules-only"]).get().roles, [.audit])
        XCTAssertEqual(message(["--exam", "standard-short"]), ExamToolArguments.usage, "neither --rules-only nor --model")
        XCTAssertEqual(message(["--exam", "nope", "--rules-only"]), ExamToolArguments.usage)
        XCTAssertTrue(message(["--exam", "standard-short", "--rules-only", "--roles", "translation"])?
            .contains("nothing to run") == true)
        XCTAssertTrue(message(["--exam", "standard-short", "--model", "m", "--roles", "chat"])?.hasPrefix("usage: --roles") == true)
        XCTAssertTrue(message(["--exam", "standard-short", "--model", "m", "--rule", "enText"])?.hasPrefix("usage: --rule") == true)
        XCTAssertTrue(message(["--exam", "standard-short", "--model", "m", "--rule", "=Text"])?.hasPrefix("usage: --rule") == true)
        XCTAssertTrue(message(["--exam", "standard-short", "--model", "m", "--rule", "xx=Text"])?.contains("unknown target xx") == true)
        let many = (0...TranslationRule.maxPerTarget).flatMap { ["--rule", "en=Rule \($0)."] }
        XCTAssertTrue(message(["--exam", "standard-short", "--model", "m"] + many)?.contains("(tooMany)") == true)
        XCTAssertTrue(message(["--exam", "standard-short", "--model", "m", "--rule", "en=a", "--rule", "en=A"])?
            .contains("(duplicate)") == true)
    }

    /// 訳す先ごとの、前と違った行の数 (訳せなかった行も 1 つの訳として比べる)
    func testDifferingLines() {
        func line(_ id: String, _ target: String, _ output: String?) -> TranslationLineOutcome {
            TranslationLineOutcome(caseID: id, lines: [0], target: target, source: "s", reference: nil, output: output,
                                   kind: output == nil ? .untranslated : .translated)
        }
        func part(_ lines: [TranslationLineOutcome]) -> ExamTranslationPart {
            ExamTranslationPart(score: TranslationEvalScore(), byTarget: [:], lines: lines, details: [], cases: lines.count,
                                lineCount: lines.count, seconds: 0, referenceOnly: false)
        }
        let before = part([line("a", "ja", "x"), line("b", "ja", nil), line("c", "fr", "y")])
        let after = part([line("a", "ja", "x"), line("b", "ja", "z"), line("c", "fr", "y"), line("d", "fr", "w")])
        let d = ExamToolArguments.differingLines(before: before, after: after)
        XCTAssertEqual(d["ja"]?.differ, 1)
        XCTAssertEqual(d["ja"]?.of, 2)
        XCTAssertEqual(d["fr"]?.differ, 1, "a line that was not there before counts as different")
        XCTAssertEqual(d["fr"]?.of, 2)
    }

    // MARK: S10

    func testUnreadableAnswer() throws {
        XCTAssertTrue(ImprovementPrompt.isUnreadable("Here is what I found about the style.\n"))
        XCTAssertFalse(ImprovementPrompt.isUnreadable("NONE"))
        XCTAssertFalse(ImprovementPrompt.isUnreadable("- A rule.\n"))
        XCTAssertFalse(ImprovementPrompt.isUnreadable(""))
        let prose = ImprovementFixtures.generator(rules: "The person prefers short sentences.\n")
        let r = try run(ImprovementFixtures.termEntries(), generator: prose)
        XCTAssertTrue(r.notices.contains(.answerUnreadable), "\(r.notices)")
    }
}
