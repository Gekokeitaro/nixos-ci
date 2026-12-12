# `pi-cage`: the `GUARD=1` cage as a command of its own, beside `pi-run`.
{
  config,
  lib,
  pkgs,
  ...
}: let
  cfg = config.piRunner;
  root = "/var/lib/pi-agent";

  # The cage `GUARD=1` already builds, as a command of its own: everything read-only except the
  # run's work/, sessions/ and tmp/, with `$HOME/.pi/agent` overlaid so `pi`'s trust.json.lock
  # lands in a tmpfs instead of killing it on a read-only home. It is `battery/bin/pi-guard` from
  # the pinned harness plus the three writable dirs defaulted under the run root — the mount set
  # keeps one owner, and a `bwrap` inside `bwrap` is never needed. gate B1's probe is
  # `sudo -u pi-runner pi-cage pi --version`.
  #
  # The script is `lib/pi-cage.sh` verbatim; `@ROOT@`, `@CAGE_PATH@` and `@HARNESS@` are the values
  # this string used to interpolate.
  piCage = pkgs.writeShellScriptBin "pi-cage" (
    lib.replaceStrings
    ["@ROOT@" "@CAGE_PATH@" "@HARNESS@"]
    [
      root
      (lib.makeBinPath [
        pkgs.bash
        pkgs.coreutils
        pkgs.bubblewrap
        pkgs.pi-coding-agent
        pkgs.ripgrep
        pkgs.fd
      ])
      "${cfg.harnessSource}"
    ]
    (builtins.readFile ./lib/pi-cage.sh)
  );
in {
  config = lib.mkIf cfg.enable {
    environment.systemPackages = [piCage];
  };
}
