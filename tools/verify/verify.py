#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""試験・アプリ作り・アプリの確認を 1 つの命令で行い、結果を数行にまとめる道具。

使い方:
  verify.py run [--repo 場所] [--tests-only] [--out 置き場]
  verify.py summary ファイル [ファイル …]

run      全部の試験 → make app → make check-ui を、順番待ちの道具 (tools/heavy/heavy.py) を通して走らせる。
         落ちたら、そこで止まる。出力の全文は --out (無ければ <場所>/build/verify/<月日-時刻>/) に残る。
         全部通れば 0、落ちた物が在れば 1 で終わる。終了コードが 0 でも、試験の件数や「UI LOAD OK」が出力に無ければ、落ちた物と見る。
         前に通った時に在った確認が今度は無い・試験の数が減った時は、ATTENTION を出す (<場所>/build/verify/last-passed.json と比べる)
summary  出来ている出力を読んで、同じ形でまとめる。手で走らせた出力と、GitHub の記録 (gh run view <ID> --log) が読める。
         GitHub の記録は、列 (ジョブ) ごとに分け、片方の列にしか無い確認も出す
"""
import argparse
import json
import re
import subprocess
import sys
import time
from pathlib import Path

HEAVY = Path(__file__).resolve().parent.parent / "heavy" / "heavy.py"
MOST_LINES = 12
WIDTH = 400

# GitHub の記録の行: 列の名前・段の名前・時刻と文が、タブで分かれている
GITHUB_LINE = re.compile(r"^([^\t]+)\t[^\t]*\t﻿?\d{4}-\d\d-\d\dT[\d:.]+Z ?(.*)$")
EXECUTED = re.compile(r"Executed (\d+) tests?, with (\d+) failures? \(\d+ unexpected\) in ([\d.]+)")
FAILED_TEST = re.compile(r"^Test Case '-\[(?:\w+\.)?(\w+ \w+)\]' failed")
CODE_PROBLEM = re.compile(r"\.swift:\d+(?::\d+)?: error: |^error: ")
CHECK_OK = re.compile(r"^([A-Z][A-Z ]*) CHECK OK\b")
# 落ちた事を言う行 (GitHub の記録には絵の字 (base64) も在るので、語の前後まで見る)
BAD = re.compile(r"(?:^|[ :])FAILED(?:[ :]|$)|: NG \(|^UI LOAD: SLOW|^UI LOAD RETRY: "
                 r"|^UI LOAD: .*(?:DID NOT STOP|STOPPED TOO EARLY|STOPPED AWAY|DID NOT CONTINUE)")
TOOK = re.compile(r"the training check took ([\d.]+) s")
LATE = re.compile(r"^UI LOAD: sheet buttons that were not there at the first look: (.*)")
MAKE_ERROR = re.compile(r"\*\*\* \[(\S+)\] Error (\d+)")


class Findings:
    """1 つの走り (手元の 1 回分、または GitHub の 1 つの列) から読み取った事"""

    def __init__(self):
        self.tests = None      # (件数, 失敗, 秒)
        self.checks = []       # 通った確認の名前
        self.load_ok = False
        self.bad = []          # 落ちた事を言う行
        self.notes = []

    def read(self, line):
        line = line.rstrip()
        found = EXECUTED.search(line)
        if found:
            count, failures, seconds = int(found[1]), int(found[2]), float(found[3])
            if self.tests is None or count >= self.tests[0]:
                self.tests = (count, failures, seconds)
            return
        found = CHECK_OK.match(line)
        if found:
            if found[1] not in self.checks:
                self.checks.append(found[1])
            return
        if line == "UI LOAD OK":
            self.load_ok = True
            return
        found = TOOK.search(line)
        if found:
            self.notes.append(f"training check {float(found[1]):.0f} s")
        found = LATE.match(line)
        if found:
            self.notes.append(f"late sheet buttons: {found[1]}")
        found = MAKE_ERROR.search(line)
        if found:
            self.add_bad(f"make {found[1]}: exit {found[2]}")
        found = FAILED_TEST.match(line)
        if found:
            self.add_bad(f"test failed: {found[1].replace(' ', '.')}")
        elif CODE_PROBLEM.search(line) or (BAD.search(line) and "echo" not in line):
            self.add_bad(line.strip())

    def add_bad(self, line):
        if line not in self.bad:
            self.bad.append(line)

    def text(self, name=""):
        parts = []
        if self.tests:
            parts.append(f"{self.tests[0]} tests, {self.tests[1]} failures, {self.tests[2]:.0f} s")
        if self.checks or self.load_ok:
            parts.append(f"{len(self.checks)} CHECK OK" + (" and UI LOAD OK" if self.load_ok else ", no UI LOAD OK"))
        lines = [(f"{name}: " if name else "") + ("; ".join(parts + self.notes) or "no test count and no app check in the output")]
        lines += ["  " + line[:WIDTH] for line in self.bad[:MOST_LINES]]
        if len(self.bad) > MOST_LINES:
            lines.append(f"  … {len(self.bad) - MOST_LINES} more lines")
        return "\n".join(lines)


def read_files(paths):
    """列の名前 → 読み取った事。手元の出力の列の名前は空 (何枚でも、1 つの走りと見る)"""
    groups = {}
    for path in paths:
        with open(path, encoding="utf-8", errors="replace") as lines:
            for line in lines:
                found = GITHUB_LINE.match(line)
                name, text = (found[1], found[2]) if found else ("", line)
                groups.setdefault(name, Findings()).read(text)
    return groups


def summary(arguments):
    groups = read_files(arguments.files)
    if len(groups) > 1 and groups.get("") and not (groups[""].tests or groups[""].checks or groups[""].bad):
        groups.pop("")
    every = []
    for group in groups.values():
        every += [name for name in group.checks if name not in every]
    for name, group in groups.items():
        print(group.text(name))
        missing = [check for check in every if check not in group.checks]
        if missing and len(groups) > 1:
            print(f"  not in this column: {', '.join(missing)}")
    return 0


def run(arguments):
    repo = Path(arguments.repo).resolve()
    keep = repo / "build" / "verify"
    out = Path(arguments.out).resolve() if arguments.out else keep / time.strftime("%m%d-%H%M%S")
    out.mkdir(parents=True, exist_ok=True)
    steps = [("tests", ["swift", "test", "--package-path", str(repo)])]
    if not arguments.tests_only:
        steps += [("app", ["make", "-C", str(repo), "app"]), ("app-check", ["make", "-C", str(repo), "check-ui"])]
    logs = []
    problem = None
    for name, command in steps:
        log = out / f"{name}.txt"
        logs.append(log)
        code = subprocess.run([sys.executable, str(HEAVY), "run", "--name", f"{repo.name} {name}", "--log", str(log), "--", *command]).returncode
        sys.stdout.flush()
        if code:
            problem = f"{name} ended with exit code {code}"
            break
    found = read_files([log for log in logs if log.exists()]).get("", Findings())
    print(found.text())
    if not problem:
        if not found.tests or found.tests[0] == 0 or found.tests[1]:
            problem = "the output has no test count, or tests failed"
        elif not arguments.tests_only and not (found.load_ok and found.checks):
            problem = "the app check did not say UI LOAD OK"
        elif found.bad:
            problem = "the output has lines that say something failed"
    last = keep / "last-passed.json"
    if problem:
        print(f"VERIFY FAILED: {problem} (full output: {out})")
        return 1
    before = json.loads(last.read_text(encoding="utf-8")) if last.exists() else {}
    if before.get("tests", 0) > found.tests[0]:
        print(f"ATTENTION: fewer tests than the last time everything passed ({before['tests']} -> {found.tests[0]})")
    missing = [] if arguments.tests_only else [name for name in before.get("checks", []) if name not in found.checks]
    if missing:
        print(f"ATTENTION: these checks were there the last time everything passed, and are not now: {', '.join(missing)}")
    keep.mkdir(parents=True, exist_ok=True)
    checks = before.get("checks", []) if arguments.tests_only else found.checks
    last.write_text(json.dumps({"tests": found.tests[0], "checks": checks}, ensure_ascii=False), encoding="utf-8")
    print(f"VERIFY OK{' (tests only)' if arguments.tests_only else ''} (full output: {out})")
    return 0


def main():
    parser = argparse.ArgumentParser(prog="verify.py", description="Run the tests and the app check with one command, and sum up the output.")
    parts = parser.add_subparsers(dest="what", required=True)
    runner = parts.add_parser("run")
    runner.add_argument("--repo", default=".")
    runner.add_argument("--out")
    runner.add_argument("--tests-only", action="store_true")
    reader = parts.add_parser("summary")
    reader.add_argument("files", nargs="+")
    arguments = parser.parse_args()
    return run(arguments) if arguments.what == "run" else summary(arguments)


if __name__ == "__main__":
    sys.exit(main())
