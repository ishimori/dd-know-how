"""Run with python tools/test-dd-check.py. Every scenario uses a disposable Git repo."""
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import unittest

SCRIPT = Path(__file__).resolve().parents[1] / "templates/scripts/dd-check.py"
PYTHON = sys.executable


class CheckTests(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory(prefix="dd check ")
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        subprocess.run(["git", "init", "-q", self.root], check=True)
        self.state = self.root / ".git/dd-check"
        self.script = self.root / "scripts/dd-check.py"
        self.script.parent.mkdir()
        shutil.copyfile(SCRIPT, self.script)
        self.child = self.root / "task.py"
        self.child.write_text(
            "import os, sys\n"
            "from pathlib import Path\n"
            "Path('ran').touch()\n"
            "if Path('input').exists():\n"
            "    Path(os.environ['DD_CHECK_EVENTS']).write_bytes(Path('input').read_bytes())\n"
            "if len(sys.argv) > 1:\n"
            "    Path(sys.argv[1]).write_bytes(Path('xml').read_bytes())\n"
            "if Path('fault').exists(): sys.exit(17)\n", encoding="utf-8")

    def check(self, *options, kind="target", command=None, code=0, env=None):
        result = subprocess.run(
            [PYTHON, "-X", "utf8", self.script, kind, "local", *options, "--",
             *(command or [PYTHON, self.child])],
            cwd=self.script.parent, env=env, encoding="utf-8", errors="replace",
            stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.assertEqual(result.returncode, code, result.stdout)
        self.assertNotIn("Traceback", result.stdout)
        return result.stdout

    def write_events(self, *items):
        (self.root / "input").write_text(
            "".join(json.dumps(row) + "\n" for row in items), encoding="utf-8")

    def test_comparison_and_goals(self):
        self.write_events(["pass", "invoice", 1], ["setup", "data", 2])
        opts = ("--budget", "0.000001", "0.000002", "--goal", "save", "4")
        first = self.check(*opts)
        self.assertNotIn("前回成功比", first)
        self.assertNotIn("連続超過", first)
        self.assertNotIn("警告", first)
        self.write_events(["pass", "invoice", 4], ["setup", "data", 3],
                          ["save", "edit", 3.5], ["save", "edit", 5], ["skip", "later", 0])
        output = self.check(*opts)
        for expected in ("前回成功比", "増加 test invoice", "増加 setup data", "連続超過",
                         "成功 1件 / 失敗 0件 / スキップ 1件", "警告 save edit 5.000秒"):
            self.assertIn(expected, output)
        self.assertNotIn("invoice", (self.state / "target.local.json").read_text())
        changed = self.check(command=[PYTHON, "-c", "pass"])
        self.assertNotIn("前回成功比", changed)
        self.assertIn("コマンドが変わった", changed)

    def test_warn_once_per_sustained_level(self):
        opts = ("--budget", "0.000001", "9999")
        self.assertNotIn("警告", self.check(*opts))
        (self.root / "fault").touch()
        self.assertNotIn("警告", self.check(*opts, code=17))
        (self.root / "fault").unlink()
        self.assertIn("警告: 目標", self.check(*opts))
        self.assertNotIn("警告", self.check(*opts))
        severe = ("--budget", "0.000001", "0.000002")
        self.assertNotIn("連続超過", self.check(*severe))
        self.assertIn("連続超過", self.check(*severe))
        self.assertNotIn("連続超過", self.check(*severe))

    def test_failed_or_invalid_run_preserves_success(self):
        self.check()
        base = self.state / "target.local.json"
        original = base.read_bytes()
        (self.root / "fault").touch()
        self.check(code=17)
        (self.root / "fault").unlink()
        self.write_events()
        self.check(code=2)
        for row, exit_code in ((["pass", "x", -1], 2), (["pass", "x", "NaN"], 2),
                               (["pass", "   ", 1], 2), (["pass", "", 1], 2),
                               (["fail", "x", 1], 1), (["skip", "x", 0], 1)):
            self.write_events(row)
            self.check(code=exit_code)
        self.assertEqual(base.read_bytes(), original)
        self.assertEqual(list(self.state.iterdir()), [base])

    def test_preflight_once_and_lock(self):
        opts = ("--once", "batch-1")
        self.check(*opts, "--before", PYTHON, "-c", "raise SystemExit(7)", kind="full", code=7)
        self.assertFalse((self.root / "ran").exists())
        self.assertEqual(list(self.state.iterdir()), [])
        self.check(*opts, "--before", PYTHON, "-c", "pass", kind="full")
        (self.root / "ran").unlink()
        self.assertIn("成功済み", self.check(*opts, kind="full", code=1))
        shared = self.state / "heavy.lock"
        shared.mkdir()
        self.check(kind="e2e", code=1)
        self.check("--exclusive", code=1)
        self.assertFalse((self.root / "ran").exists())
        self.assertTrue(shared.exists())
        self.check()
        shared.rmdir()
        self.check("--once", "batch-2", kind="full")

    def test_invalid_arguments_never_start_tests(self):
        for opts in (("--once", "../unsafe"), ("--budget", "20", "10"),
                     ("--goal", "save", "nan"), ("--before",)):
            self.check(*opts, code=2)
        self.assertFalse((self.root / "ran").exists())

    def test_options_after_preflight_are_not_silently_ignored(self):
        for flag in ("--once", "--once=wave", "--exclusive", "--goal", "--budget", "--before"):
            output = self.check("--before", PYTHON, self.child, flag, "wave", code=2)
            self.assertIn("place dd-check options before --before", output)
        self.assertFalse((self.root / "ran").exists())

    @unittest.skipUnless(os.name == "nt", "Windows npm.cmd lookup")
    def test_npm_cmd_for_preflight_and_test(self):
        (self.root / "npm.cmd").write_text("@echo %~1>>steps.txt\n", encoding="ascii")
        env = {**os.environ, "PATH": str(self.root) + os.pathsep + os.environ["PATH"]}
        self.check("--before", "npm", "check ready", command=["npm", "run tests"], env=env)
        self.assertEqual((self.root / "steps.txt").read_text().splitlines(),
                         ["check ready", "run tests"])

    def test_junit_name_preserves_fullwidth_space_and_distinct_baselines(self):
        for seconds in (1, 4):
            (self.root / "xml").write_text(
                f'<testsuite><testcase name="勤務　予定&#10;保存" time="{seconds}"/>'
                '<testcase name="勤務　予定 保存" time="6"/></testsuite>', encoding="utf-8")
            output = self.check(command=[PYTHON, self.child, "{junit}"])
        self.assertIn("成功 2件", output)
        self.assertIn("増加 test 勤務　予定 保存 1.00秒 → 4.00秒", output)

    def test_event_name_prints_on_one_line_without_controls(self):
        self.write_events(["save", "勤務　予定\n保存\x1b完了", 1])
        output = self.check()
        self.assertIn("操作 save 勤務　予定 保存 完了 1.000秒", output)
        self.assertNotIn("\x1b", output)

    def test_names_outside_pipe_encoding(self):
        self.write_events(["save", "\U0001f947", 0.1])
        result = subprocess.run(
            [PYTHON, self.script, "target", "pipe", "--", PYTHON, self.child],
            cwd=self.root, env={**os.environ, "PYTHONIOENCODING": "cp932:strict"},
            encoding="cp932", stdout=subprocess.PIPE, stderr=subprocess.STDOUT)
        self.assertEqual(result.returncode, 0, result.stdout)
        self.assertIn(r"save \U0001f947", result.stdout)
        self.assertTrue((self.state / "target.pipe.json").exists())

    def test_junit_is_private_and_per_run(self):
        xml = self.root / "xml"
        cmd = [PYTHON, self.child, "{junit}"]
        for seconds in (1, 4):
            xml.write_text(f'<testsuite><testcase classname="test" name="one" time="{seconds}"/>'
                           '<testcase name="pending"><skipped/></testcase></testsuite>')
            output = self.check(command=cmd)
        self.assertIn("増加 test test.one", output)
        self.assertIn("スキップ 1件", output)
        xml.write_text("<testsuite/>")
        self.write_events(["pass", "unrelated", 1])
        self.check(command=cmd, code=2)
        xml.write_text("unreadable")
        self.check(command=cmd, code=2)
        self.assertEqual([f.name for f in self.state.iterdir()], ["target.local.json"])

    @unittest.skipUnless(shutil.which("node"), "Node.js not installed")
    def test_node(self):
        task = self.root / "check.cjs"
        task.write_text("require('node:fs').appendFileSync(process.env.DD_CHECK_EVENTS, "
                        "JSON.stringify(['open','list',3.5])+'\\n');")
        self.assertIn("警告 open list", self.check(command=["node", task]))


if __name__ == "__main__":
    unittest.main()
