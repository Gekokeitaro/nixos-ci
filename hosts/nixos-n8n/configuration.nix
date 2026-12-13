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
      DB_POSTGRESDB_HOST = "192.168.18.91";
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

  # Generated, never hand-edited: `nix build .#n8n-workflows` writes them into this directory on
  # every switch, and the import into n8n stays manual (`n8n/coreapi/README.md`).
  systemd.tmpfiles.rules = [
    "C+ /var/lib/n8n/workflows 0755 root root - ${n8nWorkflows}"
  ];

  networking.firewall.allowedTCPPorts = [5678 5679];

  nix.settings.trusted-users = ["nixos-n8n"];

  system.stateVersion = "26.05";
}
