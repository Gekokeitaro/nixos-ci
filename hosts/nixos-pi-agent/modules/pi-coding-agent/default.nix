{
  config,
  lib,
  pkgs,
  ...
}: let
  user = "nixos-pi-agent";
  home = config.users.users.${user}.home;
  agentDir = "${home}/.pi/agent";
  cfg = config.piCodingAgent;
in {
  options.piCodingAgent = {
    enable = lib.mkEnableOption "pi-coding-agent";

    # No defaults on purpose: `./config/` is the host's directory, not this module's, so a default
    # here would resolve next to the module and be wrong. Every host sets both.
    modelsPath = lib.mkOption {
      type = lib.types.path;
      description = "Path to models.json copied to ~/.pi/agent/models.json";
    };

    settingsPath = lib.mkOption {
      type = lib.types.path;
      description = "Path to settings.json copied to ~/.pi/agent/settings.json";
    };

    extensions = lib.mkOption {
      type = lib.types.listOf lib.types.path;
      default = [];
      description = "Extension files symlinked to ~/.pi/agent/extensions/";
    };

    useSops = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Render `models.json` from a sops secret instead of symlinking the plaintext catalog. Off
        while the host runs on the key written in `config/models.json`; turning it on is the last
        step of moving that key out of Git, and it needs the age key and the encrypted file first.
      '';
    };

    sopsFile = lib.mkOption {
      type = lib.types.path;
      # Relative to this module, which sits one level below the host: the file belongs to the host,
      # not to the module's own directory.
      default = ../../secrets/pi-agent.yaml;
      description = "The sops file whose `pi-agent/models.json` value is the catalog.";
    };

  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [
      (pkgs.symlinkJoin {
        name = "pi-coding-agent";
        paths = [pkgs.pi-coding-agent];
        nativeBuildInputs = [pkgs.makeWrapper];
        postBuild = ''
          wrapProgram $out/bin/pi \
            --prefix PATH : ${lib.makeBinPath [pkgs.nodejs pkgs.ripgrep pkgs.fd]} \
            --set-default NPM_CONFIG_PREFIX ${agentDir}/npm/ \
            --set-default PI_SKIP_VERSION_CHECK 1 \
            --set-default PI_TELEMETRY 0
        '';
      })
    ];

    systemd.tmpfiles.rules =
      [
        "d ${home}/.pi 0755 ${user} users -"
        "d ${agentDir} 0755 ${user} users -"
        "d ${agentDir}/npm 0755 ${user} users -"
        "d ${agentDir}/extensions 0755 ${user} users -"

        "C+ ${agentDir}/settings.json 0644 ${user} users - ${cfg.settingsPath}"
      ]
      # A symlink into the store, because the catalog is a build input rather than state. With
      # `useSops` on, sops-nix writes the same path and this rule would fight it for ownership.
      ++ lib.optionals (!cfg.useSops) [
        "L+ ${agentDir}/models.json - - - - ${cfg.modelsPath}"
      ]
      ++ lib.map (ext: "L+ ${agentDir}/extensions/${lib.baseNameOf ext} - - - - ${ext}") cfg.extensions;

    # One secret, the whole file: `models.json` is a single JSON document, so splitting the key out
    # would need a template per field and a second copy of the catalog to drift. sops writes it
    # 0400 into the agent's directory, which is the only difference from the symlink above.
    sops = lib.mkIf cfg.useSops {
      secrets."pi-agent/models.json" = {
        sopsFile = cfg.sopsFile;
        path = "${agentDir}/models.json";
        owner = user;
        group = "users";
        mode = "0400";
      };
    };

    systemd.services.pi-agent-sync = {
      wantedBy = ["multi-user.target"];
      after = ["systemd-tmpfiles-setup.service" "systemd-tmpfiles-resetup.service"];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        User = user;
        Group = "users";
      };
      script = ''
        cp -f --no-preserve=mode,ownership ${cfg.settingsPath} ${agentDir}/settings.json
      '';
    };
  };
}
