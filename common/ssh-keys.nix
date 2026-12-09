# SSH public keys shared by the hosts, named after the comment each key
# carries. A host authorizes the subset its users need, in the order it has
# always used; a key that only one host should carry stays in that host's
# configuration.nix instead of here.
{
  poposOct2024 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIGApUnvphJshC3LJ4QxDu8fm3JqEnSWZ6ewhf6gQuF7V PopOS OCT 2024";
  nixosCiMay2026 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIFeASXjLf7TjNTxO5CZ4Aa6z8hyFG0CXAe4FhcpZOEp6 NixOS-CI MAY 2026";
  ibuki = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIDlKHmpR2Qi9jTM1xUWvtYT2uKpwl7d063DyowiZ4hBU ibuki";
  pablo = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIOItHReLpLr0DZHohVHBdqu7CePpsuQ3ANa0UsUX0xj+ pablo.bugarin.camara@gmail.com";
  nixosN8nSep2026 = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIJlIVU/DVCYrcuFm/DrU85FYrh1ZsDR0wc+AXsDwPreV nixos-n8n SEP 2026";
  deployRunner = "ssh-ed25519 AAAAC3NzaC1lZDI1NTE5AAAAIG1kMUYO4VHcsypjXFxKcmdzki6/L0dcIW2BW2eopotS deploy-runner";
}
