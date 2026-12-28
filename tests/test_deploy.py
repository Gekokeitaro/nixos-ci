"""Run workflow commands with local stand-ins for every host and build."""
import subprocess
import unittest
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
STUBS = r"""
set -eu
ssh() {
    echo "ssh $*" >&2
    case "${*: -1}" in
        'sudo -n true') [[ $failure != key ]] ;;
        'readlink -f /run/current-system') echo "/nix/store/${current}" ;;
        'readlink -f /nix/var/nix/profiles/system') echo "/nix/store/${profile}" ;;
        'readlink -f /sbin/init') echo "/nix/store/${init}/init" ;;
        'readlink /sbin/init') echo "/nix/var/nix/profiles/system/init" ;;
        'test -x /sbin/init') [[ $failure != missing ]] ;;
        *curl*) [[ $failure != health ]] && echo 200 || echo 503 ;;
        *) exit 99 ;;
    esac
}
nix() { echo /nix/store/new; }
nixos-rebuild() { echo "rebuild $*"; [[ $failure != build ]]; }
sleep() { :; }
export -f ssh nix nixos-rebuild sleep
export failure=$1 current=new profile=new init=new
case "$failure" in
    current) current=old ;;
    profile) profile=old ;;
    init) init=old ;;
esac
"""


class DeployTest(unittest.TestCase):
    def test_rocm_roots_only_successful_deploys_outside_checkout(self):
        workflow = (ROOT / ".forgejo/workflows/deploy-llamaswap.yml").read_text(encoding="utf-8")
        deploy = workflow.split("      - name: Deploy\n        run: |\n")[1].split("\n      - ")[0]
        setup = r"""
        work=$(mktemp -d)
        trap 'rm -rf "$work"' EXIT
        cd "$work"
        export HOST_USER=nixos-llamaswap-rocm HOST=target DEPLOY_KEY=key
        nixos-rebuild() {
            echo "rebuild $*" >&2
            if [[ $failure == invalid ]]; then echo .#unrelated; return 0; fi
            echo /nix/store/abc-nixos-system-rocm
            [[ $failure != build ]]
        }
        nix() { echo "nix $*" >&2; [[ $failure != root ]]; }
        """
        for branch, action in (("main", "switch"), ("llamaswap-rocm", "test")):
            for failure in ("", "build", "root", "invalid"):
                with self.subTest(branch=branch, failure=failure):
                    command = deploy.replace("${{ forgejo.ref_name }}", branch)
                    result = subprocess.run(["bash", "-s", "--", failure], cwd=ROOT, text=True,
                                            input=STUBS + setup + command + "\n", capture_output=True)
                    self.assertEqual(result.returncode == 0, not failure, result.stderr)
                    self.assertIn(f"rebuild {action} --flake .#nixos-llamaswap-rocm "
                                  "--target-host nixos-llamaswap-rocm@target --elevate=sudo", result.stderr)
                    calls = [line for line in result.stderr.splitlines() if line.startswith("nix ")]
                    self.assertEqual(calls, [] if failure in ("build", "invalid") else [
                        f"nix build --out-link /var/lib/forgejo-runner/ci/nixos-llamaswap-rocm-{action} "
                        "/nix/store/abc-nixos-system-rocm"])

    def dispatch(self, name, address, action, failure=""):
        workflow = (ROOT / f".forgejo/workflows/deploy-{name}.yml").read_text(encoding="utf-8")
        self.assertIn("  workflow_dispatch:", workflow)
        self.assertNotIn("  push:", workflow)
        self.assertIn("runs-on: host", workflow)
        command, = [line.split("run: ")[1] for line in workflow.splitlines()
                    if line.strip().startswith("run: ")]
        result = subprocess.run(["bash", "-s", "--", failure], cwd=ROOT, text=True,
                                input=STUBS + command + "\n", capture_output=True)
        self.assertEqual(result.returncode == 0, not failure, result.stderr)
        if failure == "key":
            self.assertNotIn("rebuild ", result.stdout)
        else:
            self.assertIn(f"rebuild {action} --flake .#nixos-{name} "
                          f"--target-host nixos-{name}@{address} --elevate=sudo", result.stdout)
        return result

    def test_hindsight_switch_requires_current_generation_and_health(self):
        for failure in ("", "key", "build", "current", "health"):
            with self.subTest(failure=failure):
                result = self.dispatch("hindsight", "192.168.18.19", "switch", failure)
                if not failure:
                    self.assertIn("8888/health", result.stderr)

    def test_control_plane_only_stages_a_verified_boot(self):
        for name, address in (("ci", "192.168.18.10"), ("forgejo", "192.168.18.31")):
            for failure in ("", "key", "build", "profile", "init", "missing"):
                with self.subTest(name=name, failure=failure):
                    result = self.dispatch(name, address, "boot", failure)
                    self.assertNotIn("rebuild switch", result.stdout)
                    self.assertNotIn("reboot", result.stderr)
                    if not failure:
                        self.assertIn("STAGED ONLY", result.stdout)
