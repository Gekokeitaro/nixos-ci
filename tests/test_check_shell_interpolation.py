"""Tests for scripts/check-shell-interpolation.py: the gate that keeps a later node from putting an
unvalidated webhook field into a shell command."""

import json
import pathlib
import subprocess
import sys
import tempfile
import unittest

SCRIPTS = pathlib.Path(__file__).resolve().parent.parent / "scripts"
GATE = SCRIPTS / "check-shell-interpolation.py"


def workflow(*commands):
    nodes = [
        {"name": f"n{i}", "parameters": {"command": cmd}} for i, cmd in enumerate(commands)
    ]
    return {"nodes": nodes}


class ShellInterpolationGate(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.root = pathlib.Path(self._tmp.name)

    def tearDown(self):
        self._tmp.cleanup()

    def write(self, name, data):
        path = self.root / name
        path.write_text(json.dumps(data), encoding="utf-8")
        return path

    def run_gate(self, *paths, report=False):
        args = [sys.executable, str(GATE)]
        if report:
            args.append("--report")
        args += [str(p) for p in paths]
        return subprocess.run(args, capture_output=True, text=True)

    def test_a_field_validated_at_the_door_passes(self):
        path = self.write("w.json", workflow(
            "sudo pi-land prep -task '{{ $('Evento').first().json.task }}'",
            "sudo -u pi-land sh -c 'pi-land sync -n {{ $('Evento').first().json.number }}'",
        ))
        result = self.run_gate(path)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("0 raw", result.stdout)

    def test_an_unvalidated_field_fails_and_names_the_node(self):
        path = self.write("w.json", workflow(
            "echo {{ $('Evento').first().json.issue_title }}",
        ))
        result = self.run_gate(path)
        self.assertEqual(result.returncode, 1, result.stdout + result.stderr)
        self.assertIn("n0", result.stdout)
        self.assertIn("issue_title", result.stdout)

    def test_report_mode_shows_the_finding_and_exits_zero(self):
        path = self.write("w.json", workflow("echo {{ $json.body }}"))
        result = self.run_gate(path, report=True)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("1 raw", result.stdout)

    def test_an_inline_sanitised_expression_is_counted_not_refused(self):
        path = self.write("w.json", workflow(
            "sudo -u pi-land sh -c 'pi-land comment -file x -text \"{{ String($json.detail || '').replace(/\"/g, '') }}'\"'",
        ))
        result = self.run_gate(path)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("1 sanitised inline", result.stdout)

    def test_a_non_command_parameter_is_not_scanned(self):
        path = self.write("w.json", {"nodes": [
            {"name": "http", "parameters": {"url": "=$json.anything"}},
        ]})
        result = self.run_gate(path)
        self.assertEqual(result.returncode, 0, result.stdout + result.stderr)
        self.assertIn("0 shell expressions", result.stdout)

    def test_usage_without_a_path_is_two(self):
        result = subprocess.run([sys.executable, str(GATE)], capture_output=True, text=True)
        self.assertEqual(result.returncode, 2)


if __name__ == "__main__":
    unittest.main()
