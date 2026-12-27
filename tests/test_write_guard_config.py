"""Offline contract for the write-guard extension wiring (issue #108).

The guard is runner-only: the login user's session has none of the SANDBOX_*
variables the cage exports, so the extension would be inert there. The scope is
the harness, not the interactive agent, and this file holds that scope to the
configuration text.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
HOST = ROOT / "hosts/nixos-pi-agent"
CONFIG = (HOST / "configuration.nix").read_text(encoding="utf-8")
PKG = HOST / "packages/pi-write-guard"

EXTENSION = "${piWriteGuard}/extensions/write-guard.js"


def extension_entries(text, attr):
    """The quoted entries of one agent block's `extensions` list."""
    match = re.search(rf"{attr}\s*=\s*\{{.*?\}};", text, re.DOTALL)
    if match is None:
        raise AssertionError(f"missing {attr} block")
    ext = re.search(r"extensions\s*=\s*\[(.*?)\];", match.group(0), re.DOTALL)
    if ext is None:
        raise AssertionError(f"missing {attr}.extensions")
    return re.findall(r'"([^"]+)"', ext.group(1))


class WriteGuardConfig(unittest.TestCase):
    def test_runner_gets_the_extension(self):
        entries = extension_entries(CONFIG, "piRunner")
        self.assertIn(EXTENSION, entries)

    def test_login_user_does_not_get_the_extension(self):
        entries = extension_entries(CONFIG, "piCodingAgent")
        self.assertNotIn(EXTENSION, entries)

    def test_package_files_exist(self):
        self.assertTrue(
            (PKG / "default.nix").is_file(),
            "missing hosts/nixos-pi-agent/packages/pi-write-guard/default.nix",
        )
        self.assertTrue(
            (PKG / "write-guard.js").is_file(),
            "missing hosts/nixos-pi-agent/packages/pi-write-guard/write-guard.js",
        )


if __name__ == "__main__":
    unittest.main()