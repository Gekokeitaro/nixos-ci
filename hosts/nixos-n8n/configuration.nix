{
  pkgs,
  config,
  ...
}: let
  sshKeys = import ../../common/ssh-keys.nix;
  basePackages = import ../../common/base-packages.nix;
  # Shared with the runner host: n8n rejects a runner whose version differs (common/n8n-version.nix).
  n8nVersion = (import ../../common/n8n-version.nix).version;
  # The workflow JSONs, generated from n8n/ by the flake's `n8n-workflows` package.
  n8nWorkflows = import ../../packages/n8n-workflows {inherit pkgs;};

  # The import goes through the public API, not `podman exec`: on this 1 GiB LXC a second
  # Node process runs the host out of memory. The key is the sops secret below; it expires
  # 2027-01-11, and an expired key fails the unit loudly instead of skipping the import.
  n8nImport = pkgs.writeShellApplication {
    name = "n8n-import";
    runtimeInputs = [pkgs.curl pkgs.jq pkgs.coreutils];
    text = ''
      set -euo pipefail
      keyfile=${config.sops.secrets.n8n_api_key.path}
      if [ ! -r "$keyfile" ]; then
        echo "!! missing $keyfile (sops secret n8n_api_key, mode 0400)" >&2
        exit 1
      fi
      key=$(cat "$keyfile")
      base=http://127.0.0.1:5678/api/v1
      resp=$(mktemp)
      trap 'rm -f "$resp"' EXIT
      # /healthz precedes route registration; even a 200 can be startup text.
      ready=false
      for _ in $(seq 1 60); do
        code=$(curl -s --max-time 5 -o "$resp" -w '%{http_code}' \
          -H "X-N8N-API-KEY: $key" "$base/workflows?limit=1") || code=000
        case "$code" in
          401|403) break ;;
          200)
            if jq -e '.data | type == "array"' "$resp" >/dev/null 2>&1; then
              ready=true
              break
            fi ;;
        esac
        sleep 2
      done
      if [ "$ready" != true ]; then
        echo "!! n8n workflow API not ready (GET workflows: $code)" >&2
        exit 1
      fi
      for f in /var/lib/n8n/workflows/*.json; do
        id=$(jq -r '.id // empty' "$f")
        if [ -z "$id" ]; then
          echo "!! $f has no id" >&2
          exit 1
        fi
        body=$(jq -c 'del(.id,.active,.activeVersionId,.createdAt,.updatedAt,.isArchived,.versionId,.versionCounter,.sourceWorkflowId,.triggerCount,.meta,.shared,.activeVersion,.tags,.parentFolder)' "$f")
        code=$(curl -s -o "$resp" -w '%{http_code}' -X PUT \
          -H "X-N8N-API-KEY: $key" -H 'Content-Type: application/json' \
          --data "$body" "$base/workflows/$id")
        if [ "$code" != 200 ]; then
          echo "!! $f: PUT $code $(head -c 200 "$resp")" >&2
          exit 1
        fi
        av=$(jq -r '.activeVersionId // empty' "$resp")
        if [ -z "$av" ]; then
          code=$(curl -s -o "$resp" -w '%{http_code}' -X POST \
            -H "X-N8N-API-KEY: $key" -H 'Content-Type: application/json' -d '{}' \
            "$base/workflows/$id/publish")
          if [ "$code" != 200 ]; then
            echo "!! $f: publish $code $(head -c 200 "$resp")" >&2
            exit 1
          fi
        fi
        echo "imported $(basename "$f") id=$id"
      done
    '';
  };
in {
  imports = [
    ../../common
  ];

  sops = {
    defaultSopsFile = ./secrets.yaml;
    defaultSopsFormat = "yaml";
    age.keyFile = "/home/nixos-n8n/.config/sops/age/keys.txt";
    secrets.n8n_db_password = {
      sopsFile = ../../common/secrets/postgresql-shared.yaml;
      mode = "0444";
    };
    secrets.n8n_runner_auth_token = {
      mode = "0444";
    };
    # The public-API key the import unit authenticates with. Read by root only, and it
    # expires 2027-01-11: recreate it in the n8n UI before then (docs/credentials.md).
    secrets.n8n_api_key = {
      mode = "0400";
    };
  };

  networking.hostName = "nixos-n8n";

  users.users.nixos-n8n = {
    isNormalUser = true;
    extraGroups = ["wheel"];

    openssh.authorizedKeys.keys = [
      sshKeys.poposOct2024
      sshKeys.nixosCiMay2026
      sshKeys.pablo
      # The Forgejo runner's deploy key, the same one the other hosts carry: it is
      # what `.forgejo/workflows/deploy-n8n.yml` authenticates with. It only works
      # once this configuration has been applied to the host **once by hand** — a
      # key cannot deploy itself.
      sshKeys.deployRunner
    ];
  };

  environment.systemPackages = basePackages {inherit pkgs;};

  virtualisation.oci-containers.containers.n8n = {
    image = "docker.io/n8nio/n8n:${n8nVersion}";

    environment = {
      GENERIC_TIMEZONE = "Europe/Madrid";
      TZ = "Europe/Madrid";
      N8N_ENFORCE_SETTINGS_FILE_PERMISSIONS = "true";
      N8N_SECURE_COOKIE = "false";
      # Base URL for the links n8n generates: form triggers and webhook test
      # URLs. Without it they say localhost, which no other machine can open.
      WEBHOOK_URL = "http://192.168.18.22:5678/";

      DB_TYPE = "postgresdb";
      DB_POSTGRESDB_HOST = "10.10.0.91";
      DB_POSTGRESDB_PORT = "5432";
      DB_POSTGRESDB_USER = "n8n";
      DB_POSTGRESDB_PASSWORD_FILE = config.sops.secrets.n8n_db_password.path;

      N8N_RUNNERS_MODE = "external";
      N8N_RUNNERS_BROKER_LISTEN_ADDRESS = "0.0.0.0";
      N8N_RUNNERS_AUTH_TOKEN_FILE = config.sops.secrets.n8n_runner_auth_token.path;
    };

    volumes = [
      "n8n_data:/home/node/.n8n"
      # The built workflow JSONs, read-only, so the import below is one command: the container
      # cannot see the host's /var/lib/n8n unless it is mounted.
      "/var/lib/n8n/workflows:/workflows:ro"
      "${config.sops.secrets.n8n_db_password.path}:/run/secrets/n8n_db_password"
      "${config.sops.secrets.n8n_runner_auth_token.path}:/run/secrets/n8n_runner_auth_token"
    ];

    ports = ["5678:5678" "5679:5679"];
  };

  # Generated, never hand-edited: the flake's `n8n-workflows` package is copied here on every
  # switch, and `n8n-import` below pushes them through the public API.
  #
  # The copy is an activation step, not a tmpfiles `C+` rule: `C+` compares mtimes, every store
  # file carries epoch 1, and it copies once and never again.
  # Measured 2026-12-14: a change to `core-run.json` built a new package and the host kept the
  # old file, so the import re-pushed the old workflow. `rm -rf` is safe here: this directory is
  # a cache of the package and the container mounts it read-only.
  system.activationScripts.n8nWorkflows = ''
    rm -rf /var/lib/n8n/workflows
    cp -r ${n8nWorkflows} /var/lib/n8n/workflows
    chmod -R a-w /var/lib/n8n/workflows
  '';

  # Boot and artifact change only: never a timer. The unit reads the 0400 key as root; a
  # missing key fails it loudly instead of silently skipping the import.
  systemd.services.n8n-import = {
    description = "Import the built n8n workflows through the public API";
    after = ["podman-n8n.service"];
    requires = ["podman-n8n.service"];
    wantedBy = ["multi-user.target"];
    restartTriggers = [n8nWorkflows];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
      ExecStart = "${n8nImport}/bin/n8n-import";
    };
  };

  networking.firewall.allowedTCPPorts = [5678 5679];

  nix.settings.trusted-users = ["nixos-n8n"];

  system.stateVersion = "26.05";
}
