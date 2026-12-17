#!/usr/bin/env python3
# -*- coding: utf-8 -*-
"""重い仕事 (組み立て・試験・LLM の測り・アプリの確認) を、1 つずつ、来た順に走らせる道具。

なぜ: 重い仕事が重なると、時間を測る確認が落ち、LLM はメモリを取り合う。「鍵のフォルダを作れた者が走る」形は、
返し忘れると皆が止まり (2026-12-16 に 50 分)、来た順にもならない (2026-12-17 に 33 分、後から来た仕事に抜かれた)。
この道具は、札を順に並べ、札の持ち主のプロセスが終われば、その札を無い物と見る。返し忘れは起きない。

使い方:
  heavy.py run [--name 名前] [--log ファイル] [--show 正規表現] [--also-lock フォルダ] -- 命令 [引数 …]
  heavy.py status

  --name       並びと記録に出す名前 (無ければ命令の頭)
  --log        命令の出力をこのファイルに書く (画面には出さない)。終わりに、終了コード・待った秒・走った秒を 1 行出す
  --show       --log の時だけ: 出力の中で、これに当たる行を、終わりに出す (40 行・1 行 400 字まで)
  --also-lock  「作れた者が持つ」形の鍵のフォルダも、走る間だけ持つ (前からの台本と、順番を守るため)

終了コードは、命令の物。待つ間・走る間に止められたら (SIGTERM など)、命令も止めて、札を消す。
git・gh・rm・sudo などと、「sh -c 文」の形は受け取らない (理由は refusal の注釈)。つなげたい時は、台本のファイルにして渡す。
並びの置き場: 環境変数 HEAVY_QUEUE_DIR、無ければ ~/Library/Caches/heavy-queue。記録は history.jsonl (名前ごとの前の時間を status に出す)。
ほかのプロジェクトからも、この 1 つのファイルだけで使える (Python 3.9 から。ほかに要る物は無い)。
"""
import argparse
import contextlib
import fcntl
import json
import os
import re
import signal
import subprocess
import sys
import time
from pathlib import Path

POLL_SECONDS = 2.0
SHOW_LINES = 40
SHOW_WIDTH = 400
REFUSED_PROGRAMS = {"git", "gh", "rm", "sudo", "env", "xargs", "xcrun", "tccutil"}
REFUSED_TARGETS = {"install", "clean", "reset"}
SHELLS = {"sh", "bash", "zsh", "dash", "ksh"}


def queue_folder():
    return Path(os.environ.get("HEAVY_QUEUE_DIR") or Path.home() / "Library/Caches/heavy-queue")


@contextlib.contextmanager
def locked(folder):
    """並びを読み書きする間だけの鍵 (プロセスが終われば、OS が外す)"""
    folder.mkdir(parents=True, exist_ok=True)
    with open(folder / ".lock", "w") as handle:
        fcntl.flock(handle, fcntl.LOCK_EX)
        yield


def born(pid):
    """そのプロセスの始まった時刻の字。居なければ空。番号の使い回しを見分けるために、番号と組で覚える。
    終わったのに、親がまだ片づけていないプロセス (ps の状態が Z) も、居ない物と見る"""
    found = subprocess.run(["/bin/ps", "-o", "stat=,lstart=", "-p", str(pid)], capture_output=True, text=True, env={"LC_ALL": "C"})
    state, _, started = found.stdout.strip().partition(" ")
    return "" if state.startswith("Z") else started.strip()


def person(pid):
    return {"pid": pid, "born": born(pid)}


def alive(who):
    return bool(who) and bool(who.get("born")) and born(who["pid"]) == who["born"]


def write(path, ticket):
    spare = path.with_suffix(".new")
    spare.write_text(json.dumps(ticket, ensure_ascii=False), encoding="utf-8")
    os.replace(spare, path)


def read(path):
    try:
        return json.loads(path.read_text(encoding="utf-8"))
    except (OSError, ValueError):
        return None


def living(folder, first_only=False):
    """生きている札を、来た順に返し、持ち主の居ない札は消す (鍵の中で呼ぶ)"""
    found = []
    for path in sorted(folder.glob("*.ticket")):
        ticket = read(path)
        if ticket and (alive(ticket.get("owner")) or alive(ticket.get("child"))):
            found.append((path, ticket))
            if first_only:
                break
        else:
            path.unlink(missing_ok=True)
    return found


def history(folder):
    rows = []
    with contextlib.suppress(OSError):
        for line in (folder / "history.jsonl").read_text(encoding="utf-8").splitlines():
            with contextlib.suppress(ValueError):
                rows.append(json.loads(line))
    return rows


def span(seconds):
    seconds = int(seconds)
    return f"{seconds} s" if seconds < 60 else f"{seconds // 60} m {seconds % 60:02d} s"


def refusal(command):
    """受け取らない命令なら、その理由。無ければ None。
    命令の前に確認や拒否をする仕組み (この Mac の「門」など) は、道具の中で走る命令までは見ない。
    送る・消す・権限を変える命令をこの道具で包むと、確認なしで走ってしまうので、初めから受け取らない"""
    program = os.path.basename(command[0])
    if program in REFUSED_PROGRAMS:
        return f"{program} is not a heavy job. Run it by itself"
    if program == "make" and REFUSED_TARGETS & set(command[1:]):
        return "this make target changes or removes things. Run it by itself"
    if program in SHELLS:
        for word in command[1:]:
            if not word.startswith("-"):
                break
            if not word.startswith("--") and "c" in word:
                return f"{program} -c hides the command. Put it in a script file, or pass the command itself"
    return None


