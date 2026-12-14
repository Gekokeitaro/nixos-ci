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

  # benchapi's bearer is a secret only the ROCm host reads, so sops is enabled there alone: Vulkan
  # shares this file through `specialArgs` and serves no API. The age key is derived from the
  # host's SSH key (`.sops.yaml` lists the derived public key), so there is no second key to keep
  # by hand, and a reinstalled host must be re-added as a recipient — which is the honest answer,
  # because its identity changed.
  sops = pkgs.lib.mkIf isLlamacppRocm {
    defaultSopsFile = ./secrets.yaml;
    age.sshKeyPaths = ["/etc/ssh/ssh_host_ed25519_key"];
    secrets.benchapi_token = {
      mode = "0400";
    };
  };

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
    # Not `openFirewall`: that accepts the port from the whole LAN, and the API has no
    # authentication (v268 declares no key flag). The four sources that use it are below.
    openFirewall = false;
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

  # `:8080` answers four sources instead of the LAN: the host itself, `coreapi` (`.24`) whose
  # occupancy gate reads `/running` and `/slots`, OmniRoute (`.28`) which forwards every model
  # call, and the dev host (`.100`) whose browser is the only UI for loading a model and reading
  # its errors. Loopback is accepted earlier in `nixos-fw`. Both llama-swap hosts share this file:
  # the Vulkan host never serves, so the binds cost it nothing, and its own UI keeps working.
  # `.100` is a DHCP lease — `TASKS.md` holds the reservation that keeps this line true.
  networking.firewall.extraCommands = ''
    iptables -A nixos-fw -p tcp -s 192.168.18.11 --dport 8080 -j nixos-fw-accept
    iptables -A nixos-fw -p tcp -s 192.168.18.24 --dport 8080 -j nixos-fw-accept
    iptables -A nixos-fw -p tcp -s 192.168.18.28 --dport 8080 -j nixos-fw-accept
    iptables -A nixos-fw -p tcp -s 192.168.18.100 --dport 8080 -j nixos-fw-accept
  '';

  nix.settings.trusted-users = ["nixos-llamaswap-rocm" "nixos-llamaswap-vulkan"];

  system.stateVersion = "26.05";
}
