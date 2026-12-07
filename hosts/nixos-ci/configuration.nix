{
  pkgs,
  ...
}: let
  sshKeys = import ../../common/ssh-keys.nix;
  basePackages = import ../../common/base-packages.nix;
in {
  imports = [
    ../../common
    ./modules/forgejo-runner.nix
  ];

  sops = {
    defaultSopsFile = ./secrets.yaml;
    age.keyFile = "/home/nixos-ci/.config/sops/age/keys.txt";
    secrets.forgejo-runner-token = {};
  };

  users.users.nixos-ci = {
    isNormalUser = true;

    extraGroups = ["wheel"];

    openssh.authorizedKeys.keys = [
      sshKeys.poposOct2024
      sshKeys.ibuki
      sshKeys.pablo
    ];

    packages = basePackages {
      inherit pkgs;
      extra = [pkgs.bat];
    };
  };

  programs.ssh.extraConfig = ''
    Host nixos-llamaswap-rocm
    HostName 192.168.18.11
  '';

  system.stateVersion = "26.05";
}
