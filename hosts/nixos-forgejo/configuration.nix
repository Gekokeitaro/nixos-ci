# nixos-forgejo: hosts Forgejo, a self-hosted Git forge.
# Forgejo is a community fork of Gitea focused on privacy.
# Official docs: https://forgejo.org/docs/latest/
# NixOS module: https://search.nixos.org/options?query=services.forgejo
#
# Database: SQLite (no external server, enough for personal use).
# HTTP dashboard reachable on port 3000 of the container.
#
# First boot:
#   1. Deploy the LXC image on Proxmox.
#   2. Open http://<lxc-ip>:3000 → first-run configuration wizard.
#   3. Create the administrator user from the UI.
#   4. Once open registration is no longer needed, change
#      services.forgejo.settings.service.DISABLE_REGISTRATION to true
#      and apply: nixos-rebuild switch --flake .#nixos-forgejo
#
# Actions (CI/CD) are not enabled in this first version; they can be
# enabled by adding settings.actions.ENABLED = true once there is
# a configured runner.
{
  pkgs,
  config,
  ...
}: let
  sshKeys = import ../../common/ssh-keys.nix;
  basePackages = import ../../common/base-packages.nix;
in {
  imports = [
    ../../common # LXC base: openssh, sudo, automatic gc, boot.isContainer…
  ];

  networking.hostName = "nixos-forgejo";

  # Maintenance user. Only used for SSH and admin tasks.
  # The Forgejo service runs under its own system user (`forgejo`),
  # created automatically by the NixOS module.
  users.users.nixos-forgejo = {
    isNormalUser = true;
    extraGroups = ["wheel"]; # passwordless sudo (see common: wheelNeedsPassword = false)

    openssh.authorizedKeys.keys = [
      sshKeys.poposOct2024
      sshKeys.nixosCiMay2026
      sshKeys.pablo
      # The Forgejo runner's deploy key, so the backup timer on nixos-ci can pull the database.
      # The issues and labels are workspace state and live only here.
      sshKeys.deployRunner
    ];
  };

  # CLI tools available to every user of the system.
  # NOTE: users.users.<name>.packages does not exist in pure NixOS
  # modules (only in home-manager); packages always go here.
  environment.systemPackages = basePackages {
    inherit pkgs;
    extra = with pkgs; [
      # The backup timer on nixos-ci asks for an online copy of the SQLite database with this.
      pkgs.sqlite
      (writeShellScriptBin "forgejo-admin" ''
        exec sudo -u ${config.services.forgejo.user} \
        ${config.services.forgejo.package}/bin/forgejo \
        --work-path ${config.services.forgejo.stateDir} "$@"
      '')
    ];
  };

  services.forgejo = {
    enable = true;

    # SQLite needs no additional database server.
    # Production with a heavy load would have to migrate to PostgreSQL, but
    # for personal use with a few repositories it is perfectly viable.
    database.type = "sqlite3";

    # Application configuration (equivalent to Gitea/Forgejo's app.ini).
    # Full option reference: https://forgejo.org/docs/latest/admin/config-cheat-sheet/
    settings = {
      # false → registration is open; anyone can create an account.
      # Set to true once the admin exists, to close public registration.
      service.DISABLE_REGISTRATION = true;
      actions.ENABLED = true;

      # A webhook target must pass Forgejo's allowlist, whose default (`external`)
      # blocks RFC 1918 addresses: a delivery to the n8n host on .22 never leaves
      # this container (the factory's event door). Name the host, not `private`.
      webhook.ALLOWED_HOST_LIST = "192.168.18.22";

      server = {
        # Port the internal Forgejo HTTP server listens on.
        # Nginx or another reverse proxy can forward here if HTTPS is wanted.
        HTTP_PORT = 3000;

        # Domain Forgejo uses to build absolute URLs (clones, emails…).
        # With "localhost" it only works from inside the container; change to
        # the real IP or FQDN of the LXC when a permanent domain is configured.
        DOMAIN = "192.168.18.31";

        # Root URL that appears in interface links and hooks.
        # Must match DOMAIN. If a reverse proxy with HTTPS is added,
        # change to https://<domain>/.
        ROOT_URL = "http://192.168.18.31:3000/";
      };
    };
  };

  # Open the dashboard port in the LXC's internal firewall.
  # On Proxmox the traffic between the host network and the LXC goes through
  # the virtual network interface; without this rule the packet would be dropped
  # before reaching the Forgejo process.
  networking.firewall.allowedTCPPorts = [3000];

  nix.settings.trusted-users = ["nixos-forgejo"];

  # Enable the `nix` and `nixos-rebuild --flake` commands inside the LXC,
  # required to apply configuration changes from the container itself.
  system.stateVersion = "26.05";
}
