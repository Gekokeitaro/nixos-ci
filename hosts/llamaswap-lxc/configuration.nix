{
  config,
  pkgs,
  isLlamacppRocm ? false,
  hostName,
  ...
}: let
  llamaCpp = import ./packages/llama-cpp {inherit pkgs isLlamacppRocm;};
  llama-server = "${llamaCpp}/bin/llama-server";

  # 1-June-26. FIX: DeviceLost seems to happen because between calls to model swaps there is not enough
  # time for the gpu state to be cleared. The wrapper adds 2s, which is tested and works.
  llama-server-delayed = pkgs.writeShellScript "llama-server-delayed" ''
    sleep 2
    exec ${llama-server} -lv 4 "$@"
  '';

  sshKeys = import ../../common/ssh-keys.nix;
  basePackages = import ../../common/base-packages.nix;
in {
  # The GPU side, the bench runner's pin and lock, and the API n8n calls; each owns its files under
  # modules/. The llama-swap service definition stays here: it is what the host is for.
  imports = [
    ../../common
    ./modules/gpu.nix
    ./modules/bench-runner.nix
    ./modules/benchapi.nix
  ];

  networking.hostName = hostName;

  users.users.${hostName} = {
    isNormalUser = true;

    extraGroups = ["wheel" "render" "video"];

    openssh.authorizedKeys.keys = [
      sshKeys.poposOct2024
      sshKeys.nixosCiMay2026
      sshKeys.ibuki
      sshKeys.pablo
      sshKeys.deployRunner
    ];

    packages = basePackages {
      inherit pkgs;
      extra = with pkgs; [
        jq
        vulkan-tools
        radeontop
        config.benchRunner.scripts
      ];
    };
  };

  services.llama-swap = {
    enable = true;
    listenAddress = "0.0.0.0";
    port = 8080;
    openFirewall = true; # Adds the port to allowedTCPPorts. Needed with Proxmox?
    settings = {
      includeAliasesInList = true;
      # Verbose enough to say why a stream ended. `llama-swap 268` accepts the key (its
      # config struct declares `logLevel`); `-validate` does not check the value, so this
      # is the conventional Go level name. Remove it once the ERR_API bursts are explained:
      # it is forensic scaffolding, not a serving setting. Measured 2026-11-20: at the
      # default level a whole burst leaves no trace of the client side, only
      # `recovered from upstream disconnection`.
      logLevel = "debug";
      # Discovers every model in ./models; archived/ stays out.
      models = import ./models {
        inherit pkgs;
        llama-server = llama-server-delayed;
      };
    };
  };

  nix.settings.trusted-users = ["nixos-llamaswap-rocm" "nixos-llamaswap-vulkan"];

  system.stateVersion = "26.05";
}
