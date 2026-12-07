{
  pkgs,
  config,
  ...
}: let
  sshKeys = import ../../common/ssh-keys.nix;
  basePackages = import ../../common/base-packages.nix;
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

  virtualisation.oci-containers.containers.n8n-task-runners = {
    image = "docker.io/n8nio/runners:stable";

    environment = {
      N8N_RUNNERS_TASK_BROKER_URI = "http://192.168.18.22:5679";
      N8N_RUNNERS_AUTO_SHUTDOWN_TIMEOUT = "15";
    };

    environmentFiles = [config.sops.secrets.n8n_runner_auth_token.path];

    ports = [
      "20128:20128"
    ];
  };

  nix.settings.trusted-users = ["nixos-n8n-runner"];

  system.stateVersion = "26.05";
}
