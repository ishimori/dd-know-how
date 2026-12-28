#!/usr/bin/env python3
"""Time one existing command. Python 3.9+, standard library only."""
import argparse
import hashlib
import json
import math
import os
from pathlib import Path
import re
import shutil
import subprocess
import sys
import tempfile
import time
import xml.etree.ElementTree as ET
from collections import Counter
from contextlib import contextmanager

BUDGETS = {"target": (10, 30), "precheck": (15, 30), "dd": (60, 180),
           "full": (180, 300), "e2e": (300, 600)}
GOALS = {"edit": 0.2, "search": 1, "open": 3, "save": 3, "export": 5}
OUTCOMES = {"pass", "fail", "skip"}


def options(argv):
    parser = argparse.ArgumentParser(
        allow_abbrev=False,
        usage="%(prog)s KIND SCOPE [options] [--before COMMAND ...] -- COMMAND ...",
        description="Compare successful runs of the same scope. Times are in seconds.")
    parser.add_argument("kind", choices=BUDGETS)
    parser.add_argument("scope", help="stable ID for this suite, environment and workload")
    parser.add_argument("--budget", type=float, nargs=2, metavar=("TARGET", "LIMIT"))
    parser.add_argument("--goal", nargs=2, action="append", default=[], metavar=("ACTION", "SECONDS"))
    parser.add_argument("--exclusive", action="store_true", help="share the full/e2e lock")
    parser.add_argument("--once", help="reject a repeated success for this integration ID")
    parser.add_argument("--before", nargs=argparse.REMAINDER, help="last option, check prerequisites first")
    if "--" not in argv or argv.index("--") == len(argv) - 1:
        parser.error("provide a command after --")
    split = argv.index("--")
    args = parser.parse_args(argv[:split])
    args.command = argv[split + 1:]
    if args.before == []:
        parser.error("missing prerequisite command")
    reserved = {"--once", "--exclusive", "--budget", "--goal", "--before"}
    if any(token.partition("=")[0] in reserved for token in args.before or []):
        parser.error("place dd-check options before --before")
    for label in (args.scope, args.once):
        if label is not None and not re.fullmatch(r"[a-z0-9][a-z0-9_-]{0,63}", label):
            parser.error("use a short lowercase ID (a-z, 0-9, - or _)")
    args.target, args.limit = args.budget or BUDGETS[args.kind]
    if not 0 < args.target <= args.limit < math.inf:
        parser.error("expected 0 < target <= limit")
    args.goals = GOALS.copy()
    for key, value in args.goal:
        try:
            seconds = float(value)
        except ValueError:
            parser.error("invalid goal")
        if key not in GOALS or not 0 < seconds < math.inf:
            parser.error("expected edit, search, open, save or export and positive seconds")
        args.goals[key] = seconds
    return args


def digest(value):
    return hashlib.sha256(json.dumps(value, ensure_ascii=True).encode()).hexdigest()


@contextmanager
def lock(path):
    try:
        path.mkdir()
    except FileExistsError:
        raise SystemExit(f"未実行: 他の検査が使用中です。中断後なら実行者を確認してください ({path})")
    try:
        yield
    finally:
        path.rmdir()


def junit_events(path):
    cases = list(ET.parse(path).iter("testcase"))
    if not cases:
        raise ValueError
    for case in cases:
        name = ".".join(filter(None, [case.get("classname"), case.attrib["name"]]))
        outcome = ("fail" if case.find("failure") is not None or case.find("error") is not None
                   else "skip" if case.find("skipped") is not None else "pass")
        yield outcome, name, float(case.get("time", "0"))


def events(path, junit):
    if junit:
        yield from junit_events(junit)
    if path.exists():
        if not path.stat().st_size:
            raise ValueError
        with path.open(encoding="utf-8") as source:
            for line in source:
                item = json.loads(line)
                if not isinstance(item, list) or len(item) != 3:
                    raise ValueError
                yield item


def display_name(name):
    """Keep Japanese spacing and prevent names from adding lines or terminal controls."""
    return "".join(c if c.isprintable() or c == "\u3000" else " " for c in name)


def report(args, elapsed, previous, items):
    counts, samples = Counter(), {}
    for kind, name, seconds in items:
        if (kind not in OUTCOMES | GOALS.keys() | {"setup"} or not isinstance(name, str)
                or not name.strip() or type(seconds) not in (int, float)
                or not 0 <= seconds < math.inf):
            raise ValueError
        if kind in OUTCOMES:
            counts[kind] += 1
            if kind == "skip":
                continue
            kind = "test"
        key = (kind, name)
        samples[key] = max(seconds, samples.get(key, 0))
    if counts:
        print(f"成功 {counts['pass']}件 / 失敗 {counts['fail']}件 / スキップ {counts['skip']}件")
    old = previous.get("total")
    delta = f" 前回成功比 {elapsed-old:+.2f}秒 ({(elapsed/old-1):+.0%})" if old else ""
    print(f"{args.kind} {args.scope} {elapsed:.2f}秒{delta}")
    increases, times = [], {}
    for (kind, name), seconds in samples.items():
        key = digest([kind, name])
        times[key] = seconds
        if kind in args.goals:
            target = args.goals[kind]
            mark = "警告" if seconds > target else "操作"
            print(f"{mark} {kind} {display_name(name)} {seconds:.3f}秒 (目標 {target:g}秒)")
        before = previous.get("times", {}).get(key)
        if before is not None and seconds - before >= max(0.5, before * 0.2):
            increases.append((seconds - before, kind, name, before, seconds))
    for _, kind, name, before, now in sorted(increases, reverse=True)[:10]:
        print(f"増加 {kind} {display_name(name)} {before:.2f}秒 → {now:.2f}秒")
    return {"total": elapsed, "times": times}, counts


