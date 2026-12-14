"""Tests for scripts/check-pin-age.py: a pin's age is measured where it lives, and an old pin fails.

The interesting case is `ai-tests`: its pin sits in a file that changes for other reasons, so the
gate reads the date of the line, not of the file."""

import datetime
import json
import os
import pathlib
import subprocess
import sys
import tempfile
import unittest

SCRIPTS = pathlib.Path(__file__).resolve().parent.parent / "scripts"
GATE = SCRIPTS / "check-pin-age.py"
TODAY = "2026-12-14"
VERSIONS = "hosts/llamaswap-lxc/packages/llama-cpp/versions.nix"
CONFIG = "hosts/nixos-pi-agent/configuration.nix"


def days_before(n):
    return (datetime.date.fromisoformat(TODAY) - datetime.timedelta(days=n)).isoformat()


class PinAge(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.repo = pathlib.Path(self._tmp.name)
        self.git("init", "-q")
        self.git("config", "user.email", "t@t")
        self.git("config", "user.name", "t")

    def tearDown(self):
        self._tmp.cleanup()

    def git(self, *args, date=None):
        env = dict(os.environ)
        if date:
            env["GIT_AUTHOR_DATE"] = env["GIT_COMMITTER_DATE"] = f"{date}T00:00:00Z"
        result = subprocess.run(["git", "-C", str(self.repo), *args], capture_output=True, text=True, env=env)
        self.assertEqual(result.returncode, 0, result.stderr)
        return result.stdout

    def write(self, path, text):
        target = self.repo / path
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_text(text, encoding="utf-8")

    def commit(self, message, date):
        self.git("add", "-A")
        self.git("commit", "-qm", message, date=date)

    def flake_lock(self, days):
        stamp = int(datetime.datetime.fromisoformat(days_before(days) + "T00:00:00+00:00").timestamp())
        self.write("flake.lock", json.dumps({"nodes": {"nixpkgs": {"locked": {"lastModified": stamp}}}}))

    def run_gate(self):
        return subprocess.run(
            [sys.executable, str(GATE), "--repo", str(self.repo), "--today", TODAY],
            capture_output=True, text=True,
        )

    def fresh_repo(self):
        self.flake_lock(5)
        self.write(VERSIONS, '{ version = "v1.1.0"; }\n')
        self.write(CONFIG, '{\n  aiTestsRev = "abc";\n}\n')

    def test_fresh_pins_pass(self):
        self.fresh_repo()
        self.commit("all pins today", days_before(1))
        result = self.run_gate()
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("OK", result.stdout)

    def test_an_old_llama_cpp_pin_fails(self):
        self.fresh_repo()
        self.commit("pins", days_before(1))
        self.write(VERSIONS, '{ version = "v1.0.0"; }\n')
        self.commit("old llama.cpp pin", days_before(60))
        result = self.run_gate()
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("llama.cpp", result.stdout)
        self.assertIn("STALE", result.stdout)

    def test_an_old_flake_lock_fails(self):
        self.fresh_repo()
        self.flake_lock(60)
        self.commit("old nixpkgs", days_before(1))
        result = self.run_gate()
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("nixpkgs", result.stdout)
        self.assertIn("STALE", result.stdout)

    def test_another_edit_does_not_refresh_the_ai_tests_pin(self):
        self.fresh_repo()
        self.commit("old pin", days_before(100))
        # A different line changes today: the file is touched, the pin is not.
        self.write(CONFIG, '{\n  # a comment added later\n  aiTestsRev = "abc";\n}\n')
        self.commit("unrelated edit", days_before(1))
        result = self.run_gate()
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("ai-tests", result.stdout)
        self.assertIn("STALE", result.stdout)

    def test_report_mode_exits_zero(self):
        self.fresh_repo()
        self.commit("pins", days_before(200))
        result = subprocess.run(
            [sys.executable, str(GATE), "--repo", str(self.repo), "--today", TODAY, "--report"],
            capture_output=True, text=True,
        )
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("STALE", result.stdout)

    def test_a_shallow_clone_is_refused(self):
        self.fresh_repo()
        self.commit("pins", days_before(1))
        head = self.git("rev-parse", "HEAD").strip()
        (self.repo / ".git" / "shallow").write_text(head + "\n", encoding="utf-8")
        result = self.run_gate()
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)
        self.assertIn("fetch-depth", result.stderr)


if __name__ == "__main__":
    unittest.main()
