{
  pkgs,
  config,
  ...
}: let
  sshKeys = import ../../common/ssh-keys.nix;
  basePackages = import ../../common/base-packages.nix;
in {
  imports = [
    ../../common
  ];

  sops = {
    age.keyFile = "/home/nixos-hindsight/.config/sops/age/keys.txt";
    secrets.hindsight-env = {
      sopsFile = ./secrets/hindsight-env.env;
      format = "dotenv";
      mode = "0444";
    };
  };

  networking.hostName = "nixos-hindsight";

  users.users.nixos-hindsight = {
    isNormalUser = true;
    extraGroups = ["wheel"];

    openssh.authorizedKeys.keys = [
      sshKeys.poposOct2024
      sshKeys.nixosCiMay2026
      sshKeys.pablo
      sshKeys.deployRunner
    ];
  };

  environment.systemPackages = basePackages {inherit pkgs;};

  virtualisation.oci-containers.containers.hindsight = {
    image = "ghcr.io/vectorize-io/hindsight:latest";

    environment = {
      HINDSIGHT_API_LLM_PROVIDER = "openai";
      HINDSIGHT_API_LLM_BASE_URL = "http://192.168.18.32:20128/v1";
      HINDSIGHT_API_LLM_MODEL = "static-best-free";
    };

    environmentFiles = [config.sops.secrets.hindsight-env.path];

    ports = ["8888:8888" "9999:9999"];
  };

  networking.firewall.allowedTCPPorts = [8888 9999];

  nix.settings.trusted-users = ["nixos-hindsight"];

  system.stateVersion = "26.05";
}
