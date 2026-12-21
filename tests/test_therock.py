"""Offline contracts for the optional TheRock gfx1035 SDK (issue #92).

Build, autoPatchelf, linked-runtime, and live GPU checks require Nix and hardware.
"""
import re
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
THEROCK_URL = (
    "https://stable.repo.amd.com/rocm/core/tarball/"
    "therock-dist-linux-gfx103X-all-10.2.0.tar.gz"
)
THEROCK_SRI = "sha256-5EZO0hYf+eUG/KWwkOk9BgK0iIZslPKShYqs402bpu4="
THEROCK_HEX = "e4464ed2161ff9e506fca5b090e93d0602b488866c94f292858aace34d9ba6ee"
REQUIRED_PATHS = (
    "bin/hipcc",
    "bin/rocminfo",
    "lib/llvm/bin/clang++",
    "lib/libamdhip64.so",
    "lib/libhsa-runtime64.so",
    "lib/librocblas.so",
    "lib/libhipblas.so",
    "kpack/blas_lib_gfx1035.kpack",
    "lib/rocblas/library/Kernels.so-000-gfx1035.hsaco",
    "lib/llvm/amdgcn/bitcode/oclc_isa_version_1035.bc",
)


class TheRockTest(unittest.TestCase):
    def test_package_fetches_verified_tarball_and_checks_gfx1035_layout(self):
        pkg_path = ROOT / "packages/therock/default.nix"
        self.assertTrue(pkg_path.is_file(), "missing packages/therock/default.nix")
        pkg = pkg_path.read_text(encoding="utf-8")

        self.assertIn('version = "10.2.0";', pkg)
        self.assertIn(THEROCK_URL, pkg)
        self.assertIn(f'hash = "{THEROCK_SRI}";', pkg)
        self.assertIn("autoPatchelfHook", pkg)
        self.assertIn("dontStrip = true;", pkg)
        self.assertIn('addAutoPatchelfSearchPath "$dir"', pkg)
        self.assertIn('"$out/lib/rocm_sysdeps/lib"', pkg)
        self.assertNotRegex(pkg, r"rm\s+-[^\n]*kpack")
        for rel in REQUIRED_PATHS:
            self.assertIn(f'"{rel}"', pkg, f"missing required path check: {rel}")

        ignore_match = re.search(
            r"autoPatchelfIgnoreMissingDeps\s*=\s*\[(.*?)\];", pkg, re.DOTALL
        )
        if ignore_match:
            ignored = ignore_match.group(1)
            for core_lib in (
                "libamdhip64",
                "libhsa-runtime64",
                "librocblas",
                "libhipblas",
                "libamd_comgr",
            ):
                self.assertNotIn(core_lib, ignored)

    def test_flake_exposes_therock_package_and_opt_in_host_configs(self):
        flake = (ROOT / "flake.nix").read_text(encoding="utf-8")
        self.assertIn("therock = import ./packages/therock {inherit pkgs;};", flake)
        self.assertRegex(flake, r"packages\.\$\{system\}\s*=\s*\{[^}]*\btherock\b")
        self.assertRegex(
            flake,
            r"nixos-radiance-therock\s*=\s*self\.nixosConfigurations\.nixos-radiance\.extendModules\s*\{\s*"
            r"specialArgs\s*=\s*\{rocmSdk\s*=\s*therock;\};\s*\};",
        )
        self.assertRegex(
            flake,
            r"nixos-llamaswap-therock\s*=\s*self\.nixosConfigurations\.nixos-llamaswap-rocm\.extendModules\s*\{\s*"
            r"specialArgs\s*=\s*\{rocmSdk\s*=\s*therock;\};\s*\};",
        )

    def test_base_configs_supply_rocm_sdk_in_special_args(self):
        # Module arguments never fall back to their `? null` default: a module
        # argument absent from `specialArgs` is looked up in `_module.args` and
        # fails evaluation with `attribute 'rocmSdk' missing` (issue #99).
        flake = (ROOT / "flake.nix").read_text(encoding="utf-8")
        for name in ("nixos-radiance", "nixos-llamaswap-rocm"):
            block = re.search(
                rf"\b{re.escape(name)}\s*=\s*nixpkgs\.lib\.nixosSystem\s*\{{(.*?)\n      \}};",
                flake,
                re.DOTALL,
            )
            self.assertIsNotNone(block, f"missing {name} configuration")
            self.assertRegex(
                block.group(1),
                r"specialArgs\s*=\s*\{[^}]*\brocmSdk\s*=\s*null;",
                f"{name} must pass rocmSdk = null in specialArgs",
            )

    def test_radiance_package_and_host_accept_optional_rocm_sdk(self):
        package = (
            ROOT / "hosts/nixos-radiance/packages/radiance/default.nix"
        ).read_text(encoding="utf-8")
        self.assertIn("rocmSdk ? null", package)
        self.assertIn("pkgs.rocmPackages", package)
        self.assertIn("${rocmSdk}/lib/llvm/bin/clang++", package)
        self.assertRegex(package, r"if\s+rocmSdk\s*!=\s*null\s+then\s+rocmSdk")
        self.assertRegex(package, r"buildInputs\s*=\s*if\s+rocmSdk\s*!=\s*null\s+then\s+\[rocmSdk\]")
        self.assertIn('"-DCMAKE_HIP_COMPILER=${hipCompiler}"', package)

        host = (ROOT / "hosts/nixos-radiance/configuration.nix").read_text(
            encoding="utf-8"
        )
        self.assertIn("rocmSdk ? null", host)
        self.assertIn("import ./packages/radiance {inherit pkgs rocmSdk;};", host)
        self.assertIn("pkgs.rocmPackages.rocminfo", host)
        self.assertRegex(host, r"if\s+rocmSdk\s*!=\s*null\s+then\s+rocmSdk")

    def test_llama_cpp_package_and_host_accept_optional_rocm_sdk(self):
        package = (
            ROOT / "hosts/llamaswap-lxc/packages/llama-cpp/default.nix"
        ).read_text(encoding="utf-8")
        self.assertIn("rocmSdk ? null", package)
        self.assertIn('hipClangPath = "${rocmSdk}/lib/llvm/bin";', package)
        self.assertIn("localGpuTargets = [targetGPU];", package)
        self.assertIn("gpuTargets = [targetGPU];", package)
        self.assertIn("hipblas = rocmSdk;", package)
        self.assertIn("rocblas = rocmSdk;", package)
        self.assertIn('ROCM_PATH = "${rocmSdk}";', package)
        self.assertIn('HIP_PATH = "${rocmSdk}";', package)
        self.assertIn('"-DCMAKE_HIP_COMPILER_ROCM_ROOT=${rocmSdk}"', package)
        self.assertIn('"-DCMAKE_HIP_FLAGS=--rocm-path=${rocmSdk}"', package)

        host = (ROOT / "hosts/llamaswap-lxc/configuration.nix").read_text(
            encoding="utf-8"
        )
        self.assertIn("rocmSdk ? null", host)
        self.assertIn("import ./packages/llama-cpp {inherit pkgs rocmSdk;};", host)
        self.assertNotIn("mkIf", host)

    def test_llamaswap_gpu_module_omits_hsa_override_only_with_therock(self):
        gpu = (ROOT / "hosts/llamaswap-lxc/modules/gpu.nix").read_text(encoding="utf-8")
        self.assertIn("rocmSdk ? null", gpu)
        self.assertRegex(gpu, r"optionalAttrs\s+\(rocmSdk\s*==\s*null\)\s*\{[^}]*HSA_OVERRIDE_GFX_VERSION\s*=\s*\"10\.3\.0\";")
        self.assertRegex(gpu, r"if\s+rocmSdk\s*!=\s*null\s+then\s+\[rocmSdk\]")
        self.assertIn("rocmPackages.clr", gpu)
        self.assertIn("rocmPackages.clr.icd", gpu)

    def test_adr_documents_sources_compatibility_rollback_and_limits(self):
        adr_path = ROOT / "docs/adr/0022-therock-gfx1035-sdk.md"
        self.assertTrue(adr_path.is_file(), "missing docs/adr/0022-therock-gfx1035-sdk.md")
        adr = adr_path.read_text(encoding="utf-8")
        for expected in (
            "2026-12-20",
            THEROCK_URL,
            THEROCK_HEX,
            THEROCK_SRI,
            "gfx1035",
            "0021",
            "HSA_OVERRIDE_GFX_VERSION",
            "nixos-llamaswap-therock",
            "rollback",
            "no performance claim",
        ):
            self.assertIn(expected.lower(), adr.lower(), f"ADR missing: {expected}")


if __name__ == "__main__":
    unittest.main()
