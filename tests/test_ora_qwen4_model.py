"""The Ora Qwen4 2.6 bpw entry must serve with its measured load guard only."""
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
HOST = ROOT / "hosts/llamaswap-lxc"
MODELS = HOST / "models"
LIB = MODELS / "lib/default.nix"
ENTRY = MODELS / "oracomputing-Qwen4-35B-A3B-Ora-2.6bpw.nix"
ORA_PATH = "/models/ora-computing-qwen4-35b-a3b/Qwen4-35B-A3B-Ora-2.6bpw-00001-of-00002.gguf"


class OraQwen4Model(unittest.TestCase):
    def test_library_owns_the_exact_path_guard_and_env(self):
        lib = LIB.read_text(encoding="utf-8")
        self.assertIn(f'oraModel = "{ORA_PATH}";', lib)
        self.assertIn('oraGpuEnv = "GGML_CUDA_ENABLE_UNIFIED_MEMORY=0";', lib)
        for flag in ("--load-mode none", "--lazy-mode on", "-ot per_layer_token_embd=CPU"):
            self.assertIn(f'"{flag}"', lib)

    def test_entry_serves_the_guarded_shard_with_its_measured_base_preset(self):
        self.assertTrue(ENTRY.is_file(), ENTRY)
        entry = ENTRY.read_text(encoding="utf-8")
        for needle in (
            "env = [modelLib.oraGpuEnv];",
            "--model ${modelLib.oraModel}",
            "${modelLib.oraGuardArgs}",
            "-b 2048 -ub 512 -ctk f16 -ctv f16",
            "--ctx-size 32768",
        ):
            self.assertIn(needle, entry)

    def test_core_diagnostics_only_append_the_measured_external_draft(self):
        entry = " ".join(ENTRY.read_text(encoding="utf-8").split())
        common, _, entries = entry.partition("in {")
        self.assertNotIn("--spec-", common)
        self.assertNotIn("-md ", common)
        self.assertIn("default = modelLib.profiles.thinking // {presence_penalty = 0.0;};", common)
        for variant, draft in (
            ("", ""),
            ("DFlash2 ", "Qwen4-35B-A3B-DFlash2-Q8_0.gguf --spec-type draft-dflash --spec-draft-n-max 1"),
            ("MTP ", "mtp-Qwen4-35B-A3B-Q4_0.gguf --spec-type draft-mtp --spec-draft-n-max 2"),
        ):
            name = f"Ora Computing Qwen4 35B A3B {variant}Ora 2.6bpw"
            cmd = "commonCmd"
            if draft:
                cmd = "'' ${commonCmd} -md /models/ora-computing-qwen4-35b-a3b/" + draft + " ''"
            self.assertIn(f'"{name}" = {{ name = "{name}"; inherit env filters; cmd = {cmd}; }};', entries)

    def test_no_other_model_clears_managed_memory(self):
        offenders = []
        for path in sorted(MODELS.glob("*.nix")):
            if path.name in ("default.nix", ENTRY.name):
                continue
            text = path.read_text(encoding="utf-8")
            if "oraGpuEnv" in text or "GGML_CUDA_ENABLE_UNIFIED_MEMORY=0" in text:
                offenders.append(path.name)
        self.assertEqual(offenders, [])

    def test_check_model_enforces_the_guard_and_env(self):
        lib = LIB.read_text(encoding="utf-8")
        self.assertIn("oraGuardFlags", lib)
        self.assertIn("GGML_CUDA_ENABLE_UNIFIED_MEMORY=0", lib)
        self.assertIn("env must be a list of NAME=value strings", lib)
        self.assertIn("the Ora Qwen4 shard cmd must carry", lib)
        self.assertIn("belongs only to the Ora Qwen4 shard", lib)


if __name__ == "__main__":
    unittest.main()
