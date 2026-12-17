{pkgs, ...}: let
  sshKeys = import ../../common/ssh-keys.nix;
  basePackages = import ../../common/base-packages.nix;
  radiance = import ./packages/radiance {inherit pkgs;};
  settings = ./radiance.yaml;
in {
  imports = [../../common];
  networking.hostName = "nixos-radiance";
  users.users.nixos-radiance = {
    isNormalUser = true;
    extraGroups = ["wheel"];
    openssh.authorizedKeys.keys = [
      sshKeys.pablo
      sshKeys.nixosCiMay2026
      sshKeys.deployRunner
    ];
  };
  users.groups.radiance = {};
  users.users.radiance = {
    isSystemUser = true;
    group = "radiance";
    extraGroups = ["render" "video"];
  };
  environment.systemPackages = basePackages {
    inherit pkgs;
    extra = [radiance pkgs.rocmPackages.rocminfo];
  };
  nix.settings.trusted-users = ["nixos-radiance"];
  system.stateVersion = "26.05";
  systemd.tmpfiles.rules = ["d /models 0755 root root -"];
  systemd.services.radiance = {
    description = "Radiance local inference";
    serviceConfig = {
      User = "radiance";
      ReadOnlyPaths = ["/models"];
      Restart = "no";
      MemoryMax = "16G";
      MemorySwapMax = 0;
      ExecCondition = "${pkgs.coreutils}/bin/test -f /models/local.rad";
      ExecStartPre = "${radiance}/bin/radiance --config ${settings} --check";
      ExecStart = "${radiance}/bin/radiance --config ${settings}";
    };
  };
}
