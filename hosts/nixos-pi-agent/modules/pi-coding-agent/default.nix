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

    # Files copied into ~/.pi/agent/extensions/, the directory `pi` discovers on its own.
    # A copy rather than a symlink or a `--extension` flag: the extension can write its own
    # config beside itself, and the wrapper stays free of per-invocation flags that would
    # also reach `pi install` and `pi config`.
    extensions = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [];
      description = "Extension files copied to ~/.pi/agent/extensions/ on boot.";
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

    # `settings.json` is not here: `pi-agent-sync` writes it on boot, as the user, and a tmpfiles copy
    # of the same file was a second mechanism with the same effect.
    systemd.tmpfiles.rules = [
      "d ${home}/.pi 0755 ${user} users -"
      "d ${agentDir} 0755 ${user} users -"
      # Where the wrapper's `NPM_CONFIG_PREFIX` default points: `pi` installs the `packages` list from
      # `settings.json` there.
      "d ${agentDir}/npm 0755 ${user} users -"
    ];

    # There is no plaintext path for the key and no switch to turn one on: the catalog in this
    # repository carries an empty `apiKey`, and this secret is the only copy that ever holds it.
    sops.secrets.pi-api-key = {
      key = "pi-api-key";
      sopsFile = cfg.sopsFile;
      path = config.piCatalog.apiKeyPath;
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
      {
        # The first entry is the template for every role variant: `--model "<id>:role"` misses the
        # lookup, `resolveCliModel` falls back to `providerModels[0]`, and the variant copies that
        # window. So widening the first entry widens all of them, and nothing at runtime would say
        # so — a variant would simply compact later than the run needs. Checked here instead.
        assertion = let
          models = (builtins.fromJSON (builtins.readFile cfg.modelsPath)).providers."llama-swap".models;
        in
          models != [] && (builtins.head models).contextWindow <= 65536;
        message = ''
          ${toString cfg.modelsPath}: the first `llama-swap` model must exist and stay at or below
          65536 of `contextWindow`. It is the template every role variant inherits, so widening it
          widens all of them.
        '';
      }
    ];

    # Root renders it because root is who can read the secret, and the file it hands back is 0400 for
    # the user who runs `pi`. Runs again when the catalog changes or the key is rotated. The script is
    # `modules/catalog`, shared with the run user's copy: one renderer, two owners.
    systemd.services.pi-catalog = {
      description = "Render ${agentDir}/models.json from the catalog and the sops key";
      wantedBy = ["multi-user.target"];
      after = ["systemd-tmpfiles-setup.service"];
      restartTriggers = [cfg.modelsPath];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = ''
        # SETTINGS is the declaration in this repository, not the copy in the home: `pi-agent-sync`
        # writes that copy and nothing orders it before this unit, so reading it here would make the
        # check depend on which of the two ran first. The two files are the same content.
        exec ${config.piCatalog.render}/bin/pi-render-catalog \
          ${cfg.modelsPath} ${cfg.settingsPath} ${user} users ${agentDir}/models.json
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
        # `pi` discovers ~/.pi/agent/extensions/ on every start. Copied, not linked:
        # the extension may write its config beside itself, and the store is read-only.
        install -d -m 0755 ${agentDir}/extensions
        ${lib.concatMapStrings (e: "install -m 0644 ${e} ${agentDir}/extensions/\n") cfg.extensions}
      '';
    };
  };
}
