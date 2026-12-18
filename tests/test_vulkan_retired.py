"""The Vulkan llama-swap backend is retired; only the ROCm host remains."""
import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
HOST = ROOT / "hosts/llamaswap-lxc"


class VulkanRetired(unittest.TestCase):
    def test_flake_exposes_only_the_rocm_host(self):
        flake = (ROOT / "flake.nix").read_text(encoding="utf-8")
        self.assertNotIn("nixos-llamaswap-vulkan", flake)
        self.assertIn("nixos-llamaswap-rocm = nixpkgs.lib.nixosSystem", flake)
        self.assertNotIn("isLlamacppRocm", flake)

    def test_deploy_workflow_only_deploys_rocm_and_keeps_the_dispatch_contract(self):
        workflow = (ROOT / ".forgejo/workflows/deploy-llamaswap.yml").read_text(encoding="utf-8")
        self.assertNotIn("deploy_vulkan", workflow)
        self.assertNotIn("vulkan", workflow.lower())
        self.assertIn("name: deploy-llamaswap", workflow)
        self.assertIn("  push:", workflow)
        self.assertIn("  workflow_dispatch:", workflow)
        self.assertIn("deploy_rocm:", workflow)
        self.assertIn("if: forgejo.event_name == 'workflow_dispatch'", workflow)
        options = re.search(r"options:\n((?:\s+- .*\n)+)", workflow)
        self.assertIsNotNone(options)
        choices = [line.strip()[2:].strip() for line in options.group(1).splitlines()]
        self.assertEqual(choices, ["rocm"])

    def test_no_vulkan_left_in_current_sources(self):
        files = [
            ROOT / "AGENTS.md",
            ROOT / "flake.nix",
            ROOT / ".forgejo/workflows/deploy-llamaswap.yml",
            ROOT / "INFRA.md",
            ROOT / "README.md",
            ROOT / "TASKS.md",
            ROOT / "docs/credentials.md",
            ROOT / "common/config/default.nix",
            ROOT / "utils/update-llama-cpp.nix",
        ] + [path for path in HOST.rglob("*") if path.is_file()]
        package = HOST / "packages/llama-cpp/default.nix"
        offenders = []
        for path in files:
            text = path.read_text(encoding="utf-8")
            if path == package:
                text = text.replace("vulkanSupport = false;", "")
            if "vulkan" in text.lower():
                offenders.append(str(path.relative_to(ROOT)))
        self.assertEqual(offenders, [])

    def test_is_llamacpp_rocm_flag_is_gone(self):
        files = [ROOT / "flake.nix", ROOT / "utils/update-llama-cpp.nix"]
        files += [path for path in HOST.rglob("*.nix")]
        offenders = [
            str(path.relative_to(ROOT))
            for path in files
            if "isLlamacppRocm" in path.read_text(encoding="utf-8")
        ]
        self.assertEqual(offenders, [])

    def test_llama_cpp_package_is_rocm_only(self):
        package = (HOST / "packages/llama-cpp/default.nix").read_text(encoding="utf-8")
        self.assertIn("rocmSupport = true;", package)
        self.assertIn("vulkanSupport = false;", package)
        self.assertIn('"-DCMAKE_HIP_ARCHITECTURES=${targetGPU}"', package)
        self.assertIn('"-DGPU_TARGETS=${targetGPU}"', package)

    def test_rocm_units_and_drivers_are_unconditional(self):
        config = (HOST / "configuration.nix").read_text(encoding="utf-8")
        self.assertNotIn("mkIf", config)
        self.assertIn("sops = {", config)
        self.assertIn('nix.settings.trusted-users = ["nixos-llamaswap-rocm"];', config)

        benchapi = (HOST / "modules/benchapi.nix").read_text(encoding="utf-8")
        self.assertNotIn("mkIf", benchapi)
        self.assertIn("systemd.services.benchapi = {", benchapi)
        self.assertIn("networking.firewall.extraCommands = ''", benchapi)

        gpu = (HOST / "modules/gpu.nix").read_text(encoding="utf-8")
        self.assertNotIn("vulkan", gpu.lower())
        self.assertIn("HSA_OVERRIDE_GFX_VERSION", gpu)
        self.assertIn("GGML_CUDA_ENABLE_UNIFIED_MEMORY", gpu)
        self.assertIn("rocmPackages.clr", gpu)
        self.assertIn("rocmPackages.clr.icd", gpu)

    def test_infra_keeps_only_rocm_and_radiance_at_dot_12(self):
        infra = (ROOT / "INFRA.md").read_text(encoding="utf-8")
        self.assertNotIn("nixos-llamaswap-vulkan", infra)
        rows = {line.split("|")[1].strip(): line for line in infra.splitlines() if line.startswith("| `")}
        self.assertIn("`192.168.18.11`", rows["`nixos-llamaswap-rocm`"])
        self.assertIn("`192.168.18.12`", rows["`nixos-radiance`"])

    def test_adr_records_the_retirement(self):
        adrs = sorted((ROOT / "docs/adr").glob("*.md"))
        superseding = [
            path.name for path in adrs
            if not path.name.startswith(("0004", "0005", "0006"))
            and "supersedes" in path.read_text(encoding="utf-8").lower()
            and "0005" in path.read_text(encoding="utf-8")
            and "0006" in path.read_text(encoding="utf-8")
        ]
        self.assertTrue(superseding, "expected an ADR superseding ADR 0005 and 0006")


if __name__ == "__main__":
    unittest.main()
