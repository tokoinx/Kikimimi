import XCTest
@testable import KikimimiCore

/// 例の選び方と、見つける仕組み (段 3a の 2 回目、区切り H3-b)
final class ImprovementExamplesTests: XCTestCase {
    static func pair(_ person: String, machine: String = "x") -> ImprovementEvidence {
        ImprovementEvidence(source: "s", machine: machine, person: person)
    }

    /// 鍵: た 3・す 2・い 1。A2 は A1 と初めの 4 字が同じ
    static let a1 = pair("監査の計画を決めた。"), a2 = pair("監査の計画を全部決めた。"), a3 = pair("数の合計を確かめた。")
    static let b1 = pair("利益の数を見直す。"), b2 = pair("報告の日付を見直す。"), c1 = pair("例外は一つも無い。")
    static let all = [a2, b2, c1, a1, b1, a3]

    /// 同じ入力なら同じ結果。数の多い鍵から、短い物 (同じ長さなら字の順) を 1 つずつ
    func testRotationIsDeterministic() {
        let first = ImprovementExamples.choose(Self.all, target: "ja")
        XCTAssertEqual(first.map(\.person), [Self.a3, Self.b1, Self.c1].map(\.person))
        XCTAssertEqual(ImprovementExamples.choose(Self.all.reversed(), target: "ja"), first, "the input order does not matter")
    }

    /// 2 巡目に入る。初めの 4 字が同じ物は飛ばす
    func testSecondRoundAndPrefixOverlap() {
        let picked = ImprovementExamples.choose(Self.all, target: "ja", count: 6).map(\.person)
        XCTAssertEqual(picked, [Self.a3, Self.b1, Self.c1, Self.a1, Self.b2].map(\.person))
        XCTAssertFalse(picked.contains(Self.a2.person))
    }

    /// 長さ (ja は 8〜40 字・ほかは 20〜90 字)・1 行・機械の訳と違う物だけ
    func testCandidateConditions() {
        let short = Self.pair("短い文だ。"), long = Self.pair(String(repeating: "長", count: 40) + "。")
        let multi = Self.pair("一行目の文です。\n二行目の文です。"), same = Self.pair("同じ訳の文になった。", machine: "同じ訳の文になった。")
        XCTAssertEqual(ImprovementExamples.choose([short, long, multi, same, Self.a1], target: "ja"), [])
        let en = ["This one is short.", "We checked the bank letters last week.", "The team agreed to fix the error."]
            .map { Self.pair($0) }
        XCTAssertEqual(ImprovementExamples.choose(en, target: "en").map(\.person),
                       ["The team agreed to fix the error.", "We checked the bank letters last week."])
        XCTAssertEqual(ImprovementExamples.endingKey("We checked IT, Again!", byCharacter: false), "again")
    }

    /// 条件つき。2 つ取れなければ空。例は利用者の訳と 1 字も違わない (前後の空白と改行のたたみは除く)
    func testConditionAndMinimum() {
        let polite = ImprovementExamples.choose(Self.all, target: "ja", matching: { $0.hasSuffix("す。") })
        XCTAssertEqual(polite.map(\.person), [Self.b1, Self.b2].map(\.person))
        XCTAssertEqual(ImprovementExamples.choose(Self.all, target: "ja", matching: { $0.hasSuffix("い。") }), [])
        let padded = Self.pair("  監査の計画を決めた。 "), other = Self.pair("数の合計を確かめた。")
        XCTAssertEqual(ImprovementExamples.choose([padded, other], target: "ja").map(ImprovementExamples.example),
                       ["数の合計を確かめた。", "監査の計画を決めた。"])
    }
}

final class StyleDetectorTests: XCTestCase {
    static func detect(person: [String], machine: [String], target: String = "ja") -> StyleFinding? {
        StyleDetector.applicable(to: target).lazy.compactMap { $0.detect(StyleInput(person: person, machine: machine),
                                                                         target: target) }.first
    }

    /// 作り物の見本 (全部 だ・である調) で ja.endings.plain が出る
    func testSyntheticSampleFindsPlain() throws {
        let samples = try ImprovementFixtures.syntheticSamples()
        let f = try XCTUnwrap(Self.detect(person: samples.map(\.person), machine: samples.compactMap(\.machine)))
        XCTAssertEqual(f.origin, "ja.endings.plain")
        XCTAssertEqual(f.text, StyleDetector.plainRuleText)
        XCTAssertGreaterThanOrEqual(f.personCounted, 5)
        XCTAssertGreaterThanOrEqual(Double(f.personHits) / Double(f.personCounted), 0.8)
        XCTAssertTrue(f.matches("監査を終えた。"))
        XCTAssertFalse(f.matches("監査を終えました。"))
    }

    /// 逆向き (利用者が です・ます) の小さな見本で ja.endings.polite。半々・機械がもう同じ書き方・ja でない時は出ない
    func testPoliteHalfAlreadyAndOtherTargets() {
        let polite = ["確かめました。", "終わりです。", "送ってください。", "見直しましょう。", "ありませんでした。"]
        let plain = ["確かめた。", "終わりだ。", "送る。", "見直そう。", "無かった。"]
        XCTAssertEqual(Self.detect(person: polite, machine: plain)?.origin, "ja.endings.polite")
        XCTAssertNil(Self.detect(person: Array(polite.prefix(3)) + Array(plain.prefix(3)), machine: plain))
        XCTAssertNil(Self.detect(person: plain, machine: plain), "the machine already writes the plain form")
        XCTAssertNil(Self.detect(person: plain, machine: polite, target: "en"))
        XCTAssertNil(Self.detect(person: Array(plain.prefix(4)), machine: polite), "fewer than 5 counted")
    }

    /// 文末の見分け: 体言止めは数えない。「〜ですか」「〜ですね」は敬体。終わりのかっこ・句読点は取る
    func testJapaneseEndings() {
        XCTAssertNil(StyleDetector.japaneseEnding("重要性の水準。"))
        XCTAssertNil(StyleDetector.japaneseEnding("5% の水準"))
        XCTAssertEqual(StyleDetector.japaneseEnding("これで良いですか？"), .polite)
        XCTAssertEqual(StyleDetector.japaneseEnding("良い天気ですね。"), .polite)
        XCTAssertEqual(StyleDetector.japaneseEnding("「もう送りました」"), .polite)
        XCTAssertEqual(StyleDetector.japaneseEnding("確かめたよね。"), .plain)
        XCTAssertEqual(StyleDetector.japaneseEnding("監査を終えた。"), .plain)
    }
}
