"""Offline contract for the loop-police capture hook config.

loop-police reads `loop-police.json` beside its own extension file. Store files written
with `writeText` sit at the store root, so the hash prefix becomes part of the basename
and `install` renames them; the config has to be a directory with the exact file name.
"""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]
HOST = ROOT / "hosts/nixos-pi-agent"
CONFIG = (HOST / "configuration.nix").read_text(encoding="utf-8")


def extension_blocks(text):
    blocks = []
    for attr in ("piCodingAgent", "piRunner"):
        match = re.search(rf"{attr}\s*=\s*\{{.*?\}};", text, re.DOTALL)
        if match is None:
            raise AssertionError(f"missing {attr} block")
        block = match.group(0)
        ext = re.search(r"extensions\s*=\s*\[(.*?)\];", block, re.DOTALL)
        if ext is None:
            raise AssertionError(f"missing {attr}.extensions")
        blocks.append((attr, ext.group(1)))
    return blocks


class LoopPoliceConfig(unittest.TestCase):
    def test_config_is_a_directory_with_the_exact_name(self):
        self.assertRegex(
            CONFIG,
            r"loopPoliceConfig\s*=\s*pkgs\.writeTextDir\s+\"loop-police\.json\"",
        )

    def test_both_agents_get_the_exact_config_basename(self):
        for attr, body in extension_blocks(CONFIG):
            with self.subTest(attr=attr):
                entries = re.findall(r'"([^"]+)"', body)
                self.assertIn(
                    "${loopPoliceConfig}/loop-police.json",
                    entries,
                )
                self.assertNotIn("${loopPoliceConfig}", entries)


if __name__ == "__main__":
    unittest.main()
