"""Tests for scripts/prune-backups.sh: keep the newest N, never touch a name the glob does not match."""

import pathlib
import subprocess
import sys
import tempfile
import unittest

SCRIPTS = pathlib.Path(__file__).resolve().parent.parent / "scripts"
PRUNE = SCRIPTS / "prune-backups.sh"


def bash_path(path):
    text = str(path).replace("\\", "/")
    if sys.platform != "win32":
        return text
    flavor = subprocess.run(["bash", "-c", "uname -s"], capture_output=True, text=True).stdout.strip()
    if flavor == "Linux":
        return "/mnt/" + text[0].lower() + text[2:]
    return "/" + text[0].lower() + text[2:]


class PruneBackups(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.dir = pathlib.Path(self._tmp.name)

    def tearDown(self):
        self._tmp.cleanup()

    def make(self, *names):
        for name in names:
            (self.dir / name).write_text("x", encoding="utf-8")

    def run_prune(self, *args):
        return subprocess.run(["bash", bash_path(PRUNE), *args], capture_output=True, text=True)

    def remaining(self):
        return sorted(p.name for p in self.dir.iterdir())

    def test_keeps_the_newest_five(self):
        names = [f"n8n-2026-12-{day:02d}.dump" for day in range(1, 11)]
        self.make(*names)
        result = self.run_prune(bash_path(self.dir), "5")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(self.remaining(), names[-5:])
        self.assertIn("removing n8n-2026-12-01.dump", result.stdout)

    def test_does_nothing_below_the_limit(self):
        self.make("n8n-2026-12-01.dump", "n8n-2026-12-02.dump")
        result = self.run_prune(bash_path(self.dir), "6")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertEqual(len(self.remaining()), 2)
        self.assertIn("nothing to delete", result.stdout)

    def test_a_name_outside_the_glob_is_never_touched(self):
        self.make(*[f"n8n-2026-12-{day:02d}.dump" for day in range(1, 8)], "README", "notes.txt")
        self.run_prune(bash_path(self.dir), "3")
        self.assertIn("README", self.remaining())
        self.assertIn("notes.txt", self.remaining())

    def test_a_missing_directory_is_an_error(self):
        result = self.run_prune(bash_path(self.dir / "absent"), "3")
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)

    def test_a_non_numeric_keep_is_refused(self):
        self.make("a.dump")
        result = self.run_prune(bash_path(self.dir), "six")
        self.assertEqual(result.returncode, 2, result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
