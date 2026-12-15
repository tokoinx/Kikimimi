import Foundation
import XCTest
@testable import KikimimiCore

/// CI の 3000 行の段の中身 (tools/ci/ui-load-check.sh) の分かれ道を、偽のアプリで動かして見る。
/// 偽のアプリは、呼ばれた回ごとに、決めた行を出し、決めた終了コードで終わる小さな sh (一時のフォルダに作る)
final class UILoadCheckScriptTests: XCTestCase {
    /// リポジトリの根 (このファイルから 3 つ上)
    private static let root = URL(fileURLWithPath: #filePath)
        .deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()

    /// 偽のアプリ: 呼ばれた回 n を数え、引数を calls に 1 行ずつ足し、out<n> を標準エラーへ出し、code<n> で終わる
    private static let fakeApp = """
    #!/bin/sh
    dir="$(dirname "$0")"
    n=$(( $(cat "$dir/count" 2>/dev/null || echo 0) + 1 ))
    echo "$n" > "$dir/count"
    echo "$*" >> "$dir/calls"
    [ -f "$dir/out$n" ] && cat "$dir/out$n" >&2
    exit "$(cat "$dir/code$n" 2>/dev/null || echo 99)"
    """

    private struct Result {
        let code: Int32
        let output: String
        let calls: [String]
    }

    /// 偽のアプリの回ごとの (出す行, 終了コード) を決めて、スクリプトを走らせる
    private func run(_ rounds: [(String, Int32)]) throws -> Result {
        let dir = FileManager.default.temporaryDirectory
            .appendingPathComponent("ui-load-check-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let app = dir.appendingPathComponent("FakeApp")
        try Self.fakeApp.write(to: app, atomically: true, encoding: .utf8)
        try FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: app.path)
        for (index, round) in rounds.enumerated() {
            try (round.0 + "\n").write(to: dir.appendingPathComponent("out\(index + 1)"), atomically: true, encoding: .utf8)
            try "\(round.1)\n".write(to: dir.appendingPathComponent("code\(index + 1)"), atomically: true, encoding: .utf8)
        }
        let process = Process()
        process.executableURL = URL(fileURLWithPath: "/bin/bash")
        process.arguments = [Self.root.appendingPathComponent("tools/ci/ui-load-check.sh").path,
                             app.path, "/audio.wav",
                             dir.appendingPathComponent("report.txt").path,
                             dir.appendingPathComponent("shots").path,
                             dir.appendingPathComponent("run1.log").path,
                             dir.appendingPathComponent("remeasure.txt").path]
        let pipe = Pipe()
        process.standardOutput = pipe
        process.standardError = pipe
        try process.run()
        let data = pipe.fileHandleForReading.readDataToEndOfFile()
        process.waitUntilExit()
        let calls = (try? String(contentsOf: dir.appendingPathComponent("calls"), encoding: .utf8)) ?? ""
        return Result(code: process.terminationStatus,
                      output: String(decoding: data, as: UTF8.self),
                      calls: calls.split(separator: "\n").map(String.init))
    }

    private static let slowLine = "UI LOAD: SLOW (one-line stop: max 415 ms > 300 ms)"

    /// 1. 1 回目が 0 → 0。測り直さない
    func testPassOnTheFirstRun() throws {
        let result = try run([("UI LOAD OK", 0)])
        XCTAssertEqual(result.code, 0, result.output)
        XCTAssertEqual(result.calls.count, 1, result.output)
        XCTAssertTrue(result.calls[0].contains("--screenshots"))
        XCTAssertFalse(result.calls[0].contains("--load-only"))
        XCTAssertFalse(result.output.contains("UI LOAD RETRY: "), result.output)
    }

    /// 2. 1 回目が 5 で「SLOW ONLY」在り、測り直しが 0 → 0。2 回目は --load-only 付き・--screenshots 無し
    func testSlowOnlyThenRemeasurePasses() throws {
        let result = try run([(Self.slowLine + "\n" + UILoadExit.slowOnlyLine, UILoadExit.slow.rawValue),
                              ("UI LOAD OK", 0)])
        XCTAssertEqual(result.code, 0, result.output)
        XCTAssertEqual(result.calls.count, 2, result.output)
        let second = result.calls[1]
        XCTAssertTrue(second.contains("--load-only"), second)
        XCTAssertFalse(second.contains("--screenshots"), second)
        XCTAssertTrue(second.contains("remeasure.txt"), second)
        XCTAssertTrue(result.output.contains("::warning title=UI load was SLOW on the first run::" + Self.slowLine), result.output)
        // 合図の行は、警告にしない
        XCTAssertFalse(result.output.contains("::warning title=UI load was SLOW on the first run::" + UILoadExit.slowOnlyLine),
                       result.output)
        XCTAssertTrue(result.output.contains("UI LOAD RETRY: the first run was SLOW (exit code 5)"), result.output)
        XCTAssertTrue(result.output.contains("UI LOAD RETRY: the second measurement passed"), result.output)
    }

    /// 3. 1 回目が 5 で「SLOW ONLY」在り、測り直しも 5 → 5
    func testSlowOnlyThenRemeasureSlowAgain() throws {
        let result = try run([(Self.slowLine + "\n" + UILoadExit.slowOnlyLine, UILoadExit.slow.rawValue),
                              (Self.slowLine + "\n" + UILoadExit.slowOnlyLine, UILoadExit.slow.rawValue)])
        XCTAssertEqual(result.code, UILoadExit.slow.rawValue, result.output)
        XCTAssertEqual(result.calls.count, 2, result.output)
        XCTAssertTrue(result.output.contains("UI LOAD RETRY: the second measurement ended with exit code 5"), result.output)
    }

    /// 4. 1 回目が 5 で「SLOW ONLY」無し (ほかの確認も落ちた) → 5。測り直さない
    func testSlowWithAnotherFailureIsNotRemeasured() throws {
        let result = try run([(Self.slowLine + "\nLIBRARY CHECK FAILED", UILoadExit.slow.rawValue),
                              ("UI LOAD OK", 0)])
        XCTAssertEqual(result.code, UILoadExit.slow.rawValue, result.output)
        XCTAssertEqual(result.calls.count, 1, result.output)
        XCTAssertTrue(result.output.contains("::warning title=UI load was SLOW on the first run::" + Self.slowLine), result.output)
        XCTAssertTrue(result.output.contains("UI LOAD RETRY: not measuring again, because another check also failed"), result.output)
    }

    /// 5. 1 回目が 7 → 7。測り直さない
    func testOtherCodeIsNotRemeasured() throws {
        let result = try run([("LIBRARY CHECK FAILED", UILoadExit.library.rawValue), ("UI LOAD OK", 0)])
        XCTAssertEqual(result.code, UILoadExit.library.rawValue, result.output)
        XCTAssertEqual(result.calls.count, 1, result.output)
        XCTAssertFalse(result.output.contains("UI LOAD RETRY: "), result.output)
    }
}
