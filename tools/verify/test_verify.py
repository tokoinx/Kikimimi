# -*- coding: utf-8 -*-
# verify.py の試験。走らせ方: python3 tools/verify/test_verify.py
# 偽の swift と make を使う (本物の試験もアプリも走らせない)。並びも一時のフォルダに作る。
import json
import os
import subprocess
import sys
import tempfile
import unittest
from pathlib import Path

TOOL = str(Path(__file__).resolve().parent / "verify.py")
PASSED = "\t Executed 1413 tests, with 0 failures (0 unexpected) in 120.917 (121.188) seconds\n"
TWO_FAILED = """/x/Tests/FooTests.swift:12: error: -[CoreTests.FooTests testBar] : XCTAssertEqual failed: ("1") is not equal to ("2")
Test Case '-[CoreTests.FooTests testBar]' failed (0.010 seconds).
\t Executed 3 tests, with 1 failure (0 unexpected) in 0.1 (0.1) seconds
\t Executed 1413 tests, with 1 failure (0 unexpected) in 120.9 (121.1) seconds
"""
CHECKED = "LIBRARY: saving: ok (3 rows)\nLIBRARY CHECK OK\nTRAINING:   the training check took 121.1 s\nTRAINING CHECK OK\nUI LOAD OK\n"
BROKEN = ("LIBRARY CHECK OK\nTRAINING: rename: FAILED (no button)\nTRAINING CHECK FAILED: rename\n"
          "UI LOAD: sheet buttons that were not there at the first look: 1 (found after 0.3 s)\nmake: *** [check-ui] Error 7\n")


class VerifyTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.root = Path(self.folder.name)
        self.repo = self.root / "repo"
        self.repo.mkdir()
        (self.root / "bin").mkdir()
        self.fake("swift", PASSED, 0)
        self.fake("make", {"app": ("built\n", 0), "check-ui": (CHECKED, 0)})

    def tearDown(self):
        self.folder.cleanup()

    def fake(self, name, output, code=0):
        """決めた文を出して、決めた終了コードで終わる、偽の命令。make は、行き先 (app・check-ui) ごとに変える"""
        table = output if isinstance(output, dict) else {"": (output, code)}
        path = self.root / "bin" / name
        path.write_text(f"#!{sys.executable}\nimport sys\ntable = {table!r}\n"
                        f"text, code = table.get(sys.argv[-1]) or table['']\n"
                        f"open({str(self.root / 'calls.txt')!r}, 'a').write({name!r} + ' ' + sys.argv[-1] + '\\n')\n"
                        "sys.stdout.write(text)\nsys.exit(code)\n")
        path.chmod(0o755)

    def verify(self, *arguments):
        environment = dict(os.environ, PATH=f"{self.root / 'bin'}:{os.environ['PATH']}", HEAVY_QUEUE_DIR=str(self.root / "queue"))
        return subprocess.run([sys.executable, TOOL, *arguments], env=environment, capture_output=True, text=True)

    def run_all(self, *more):
        return self.verify("run", "--repo", str(self.repo), "--out", str(self.root / "out"), *more)

    def calls(self):
        return [line.split()[0] + " " + Path(line.split()[-1]).name for line in (self.root / "calls.txt").read_text().splitlines()]

    def test_everything_passes(self):
        result = self.run_all()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("1413 tests, 0 failures, 121 s; 2 CHECK OK and UI LOAD OK; training check 121 s\n", result.stdout)
        self.assertIn("VERIFY OK (full output: ", result.stdout)
        self.assertEqual(self.calls(), ["swift repo", "make app", "make check-ui"])
        self.assertEqual((self.root / "out" / "tests.txt").read_text(), PASSED)

    def test_a_failed_test_stops_the_rest_and_is_named(self):
        self.fake("swift", TWO_FAILED, 1)
        result = self.run_all()
        self.assertEqual(result.returncode, 1)
        self.assertIn("1413 tests, 1 failures", result.stdout)
        self.assertIn("test failed: FooTests.testBar", result.stdout)
        self.assertIn("XCTAssertEqual failed", result.stdout)
        self.assertIn("VERIFY FAILED: tests ended with exit code 1", result.stdout)
        self.assertEqual(self.calls(), ["swift repo"])

    def test_a_failed_app_check_shows_the_lines_and_the_exit_code(self):
        self.fake("make", {"app": ("built\n", 0), "check-ui": (BROKEN, 2)})
        result = self.run_all()
        self.assertEqual(result.returncode, 1)
        for text in ("1 CHECK OK, no UI LOAD OK", "late sheet buttons: 1 (found after 0.3 s)", "  TRAINING: rename: FAILED (no button)\n",
                     "  TRAINING CHECK FAILED: rename\n", "  make check-ui: exit 7\n", "VERIFY FAILED: app-check ended with exit code 2"):
            self.assertIn(text, result.stdout)

    def test_an_exit_code_of_zero_is_not_enough(self):
        self.fake("swift", "nothing was run\n", 0)
        self.assertIn("VERIFY FAILED: the output has no test count", self.run_all("--tests-only").stdout)
        self.fake("swift", PASSED, 0)
        self.fake("make", {"app": ("built\n", 0), "check-ui": ("LIBRARY CHECK OK\n", 0)})
        self.assertIn("VERIFY FAILED: the app check did not say UI LOAD OK", self.run_all().stdout)
        self.fake("make", {"app": ("built\n", 0), "check-ui": ("TRAINING: rename: FAILED (no button)\n" + CHECKED, 0)})
        self.assertIn("VERIFY FAILED: the output has lines that say something failed", self.run_all().stdout)

    def test_a_check_or_a_test_that_went_missing_is_said(self):
        self.assertEqual(self.run_all().returncode, 0)
        self.fake("swift", PASSED.replace("1413", "1400"), 0)
        self.fake("make", {"app": ("built\n", 0), "check-ui": ("LIBRARY CHECK OK\nUI LOAD OK\n", 0)})
        result = self.run_all()
        self.assertEqual(result.returncode, 0)
        self.assertIn("ATTENTION: fewer tests than the last time everything passed (1413 -> 1400)", result.stdout)
        self.assertIn("and are not now: TRAINING", result.stdout)

    def test_the_tests_only_run_keeps_the_names_of_the_checks(self):
        self.assertEqual(self.run_all().returncode, 0)
        result = self.run_all("--tests-only")
        self.assertIn("VERIFY OK (tests only)", result.stdout)
        self.assertNotIn("ATTENTION", result.stdout)
        kept = json.loads((self.repo / "build" / "verify" / "last-passed.json").read_text())
        self.assertEqual(kept, {"tests": 1413, "checks": ["LIBRARY", "TRAINING"]})

    def test_a_log_from_github_is_split_by_column(self):
        log = self.root / "log.txt"
        good = "".join(f"mac / Xcode 16.2\tUNKNOWN STEP\t2026-12-17T06:00:46.0364900Z {line}\n" for line in (PASSED + CHECKED).splitlines())
        bad = "".join(f"mac / Xcode 26.3\tsome step\t2026-12-17T06:00:46.0364900Z {line}\n" for line in (PASSED + BROKEN).splitlines())
        # 絵の字 (base64) の中の FAILED や SLOW は、落ちた行と見ない
        noise = "mac / Xcode 26.3\tsome step\t2026-12-17T06:00:46.0364900Z qUulX+l2FAILEDN5c3Ni0SLOW+yaxl\n"
        log.write_text(good + bad + noise)
        result = self.verify("summary", str(log))
        self.assertEqual(result.returncode, 0)
        self.assertIn("mac / Xcode 16.2: 1413 tests, 0 failures, 121 s; 2 CHECK OK and UI LOAD OK; training check 121 s\n", result.stdout)
        self.assertIn("mac / Xcode 26.3: 1413 tests, 0 failures, 121 s; 1 CHECK OK, no UI LOAD OK; late sheet buttons: 1", result.stdout)
        self.assertIn("  not in this column: TRAINING\n", result.stdout)
        self.assertNotIn("qUulX", result.stdout)


if __name__ == "__main__":
    unittest.main(verbosity=1)
