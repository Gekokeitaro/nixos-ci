"""Offline contracts for the Radiance LXC. Build and runtime checks need a Nix host."""
from pathlib import Path
import unittest

import yaml


ROOT = Path(__file__).resolve().parents[1]
HOST = ROOT / "hosts/nixos-radiance"


class Radiance(unittest.TestCase):
    host = (HOST / "configuration.nix").read_text()
    package = HOST / "packages/radiance/default.nix"
    settings = yaml.safe_load((HOST / "radiance.yaml").read_text())
    model = settings["models"]["local"]

    def test_shared_budget_includes_gpu_and_host_and_caps_cgroup(self):
        memory = self.settings.get("memory", {})
        self.assertIn("gpu-memory-mib", memory)
        gpu, host = memory["gpu-memory-mib"], memory["host-mib"]
        self.assertGreater(min(gpu, host), 0)
        self.assertLessEqual(gpu + host, 16 * 1024)
        for key in ("host-pool-mib", "checkpoint-slots", "prefix-cache-mib"):
            self.assertEqual(self.model.get(key), 0, key)
        self.assertIs(self.model["flex"], False)
        self.assertIn('MemoryMax = "16G";', self.host)
        self.assertIn("MemorySwapMax = 0;", self.host)

    def test_keys_and_values_use_unquantized_bf16(self):
        self.assertEqual(self.model.get("kv-cache-dtype"), "bf16")

    def test_bundled_drafter_stays_off(self):
        self.assertEqual(self.model.get("num-speculative-tokens"), 0)
        self.assertFalse(self.model.get("spec-ngram"))

    def test_one_gpu_one_32k_sequence_with_bounded_prefill(self):
        self.assertEqual(self.settings.get("cards"), [0])
        self.assertEqual(list(self.settings["models"]), ["local"])
        self.assertEqual(self.model["tp"], 1)
        self.assertEqual(self.model["max-num-seqs"], 1)
        self.assertEqual(self.model["max-model-len"], 32768)
        self.assertTrue(0 < self.model["max-num-batched-tokens"] <= 512)

    def test_listener_is_local_only(self):
        self.assertEqual(self.settings.get("server", {}).get("host"), "127.0.0.1")
        self.assertNotIn("allowedTCPPorts", self.host)
        self.assertNotIn("openFirewall", self.host)

    def test_invalid_yaml_blocks_the_same_start_command(self):
        self.assertIn("settings = ./radiance.yaml;", self.host)
        command = '"${radiance}/bin/radiance --config ${settings}'
        self.assertIn("ExecStartPre = " + command + ' --check";', self.host)
        self.assertIn("ExecStart = " + command + '";', self.host)

    def test_missing_model_skips_launch(self):
        path = self.model["model"]
        self.assertTrue(path.startswith("/models/"))
        self.assertIn('ExecCondition = "${pkgs.coreutils}/bin/test -f ' + path + '"', self.host)

    def test_manual_service_runs_unprivileged_with_read_only_models(self):
        self.assertIn("systemd.services.radiance = {", self.host)
        self.assertNotRegex(self.host, r"wantedBy|requiredBy|multi-user.target")
        for setting in ('User = "radiance"', 'ReadOnlyPaths = ["/models"]',
                        'Restart = "no"', 'ExecStart = "${radiance}/bin/radiance --config'):
            self.assertIn(setting, self.host)

    def test_tmpfiles_does_not_touch_read_only_models_mount(self):
        self.assertNotRegex(self.host, r"systemd\.tmpfiles\b[^;]*\B/models\b")

    def test_native_release_requires_installed_rdna2_plugin(self):
        self.assertIn("import ./packages/radiance", self.host)
        package = self.package.read_text()
        for flag in ('cmakeBuildType = "Release"', "-DRAD_WITH_HIP=ON",
                     "-DRAD_GPU_TARGETS=gfx1035", "-DCMAKE_HIP_ARCHITECTURES=gfx1035",
                     "test -s $out/share/radiance/kernels/libr2d.so"):
            self.assertIn(flag, package)
        self.assertNotIn("HSA_OVERRIDE_GFX_VERSION", self.host + package)

    def test_temporary_mirror_matches_verified_flat_digest(self):
        package = self.package.read_text()
        self.assertIn('url = "https://git.stilldeadco.de/radiance/radiance-ro/archive/${rev}.tar.gz";', package)
        self.assertIn('sha256 = "73ba9566affa02429f3a5610dcaeb7011774118539ef54c7391def36b22500a3";', package)
        self.assertNotIn('url = "https://codeberg.org/', package)

    def test_upstream_tarball_matches_verified_flat_digest(self):
        self.assertTrue(self.package.exists(), "missing Radiance derivation")
        package = self.package.read_text()
        self.assertIn('rev = "fb0b4a3cfdf4f810592f1bdb3d02dd1f10fa8949"', package)
        self.assertIn("src = pkgs.fetchurl", package)
        self.assertIn('url = "https://git.stilldeadco.de/radiance/radiance-ro/archive/${rev}.tar.gz";', package)
        self.assertIn('sha256 = "73ba9566affa02429f3a5610dcaeb7011774118539ef54c7391def36b22500a3";', package)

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
