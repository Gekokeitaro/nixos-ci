{
  pkgs,
  config,
  ...
}: let
  sshKeys = import ../../common/ssh-keys.nix;
  basePackages = import ../../common/base-packages.nix;
in {
  imports = [../../common];

  users.users.nixos-omniroute = {
    isNormalUser = true;
    extraGroups = ["wheel"];
    openssh.authorizedKeys.keys = [
      sshKeys.poposOct2024
      sshKeys.nixosCiMay2026
      sshKeys.pablo
      # The Forgejo runner's deploy key, the same one the model host carries: it is what
      # `.forgejo/workflows/deploy-omniroute.yml` authenticates with. It only works once
      # this configuration has been applied to the host **once by hand** — a key cannot
      # deploy itself.
      sshKeys.deployRunner
    ];
    packages = basePackages {
      inherit pkgs;
      extra = [pkgs.jq];
    };
  };

  systemd.tmpfiles.rules = ["d /var/lib/omniroute 0750 1000 1000 -"];

  virtualisation.oci-containers.containers = {
    omniroute = {
      image = "docker.io/diegosouzapw/omniroute:latest";

      environment = {
        # PUID/PGID must match the owner of the volumes on the host,
        # otherwise: permission errors.
        PUID = "1000";
        PGID = "1000";
        TZ = "Europe/Madrid";
        OMNIROUTE_BOOTSTRAPPED = "true";
        STREAM_READINESS_TIMEOUT_MS = "300000";
        STREAM_READINESS_MAX_TIMEOUT_MS = "600000";
        STREAM_IDLE_TIMEOUT_MS = "600000";
      };

      volumes = ["/var/lib/omniroute:/app/data"];

      ports = [
        "20128:20128"
      ];
    };
  };

  nix.settings.trusted-users = ["nixos-omniroute"];

  system.stateVersion = "26.05";
}
