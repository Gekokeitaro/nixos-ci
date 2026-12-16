"""Offline contracts for the Radiance LXC. Build and runtime checks need a Nix host."""
from pathlib import Path
import unittest


ROOT = Path(__file__).resolve().parents[1]
HOST = ROOT / "hosts/nixos-radiance"


class Radiance(unittest.TestCase):
    host = (HOST / "configuration.nix").read_text()

    def test_service_identity_can_open_passed_gpu_nodes_without_sudo(self):
        self.assertIn("users.users.radiance = {", self.host)
        account = self.host.split("users.users.radiance = {")[1].split("};")[0]
        self.assertIn("isSystemUser = true", account)
        self.assertIn('extraGroups = ["render" "video"]', account)
        self.assertNotIn("wheel", account)

    def test_dedicated_container_with_key_only_maintenance(self):
        flake = (ROOT / "flake.nix").read_text()
        self.assertRegex(flake, r"nixos-radiance = nixpkgs.lib.nixosSystem \{[^;]*;[^]]*"
                                r"\./hosts/nixos-radiance/configuration\.nix")
        host = (HOST / "configuration.nix").read_text()
        self.assertIn("../../common", host)
        self.assertIn('networking.hostName = "nixos-radiance"', host)
        self.assertIn("openssh.authorizedKeys.keys", host)
        self.assertNotIn("PasswordAuthentication", host)
        base = (ROOT / "common/config/default.nix").read_text()
        for setting in ("boot.isContainer = true", "PasswordAuthentication = false",
                        "KbdInteractiveAuthentication = false", 'PermitRootLogin = "no"'):
            self.assertIn(setting, base)
