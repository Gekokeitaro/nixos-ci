{
  pkgs,
  config,
  ...
}: let
  sshKeys = import ../../common/ssh-keys.nix;
  basePackages = import ../../common/base-packages.nix;
  # Shared with the n8n host: n8n rejects a runner whose version differs (common/n8n-version.nix).
  n8nVersion = (import ../../common/n8n-version.nix).version;
in {
  imports = [../../common];

  sops = {
    defaultSopsFormat = "yaml";
    age.keyFile = "/home/nixos-n8n-runner/.config/sops/age/keys.txt";
    secrets.n8n_runner_auth_token = {
      sopsFile = ./secrets/auth-env.yaml;
      mode = "0444";
    };
  };

  users.users.nixos-n8n-runner = {
    isNormalUser = true;
    extraGroups = ["wheel"];
    openssh.authorizedKeys.keys = [
      sshKeys.poposOct2024
      sshKeys.nixosCiMay2026
      sshKeys.pablo
      # The Forgejo runner's deploy key, the same one the other hosts carry: it is
      # what `.forgejo/workflows/deploy-n8n-runner.yml` authenticates with. It only
      # works once this configuration has been applied to the host **once by hand** —
      # a key cannot deploy itself.
      sshKeys.deployRunner
    ];
    packages = basePackages {
      inherit pkgs;
      extra = [pkgs.jq];
    };
  };

  # The secret is already an env-file line (`N8N_RUNNERS_AUTH_TOKEN=…`), which is what
  # `environmentFiles` wants; it is copied, never reshaped. The previous version looked for
  # `key: value` with sed, matched nothing, and wrote an EMPTY token: the broker answers the
  # grant-token request with 400, the launcher retries for a minute and the container dies, so
  # every Code node in n8n times out with no runner to execute it.
  # A token rotation needs `systemctl restart n8n-runner-auth-env podman-n8n-task-runners`.
  systemd.services.n8n-runner-auth-env = {
    description = "Write the n8n runner auth token as a KEY=value env file";
    wantedBy = [ "multi-user.target" ];
    after = [ "sops-install-secrets.service" ];
    before = [ "podman-n8n-task-runners.service" ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      set -euo pipefail
      src=${config.sops.secrets.n8n_runner_auth_token.path}
      IFS= read -r line < "$src" || true
      case $line in
        N8N_RUNNERS_AUTH_TOKEN=?*) ;;
        *)
          echo "the runner secret is not an N8N_RUNNERS_AUTH_TOKEN= line: the container would start with an empty token" >&2
          exit 1
          ;;
      esac
      cat "$src" > /run/n8n-runner-auth.env
      chmod 0444 /run/n8n-runner-auth.env
    '';
  };

  virtualisation.oci-containers.containers.n8n-task-runners = {
    image = "docker.io/n8nio/runners:${n8nVersion}";

    environment = {
      N8N_RUNNERS_TASK_BROKER_URI = "http://192.168.18.22:5679";
      N8N_RUNNERS_AUTO_SHUTDOWN_TIMEOUT = "15";
    };

    environmentFiles = ["/run/n8n-runner-auth.env"];

    ports = [
      "20128:20128"
    ];
  };

  nix.settings.trusted-users = ["nixos-n8n-runner"];

  system.stateVersion = "26.05";
}
