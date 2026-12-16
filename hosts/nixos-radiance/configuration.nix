{pkgs, ...}: let
  sshKeys = import ../../common/ssh-keys.nix;
  basePackages = import ../../common/base-packages.nix;
in {
  imports = [../../common];
  networking.hostName = "nixos-radiance";
  users.users.nixos-radiance = {
    isNormalUser = true;
    extraGroups = ["wheel"];
    openssh.authorizedKeys.keys = [sshKeys.pablo sshKeys.nixosCiMay2026];
  };
  environment.systemPackages = basePackages {inherit pkgs;};
  system.stateVersion = "26.05";
}
