#!/usr/bin/env python3
"""Every pin has a date, and a pin older than its limit is a decision nobody took.

The gate measures **age**, not distance to the latest release: age is local and deterministic,
while "one major behind" needs the network and an upstream that answers. Comparing with the latest
is a human act at rotation time, written in the commit.

    check-pin-age.py [--repo DIR] [--today YYYY-MM-DD] [--report]

`nixpkgs` carries its own date in `flake.lock`. The llama.cpp pin is a file written whole on each
upgrade, so the file's date is the pin's. The `ai-tests` pin lives in a file that changes for other
reasons, so its date is the date of **the line**, read with `git blame` — otherwise a typo elsewhere
in the file would make an old pin look fresh.

Exit: 0 fresh, 1 stale, 2 usage or a shallow checkout (a depth-1 clone has no dates to read).
"""

import argparse
import datetime
import json
import pathlib
import subprocess
import sys

# name, kind, path, limit in days, and — for kind "line" — the text that starts the pin line.
PINS = [
    ("nixpkgs", "flake-lock", "flake.lock", 45, None),
    ("llama.cpp", "file", "hosts/llamaswap-lxc/packages/llama-cpp/versions.nix", 45, None),
    ("ai-tests", "line", "hosts/nixos-pi-agent/configuration.nix", 90, "aiTestsRev = "),
]


def git(repo, *args):
    result = subprocess.run(["git", "-C", str(repo), *args], capture_output=True, text=True)
    if result.returncode != 0:
        raise RuntimeError(result.stderr.strip() or "git failed")
    return result.stdout.strip()


def date_of_file(repo, path):
    stamp = git(repo, "log", "-1", "--format=%ct", "--", path)
    return datetime.date.fromtimestamp(int(stamp))


def date_of_line(repo, path, start):
    out = git(repo, "blame", "--porcelain", "-L", f"/{start}/,+1", "--", path)
    sha = out.split()[0]
    stamp = git(repo, "show", "-s", "--format=%ct", sha)
    return datetime.date.fromtimestamp(int(stamp))


def date_of_flake_lock(repo, path):
    lock = json.loads((pathlib.Path(repo) / path).read_text(encoding="utf-8"))
    stamp = lock["nodes"]["nixpkgs"]["locked"]["lastModified"]
    if isinstance(stamp, str):
        return datetime.date.fromisoformat(stamp[:10])
    return datetime.date.fromtimestamp(int(stamp))


READERS = {"flake-lock": date_of_flake_lock, "file": date_of_file, "line": date_of_line}


def check(repo, today):
    findings = []
    for name, kind, path, limit, start in PINS:
        if start is None:
            date = READERS[kind](repo, path)
        else:
            date = date_of_line(repo, path, start)
        age = (today - date).days
        findings.append((name, date, age, limit))
    return findings


def report_pins(findings):
    stale = 0
    for name, date, age, limit in findings:
        verdict = "OK"
        if age > limit:
            stale += 1
            verdict = "STALE"
        print(f"{name:<10} pinned {date}  {age:>4} days  limit {limit:>3}  {verdict}")
    return stale


def main(argv):
    parser = argparse.ArgumentParser(description="Fail on a pin older than its limit.")
    parser.add_argument("--repo", default=".", help="the nixos-ci checkout")
    parser.add_argument("--today", default=datetime.date.today().isoformat())
    parser.add_argument("--report", action="store_true", help="print and exit 0")
    args = parser.parse_args(argv[1:])

    repo = pathlib.Path(args.repo)
    if not (repo / ".git").exists():
        print(f"pin-age: {repo} is not a git checkout: the dates would be the tarball's", file=sys.stderr)
        return 2
    if git(repo, "rev-parse", "--is-shallow-repository") == "true":
        print("pin-age: shallow clone — set fetch-depth: 0 so a pin's date is the pin's", file=sys.stderr)
        return 2

    today = datetime.date.fromisoformat(args.today)
    stale = report_pins(check(repo, today))
    if stale and not args.report:
        print(f"pin-age: FAIL — {stale} pin(s) older than their limit. Rotate it, or write why it waits.", file=sys.stderr)
        return 1
    return 0


if __name__ == "__main__":
    sys.exit(main(sys.argv))