class Stopped(Exception):
    def __init__(self, number):
        super().__init__(number)
        self.number = number


def run(arguments):
    folder = queue_folder()
    command = arguments.command[1:] if arguments.command[:1] == ["--"] else arguments.command
    if not command:
        raise SystemExit("heavy.py run: no command after --")
    reason = refusal(command)
    if reason:
        print(f"heavy.py: {reason}.", file=sys.stderr)
        return 2
    name = arguments.name or os.path.basename(command[0])

    def stop(number, _frame):
        raise Stopped(number)

    for number in (signal.SIGTERM, signal.SIGINT, signal.SIGHUP):
        signal.signal(number, stop)

    came = time.time()
    ticket = {"name": name, "owner": person(os.getpid()), "came": came, "started": None, "child": None, "folder": os.getcwd(),
              "also": arguments.also_lock}
    with locked(folder):
        last = max((int(path.stem) for path in folder.glob("*.ticket") if path.stem.isdigit()), default=0)
        path = folder / f"{last + 1:08d}.ticket"
        write(path, ticket)
    child = None
    extra = None
    try:
        while True:
            with locked(folder):
                first = living(folder, first_only=True)
            if first and first[0][0] == path:
                break
            time.sleep(POLL_SECONDS)
        if arguments.also_lock:
            while True:
                with contextlib.suppress(FileExistsError):
                    os.mkdir(arguments.also_lock)
                    extra = arguments.also_lock
                    break
                time.sleep(POLL_SECONDS)
        started = time.time()
        log = open(arguments.log, "wb") if arguments.log else None
        try:
            child = subprocess.Popen(command, stdin=subprocess.DEVNULL, stdout=log, stderr=subprocess.STDOUT if log else None,
                                     start_new_session=True)
        except OSError as error:
            print(f"heavy.py: could not start {command[0]}: {error.strerror}", file=sys.stderr)
            return 127
        ticket.update(started=started, child=person(child.pid))
        with locked(folder):
            write(path, ticket)
        code = child.wait()
        code = 128 - code if code < 0 else code
        ended = time.time()
        with locked(folder), open(folder / "history.jsonl", "a", encoding="utf-8") as book:
            book.write(json.dumps({"name": name, "waited": round(started - came, 1), "ran": round(ended - started, 1), "code": code,
                                   "at": round(ended)}, ensure_ascii=False) + "\n")
        if arguments.log:
            log.close()
            print(f"{name}: exit {code}, waited {span(started - came)}, ran {span(ended - started)}, log {arguments.log}")
            if arguments.show:
                show(arguments.log, arguments.show)
        return code
    except Stopped as stopped:
        if child and child.poll() is None:
            with contextlib.suppress(ProcessLookupError):
                os.killpg(child.pid, signal.SIGTERM)
            with contextlib.suppress(subprocess.TimeoutExpired):
                child.wait(timeout=10)
            if child.poll() is None:
                with contextlib.suppress(ProcessLookupError):
                    os.killpg(child.pid, signal.SIGKILL)
        print(f"{name}: stopped by signal {stopped.number}", file=sys.stderr)
        return 128 + stopped.number
    finally:
        if extra:
            with contextlib.suppress(OSError):
                os.rmdir(extra)
        path.unlink(missing_ok=True)


def show(log, pattern):
    wanted = re.compile(pattern)
    with open(log, encoding="utf-8", errors="replace") as lines:
        hits = [line.rstrip("\n") for line in lines if wanted.search(line)]
    for line in hits[:SHOW_LINES]:
        print("  " + line[:SHOW_WIDTH])
    if len(hits) > SHOW_LINES:
        print(f"  … {len(hits) - SHOW_LINES} more lines")


def status():
    folder = queue_folder()
    with locked(folder):
        line = living(folder)
        past = history(folder)
    if not line:
        print("nothing is running")
        return 0
    now = time.time()
    for place, (_, ticket) in enumerate(line):
        before = [row["ran"] for row in past if row.get("name") == ticket["name"] and row.get("code") == 0]
        usual = f", last time {span(before[-1])}" if before else ""
        if ticket.get("started"):
            print(f"running: {ticket['name']} for {span(now - ticket['started'])}{usual} (pid {ticket['owner']['pid']})")
        else:
            turn = f"waiting, {place} before it" if place else "next"
            extra = f", held up by {ticket['also']}" if not place and ticket.get("also") and os.path.isdir(ticket["also"]) else ""
            print(f"{turn}: {ticket['name']} for {span(now - ticket['came'])}{usual}{extra} (pid {ticket['owner']['pid']})")
    return 0


def main():
    parser = argparse.ArgumentParser(prog="heavy.py", description="Run heavy jobs one at a time, in the order they came.")
    parts = parser.add_subparsers(dest="what", required=True)
    runner = parts.add_parser("run")
    runner.add_argument("--name")
    runner.add_argument("--log")
    runner.add_argument("--show")
    runner.add_argument("--also-lock")
    runner.add_argument("command", nargs=argparse.REMAINDER)
    parts.add_parser("status")
    arguments = parser.parse_args()
    return run(arguments) if arguments.what == "run" else status()


if __name__ == "__main__":
    sys.exit(main())