def duration_notice(args, elapsed, previous):
    """Compare successful runs only. Alert once per sustained level."""
    budget = [args.target, args.limit]
    if previous.get("budget") != budget:
        previous = {}
    before = previous.get("total", 0)
    level = previous.get("notice", 0)
    if level not in (0, 1, 2):
        level = 0
    if elapsed <= args.target:
        level = 0
    elif elapsed > args.limit and before > args.limit:
        if level != 2:
            print(f"連続超過: {args.limit:g}秒超。試験と準備の内訳を調べ、改善を提案してください")
        level = 2
    elif before > args.target:
        if level == 0:
            print(f"警告: 目標 {args.target:g}秒を連続して超過")
        level = 1
    return {"budget": budget, "notice": level}


def invoke(command, **kwargs):
    # On Windows npm is usually npm.cmd. Resolve only the executable, keeping argv separate.
    if os.name == "nt" and command[0].casefold() == "npm":
        command = [shutil.which("npm") or command[0], *command[1:]]
    code = subprocess.run(command, **kwargs).returncode
    return code if code >= 0 else 128 - code


def run(args, state, scope):
    if args.once:
        receipt = state / f"{scope}.{args.once}.ok"
        if receipt.exists():
            raise SystemExit("未実行: 同じ統合IDで成功済み。対象と変更を確認し、再検証時は新しいIDを指定")
    baseline = state / f"{scope}.json"
    signature = digest([args.command, args.before])
    previous = {}
    if baseline.exists():
        try:
            saved = json.loads(baseline.read_text(encoding="utf-8"))
            if (saved.get("signature") == signature and isinstance(saved.get("times"), dict)
                    and type(saved.get("total")) in (int, float) and 0 < saved["total"] < math.inf
                    and all(type(v) in (int, float) and 0 <= v < math.inf
                            for v in saved["times"].values())):
                previous = saved
            elif saved.get("signature") != signature:
                print("コマンドが変わったため比較しません。別条件には別の対象IDを使ってください")
            else:
                print("警告: 前回の記録が不正なため比較しません")
        except (ValueError, AttributeError):
            print("警告: 前回の記録を読めないため比較しません")
    start = time.monotonic()
    if args.before:
        code = invoke(args.before)
        print(f"前提確認 {time.monotonic()-start:.2f}秒", flush=True)
        if code:
            print("未実行: 前提確認で停止しました")
            return code
    with tempfile.TemporaryDirectory(dir=state) as folder:
        details = Path(folder) / "events.jsonl"
        junit = Path(folder) / "junit.xml" if any("{junit}" in x for x in args.command) else None
        command = [x.replace("{junit}", str(junit)) for x in args.command]
        code = invoke(command, env={**os.environ, "DD_CHECK_EVENTS": str(details)})
        elapsed = time.monotonic() - start
        try:
            current, counts = report(args, elapsed, previous, events(details, junit))
        except (ET.ParseError, ValueError, TypeError, KeyError, OSError, OverflowError):
            print(f"計測不備: {elapsed:.2f}秒。試験結果の形式・出力先を確認してください")
            return code or 2
        if code or counts["fail"] or (counts and not counts["pass"]):
            print("未合格: 前回成功の記録は維持します")
            return code or 1
        current.update(duration_notice(args, elapsed, previous))
        current["signature"] = signature
        candidate = Path(folder) / "next.json"
        candidate.write_text(json.dumps(current), encoding="utf-8")
        candidate.replace(baseline)
        if args.once:
            receipt.touch(exist_ok=False)
    return 0


def main():
    args = options(sys.argv[1:])
    os.chdir(Path(__file__).resolve().parent.parent)
    common = subprocess.check_output(["git", "rev-parse", "--git-common-dir"], encoding="utf-8")
    state = Path(common.rstrip("\r\n")).resolve() / "dd-check"
    state.mkdir(exist_ok=True)
    scope = f"{args.kind}.{args.scope}"
    with lock(state / f"{scope}.lock"):
        if args.exclusive or args.kind in ("full", "e2e"):
            with lock(state / "heavy.lock"):
                return run(args, state, scope)
        return run(args, state, scope)


if __name__ == "__main__":
    # Keep the caller's encoding while escaping unrepresentable test names on pipes.
    sys.stdout.reconfigure(errors="backslashreplace")
    try:
        sys.exit(main())
    except (OSError, subprocess.CalledProcessError) as error:
        sys.exit(f"検査の起動や記録に失敗しました ({type(error).__name__})")
