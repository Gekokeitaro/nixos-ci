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
      description = ''
        The catalog: providers and models, and no API key. `pi-catalog` renders it into
        ~/.pi/agent/models.json at boot, splicing in the key it reads from sops.
      '';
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

    # The only secret this host has. It is not the catalog: a model list is edited whenever a model
    # is added, and encrypting it would mean a sops round-trip for an edit that has nothing to do
    # with the key. `pi-catalog` splices the two together at boot.
    sopsFile = lib.mkOption {
      type = lib.types.path;
      # Relative to this module, which sits one level below the host: the file belongs to the host,
      # not to the module's own directory.
      default = ../../secrets/pi-agent.yaml;
      description = "The sops file holding the `pi-api-key` value.";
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
      ++ lib.map (ext: "L+ ${agentDir}/extensions/${lib.baseNameOf ext} - - - - ${ext}") cfg.extensions;

    # There is no plaintext path for the key and no switch to turn one on: the catalog in this
    # repository carries an empty `apiKey`, and this secret is the only copy that ever holds it.
    sops.secrets.pi-api-key = {
      key = "pi-api-key";
      sopsFile = cfg.sopsFile;
      path = "/run/secrets/pi-api-key";
      mode = "0400";
      # A rotation has to reach both homes: this one, and the run user's copy.
      restartUnits = ["pi-catalog.service" "pi-seed.service"];
    };

    # Fails at evaluation rather than in activation: a host set up without the age key would
    # otherwise abort a switch halfway, on a machine with no console and a half-written /etc.
    assertions = [
      {
        assertion = config.sops.age.keyFile != null || config.sops.age.sshKeyPaths != [];
        message = "piCodingAgent needs config.sops.age.keyFile or sshKeyPaths to read ${cfg.sopsFile}.";
      }
    ];

    # Root renders it because root is who can read the secret, and the file it hands back is 0400 for
    # the user who runs `pi`. Runs again when the catalog changes or the key is rotated.
    systemd.services.pi-catalog = {
      description = "Render ${agentDir}/models.json from the catalog and the sops key";
      wantedBy = ["multi-user.target"];
      after = ["systemd-tmpfiles-setup.service"];
      restartTriggers = [cfg.modelsPath];
      path = [pkgs.jq];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
        # The rendered file carries the key; it is 0400 before it lands, not after.
        UMask = "0077";
      };
      script = ''
        set -eu
        key=${config.sops.secrets.pi-api-key.path}
        [ -s "$key" ] || { echo "pi-catalog: $key is empty" >&2; exit 1; }
        # Checked in the source and by name: assigning into a missing provider would create it and
        # hide exactly the mistake that makes `pi` start with no provider.
        jq -e '.providers["llama-swap"]' ${cfg.modelsPath} >/dev/null ||
          { echo "pi-catalog: ${cfg.modelsPath} has no llama-swap provider" >&2; exit 1; }
        jq --arg k "$(cat "$key")" '.providers["llama-swap"].apiKey = $k' ${cfg.modelsPath} \
          > ${agentDir}/models.json.new
        install -o ${user} -g users -m 0400 ${agentDir}/models.json.new ${agentDir}/models.json
        rm -f ${agentDir}/models.json.new
      '';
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
