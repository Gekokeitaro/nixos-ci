"""Cross-host contracts in the deployment inputs, runnable without Nix."""
import json
import unittest
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]


class NetworkTest(unittest.TestCase):
    def test_only_n8n_database_moves_off_lan(self):
        config = (ROOT / "hosts/nixos-n8n/configuration.nix").read_text(encoding="utf-8")
        hosts = [line.strip() for line in config.splitlines() if line.strip().startswith("DB_POSTGRESDB_HOST")]
        self.assertEqual(hosts, ['DB_POSTGRESDB_HOST = "10.10.0.91";'])
        self.assertIn('WEBHOOK_URL = "http://192.168.18.22:5678/";', config)
        for host, address in [("n8n", "192.168.18.22"), ("postgresql", "192.168.18.91")]:
            workflow = (ROOT / f".forgejo/workflows/deploy-{host}.yml").read_text(encoding="utf-8")
            self.assertIn(f"HOST: {address}", workflow)
            self.assertIn("  workflow_dispatch:", workflow)
            self.assertNotIn("  push:", workflow)

    def test_postgres_firewall_separates_private_and_lan_paths(self):
        config = (ROOT / "hosts/nixos-postgresql/configuration.nix").read_text(encoding="utf-8")
        self.assertNotRegex(config, r"allowedTCPPorts\s*=\s*\[[^]]*5432")
        rules = [line.strip() for line in config.splitlines() if "--dport 5432" in line]
        self.assertCountEqual(rules, [
            f"iptables -A nixos-fw -i {dev} -s {src} -d {dst} -p tcp --dport 5432 -j nixos-fw-accept"
            for dev, src, dst in [
                ("eth1", "10.10.0.22", "10.10.0.91"),
                ("eth0", "192.168.18.22", "192.168.18.91"),
                ("eth0", "192.168.18.19", "192.168.18.91"),
                ("eth0", "192.168.18.10", "192.168.18.91"),
            ]
        ])

    def test_postgres_only_accepts_named_clients(self):
        config = (ROOT / "hosts/nixos-postgresql/configuration.nix").read_text(encoding="utf-8")
        rules = [line.split() for line in config.splitlines() if line.strip().startswith("host")]
        self.assertCountEqual(rules, [
            ["host", "n8n", "n8n", "10.10.0.22/32", "scram-sha-256"],
            ["host", "n8n", "n8n", "192.168.18.22/32", "scram-sha-256"],
            ["host", "hindsight", "hindsight", "192.168.18.19/32", "scram-sha-256"],
            ["host", "all", "backup", "192.168.18.10/32", "scram-sha-256"],
        ])

    def test_runner_can_log_in_to_deployment_accounts(self):
        for host in ("nixos-hindsight", "nixos-forgejo", "nixos-ci"):
            with self.subTest(host=host):
                config = (ROOT / "hosts" / host / "configuration.nix").read_text(encoding="utf-8")
                account = config.split(f"users.users.{host} = {{")[1]
                keys = account.split("openssh.authorizedKeys.keys = [")[1].split("];")[0]
                self.assertIn("sshKeys.deployRunner", keys)

    def test_gateway_waits_for_client_migration(self):
        workflow = (ROOT / ".forgejo/workflows/deploy-omniroute.yml").read_text()
        self.assertIn("  workflow_dispatch:", workflow)
        self.assertNotIn("  push:", workflow)

    def test_gateway_clients_and_access_rules(self):
        gateway = "192.168.18.32"
        url = f"http://{gateway}:20128/v1"
        catalog = ROOT / "hosts/nixos-pi-agent/config/models.json"
        provider = json.loads(catalog.read_text(encoding="utf-8"))["providers"]["llama-swap"]
        self.assertEqual(provider["baseUrl"], url)
        for path, expected in {
            ".forgejo/workflows/deploy-omniroute.yml": f"HOST: {gateway}",
            "hosts/nixos-hindsight/configuration.nix": f'HINDSIGHT_API_LLM_BASE_URL = "{url}";',
            "hosts/nixos-pi-agent/configuration.nix": f'gateway = "{gateway}";',
            "hosts/llamaswap-lxc/configuration.nix":
                f"iptables -A nixos-fw -p tcp -s {gateway} --dport 8080 -j nixos-fw-accept",
        }.items():
            with self.subTest(path=path):
                text = (ROOT / path).read_text(encoding="utf-8")
                self.assertIn(expected, [line.strip() for line in text.splitlines()])
                self.assertNotIn("192.168.18." + "28", text)

    def test_only_verified_flake_hosts_use_pve_networking(self):
        flake = (ROOT / "flake.nix").read_text(encoding="utf-8")
        opted_in = set()
        for line in flake.splitlines():
            if "= nixpkgs.lib.nixosSystem {" in line:
                host = line.split()[0]
            if line.strip() == "./common/config/pve-static.nix":
                opted_in.add(host)
        self.assertEqual(opted_in, {
            "nixos-ci", "nixos-forgejo", "nixos-hindsight", "nixos-llamaswap-rocm", "nixos-omniroute",
            "nixos-n8n", "nixos-n8n-runner", "nixos-pi-agent", "nixos-postgresql", "nixos-radiance",
        })
        base = (ROOT / "common/config/default.nix").read_text(encoding="utf-8")
        self.assertNotIn("pve-static.nix", base)
        self.assertNotIn("useDHCP = false", base)
        policy = (ROOT / "common/config/pve-static.nix").read_text(encoding="utf-8")
        self.assertIn("networking.useDHCP = false;", policy)
        self.assertIn("networking.dhcpcd.enable = false;", policy)
        self.assertIn('networking.nameservers = ["192.168.18.1" "fe80::101%eth0"];', policy)
        self.assertNotIn("ipv4.addresses", policy)
        self.assertNotIn("defaultGateway", policy)
