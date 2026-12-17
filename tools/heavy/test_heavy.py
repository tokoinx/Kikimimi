# -*- coding: utf-8 -*-
# heavy.py の試験。走らせ方: python3 tools/heavy/test_heavy.py
# 一時のフォルダに並びを作るので、動いている本物の並びには触らない。
import json
import os
import signal
import subprocess
import sys
import tempfile
import time
import unittest
from pathlib import Path

TOOL = str(Path(__file__).resolve().parent / "heavy.py")


class HeavyTests(unittest.TestCase):
    def setUp(self):
        self.folder = tempfile.TemporaryDirectory()
        self.root = Path(self.folder.name)
        self.queue = self.root / "queue"
        self.book = self.root / "book.txt"
        self.started = []

    def tearDown(self):
        for process in self.started:
            if process.poll() is None:
                process.kill()
            process.communicate()
        self.folder.cleanup()

    def start(self, name, script, *options):
        path = self.root / f"{name.replace(' ', '-')}.sh"
        path.write_text(script + "\n")
        return self.start_command(["/bin/sh", str(path)], "--name", name, *options)

    def start_command(self, command, *options):
        environment = dict(os.environ, HEAVY_QUEUE_DIR=str(self.queue), BOOK=str(self.book))
        process = subprocess.Popen([sys.executable, TOOL, "run", *options, "--", *command],
                                   env=environment, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True)
        self.started.append(process)
        return process

    def wait_until(self, condition, seconds=20):
        end = time.time() + seconds
        while time.time() < end:
            if condition():
                return True
            time.sleep(0.05)
        return False

    def lines(self):
        return self.book.read_text().split() if self.book.exists() else []

    def tickets(self):
        return sorted(self.queue.glob("*.ticket"))

    def job(self, name, seconds=0.3):
        return f'echo in-{name} >> "$BOOK"; sleep {seconds}; echo out-{name} >> "$BOOK"'

    def status(self):
        environment = dict(os.environ, HEAVY_QUEUE_DIR=str(self.queue))
        return subprocess.run([sys.executable, TOOL, "status"], env=environment, capture_output=True, text=True).stdout

    def test_jobs_run_one_at_a_time_in_the_order_they_came(self):
        processes = []
        for name in "abcd":
            processes.append(self.start(name, self.job(name)))
            count = len(processes)
            # 1 つ目はすぐ走って終わるかもしれないので、札か、書いた印のどちらかが出るまで待つ
            self.assertTrue(self.wait_until(lambda: len(self.tickets()) >= count or f"in-{name}" in self.lines()))
        for process in processes:
            self.assertEqual(process.wait(timeout=60), 0)
        self.assertEqual(self.lines(), [f"{side}-{name}" for name in "abcd" for side in ("in", "out")])
        self.assertEqual(self.tickets(), [])

    def test_the_exit_code_and_the_wanted_lines_come_back(self):
        log = self.root / "log.txt"
        process = self.start("x", "echo one; echo two-FAILED; exit 7", "--log", str(log), "--show", "FAILED")
        out, _ = process.communicate(timeout=30)
        self.assertEqual(process.returncode, 7)
        self.assertEqual(log.read_text(), "one\ntwo-FAILED\n")
        self.assertIn("x: exit 7, waited", out)
        self.assertIn("two-FAILED", out)
        self.assertNotIn("one", out.replace("none", ""))

    def test_a_ticket_of_a_dead_process_does_not_block(self):
        self.queue.mkdir(parents=True)
        dead = subprocess.Popen(["/bin/sh", "-c", "exit 0"])
        dead.wait()
        for number, ticket in enumerate([{"name": "gone", "owner": {"pid": dead.pid, "born": "Thu Jan  1 00:00:00 1970"}, "came": 0},
                                         {"name": "reused number", "owner": {"pid": os.getpid(), "born": "Thu Jan  1 00:00:00 1970"}, "came": 0}], 1):
            (self.queue / f"{number:08d}.ticket").write_text(json.dumps(ticket))
        (self.queue / "00000003.ticket").write_text("{ broken")
        self.assertEqual(self.start("y", self.job("y", 0)).wait(timeout=30), 0)
        self.assertEqual(self.lines(), ["in-y", "out-y"])
        self.assertEqual(self.tickets(), [])

    def test_stopping_a_waiting_job_lets_the_next_one_run(self):
        first = self.start("a", self.job("a", 3))
        self.assertTrue(self.wait_until(lambda: "in-a" in self.lines()))
        second = self.start("b", self.job("b"))
        self.assertTrue(self.wait_until(lambda: len(self.tickets()) == 2))
        third = self.start("c", self.job("c"))
        self.assertTrue(self.wait_until(lambda: len(self.tickets()) == 3))
        self.assertIn("running: a for", self.status())
        self.assertIn("waiting, 1 before it: b for", self.status())
        second.send_signal(signal.SIGTERM)
        self.assertEqual(second.wait(timeout=30), 128 + signal.SIGTERM)
        self.assertEqual(first.wait(timeout=30), 0)
        self.assertEqual(third.wait(timeout=30), 0)
        self.assertEqual(self.lines(), ["in-a", "out-a", "in-c", "out-c"])

    def test_stopping_a_running_job_stops_its_command(self):
        process = self.start("a", self.job("a", 30))
        self.assertTrue(self.wait_until(lambda: "in-a" in self.lines()))
        self.assertTrue(self.wait_until(lambda: self.tickets() and (json.loads(self.tickets()[0].read_text()).get("child") or {}).get("pid")))
        child = json.loads(self.tickets()[0].read_text())["child"]["pid"]
        process.send_signal(signal.SIGTERM)
        self.assertEqual(process.wait(timeout=30), 128 + signal.SIGTERM)
        with self.assertRaises(ProcessLookupError):
            os.kill(child, 0)
        self.assertEqual(self.tickets(), [])

    def test_the_turn_is_kept_while_the_command_lives_even_if_the_tool_was_killed(self):
        first = self.start("a", self.job("a", 4))
        self.assertTrue(self.wait_until(lambda: "in-a" in self.lines()))
        self.assertTrue(self.wait_until(lambda: (json.loads(self.tickets()[0].read_text()).get("child") or {}).get("pid")))
        first.kill()
        second = self.start("b", self.job("b"))
        self.assertEqual(second.wait(timeout=60), 0)
        self.assertEqual(self.lines(), ["in-a", "out-a", "in-b", "out-b"])

    def test_the_old_kind_of_lock_is_respected_and_given_back(self):
        old = self.root / "old.lock"
        old.mkdir()
        process = self.start("a", f'test -d "{old}" && echo held >> "$BOOK"', "--also-lock", str(old))
        self.assertTrue(self.wait_until(lambda: f"held up by {old}" in self.status()))
        self.assertEqual(self.lines(), [])
        old.rmdir()
        self.assertEqual(process.wait(timeout=30), 0)
        self.assertEqual(self.lines(), ["held"])
        self.assertFalse(old.exists())

    def test_commands_that_need_an_approval_are_refused(self):
        kept = self.root / "kept"
        kept.mkdir()
        for command in (["git", "push"], ["/usr/bin/git", "status"], ["gh", "run", "list"], ["rm", "-r", str(kept)], ["sudo", "true"],
                        ["env", "rm", "-r", str(kept)], ["make", "clean"], ["make", "-C", ".", "install"],
                        ["/bin/sh", "-c", "true"], ["bash", "-lc", "true"], ["zsh", "-f", "-c", "true"]):
            process = self.start_command(command)
            _, problem = process.communicate(timeout=30)
            self.assertEqual(process.returncode, 2, command)
            self.assertIn("heavy.py: ", problem)
        self.assertTrue(kept.exists())
        self.assertEqual(self.tickets(), [])

    def test_a_script_file_and_a_command_with_a_c_option_are_accepted(self):
        self.assertEqual(self.start("plain", 'echo "$1" >> "$BOOK"').wait(timeout=30), 0)
        self.assertEqual(self.start_command([sys.executable, "-c", "raise SystemExit(5)"]).wait(timeout=30), 5)

    def test_a_command_that_does_not_exist_is_said_and_gives_the_turn_back(self):
        process = self.start_command([str(self.root / "no-such-program")])
        _, problem = process.communicate(timeout=30)
        self.assertEqual(process.returncode, 127)
        self.assertIn("could not start", problem)
        self.assertEqual(self.tickets(), [])

    def test_status_says_when_nothing_runs(self):
        self.assertEqual(self.status(), "nothing is running\n")


if __name__ == "__main__":
    unittest.main(verbosity=1)
