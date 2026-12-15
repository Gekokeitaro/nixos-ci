{
  # Only for verified flake targets: Proxmox supplies eth0 and the route.
  networking.useDHCP = false;
  networking.dhcpcd.enable = false;
  networking.nameservers = ["192.168.18.1" "fe80::101%eth0"];
}
