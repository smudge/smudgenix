# Drives and network shares in the file manager: USB and internal drives
# (via UDisks, mounted under /run/media/$USER on first open), plus SMB,
# SFTP, WebDAV, ... addresses and the Trash, all through GVfs.
{ config, lib, ... }:

let
  # A broadcast NetBIOS name lookup (how `smb://NAS-NAME/` finds a Windows
  # PC or NAS without DNS) gets its reply from the server's own address,
  # which the firewall doesn't count as an answer and drops. Conntrack's
  # NetBIOS helper matches the two up.
  netbiosRule = "OUTPUT -p udp -m udp --dport 137 -j CT --helper netbios-ns";
in
lib.mkIf config.smudgenix.desktop.niri.enable {
  # (Also turns on UDisks.)
  services.gvfs.enable = true;

  # Servers that advertise themselves over mDNS/DNS-SD (most NASes, printers,
  # Macs) listed under Network, and their `name.local` addresses resolved.
  # Opens UDP 5353 for Avahi.
  services.avahi = {
    enable = true;
    nssmdns4 = true;
    openFirewall = true;
  };

  boot.kernelModules = lib.mkIf (!config.networking.nftables.enable) [ "nf_conntrack_netbios_ns" ];
  networking.firewall = lib.mkIf (!config.networking.nftables.enable) {
    extraCommands = ''
      iptables -t raw -C ${netbiosRule} 2>/dev/null || iptables -t raw -A ${netbiosRule}
    '';
    extraStopCommands = ''
      iptables -t raw -D ${netbiosRule} 2>/dev/null || true
    '';
  };
}
