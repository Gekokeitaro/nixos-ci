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

  # The runners image has no _FILE support and --env-file wants KEY=value, but the
  # sops yaml decrypts to "key: value". This oneshot rewrites it into env-file shape;
  # it runs after the secrets land and before the container. A token rotation needs
  # `systemctl restart n8n-runner-auth-env podman-n8n-task-runners` by hand.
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
      token="$(sed -n 's/^n8n_runner_auth_token:[[:space:]]*//p' ${config.sops.secrets.n8n_runner_auth_token.path})"
      printf 'N8N_RUNNERS_AUTH_TOKEN=%s\n' "$token" > /run/n8n-runner-auth.env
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
