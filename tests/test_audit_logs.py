"""Tests for scripts/audit-logs.sh: the daily scan for a credential shape in the journal and in the
run consoles. It reports the source and the line, never the value."""

import pathlib
import subprocess
import sys
import tempfile
import unittest

SCRIPTS = pathlib.Path(__file__).resolve().parent.parent / "scripts"
AUDIT = SCRIPTS / "audit-logs.sh"


def bash_path(path):
    """The bash the harness runs on Windows is WSL's: it wants /mnt/d/... , not D:\\... ."""
    text = str(path).replace("\\", "/")
    if sys.platform != "win32":
        return text
    flavor = subprocess.run(["bash", "-c", "uname -s"], capture_output=True, text=True).stdout.strip()
    if flavor == "Linux":
        return "/mnt/" + text[0].lower() + text[2:]
    return "/" + text[0].lower() + text[2:]

JWT = "eyJhbGciOiJIUzI1NiJ9" + "." + "eyJzdWIiOiIxMjM0NTY3ODkwIn0" + "." + "abcdefghijklmnop"
GLPAT = "glpat-" + "abcdefghij1234567890"


class AuditLogs(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self._tmp.name)

    def tearDown(self):
        self._tmp.cleanup()

    def run_audit(self, stdin, *dirs):
        return subprocess.run(
            ["bash", bash_path(AUDIT), *[bash_path(d) for d in dirs]],
            input=stdin, capture_output=True, text=True,
        )

    def test_a_clean_journal_passes(self):
        result = self.run_audit("coreapi: listening on 8097\nrun 20261214T101010Z-1a2b3c done\n")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("OK", result.stdout)

    def test_a_jwt_in_the_journal_fails_without_echoing_it(self):
        result = self.run_audit(f"line one\nAuthorization: Bearer {JWT}\n")
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("journal:2", result.stderr)
        self.assertNotIn(JWT, result.stderr)

    def test_a_token_in_a_console_fails_and_names_the_file(self):
        console = self.root / "runs" / "20261214T101010Z-1a2b3c" / "log.txt"
        console.parent.mkdir(parents=True)
        console.write_text(f"the model printed {GLPAT}\n", encoding="utf-8")
        result = self.run_audit("", self.root / "runs")
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("log.txt:1", result.stderr)
        self.assertNotIn(GLPAT, result.stderr)

    def test_a_missing_directory_is_not_an_error(self):
        result = self.run_audit("", self.root / "absent")
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)


if __name__ == "__main__":
    unittest.main()
