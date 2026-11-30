{ config, lib, pkgs, ... }:

let
  profile = config.smudgenix.nextdns.profile;
in
{
  options.smudgenix.nextdns.profile = lib.mkOption {
    type = lib.types.nullOr (lib.types.strMatching "[0-9a-z]+");
    default = null;
    example = "abcdef";
    description = ''
      A NextDNS profile ID (abcdef for abcdef.dns.nextdns.io; NextDNS is a
      paid service) to send all of this host's DNS to, over DNS-over-HTTPS.
      Unset, DNS goes to the network's servers, as usual.
    '';
  };

  config = lib.mkIf (profile != null) {
    services.nextdns = {
      enable = true;
      arguments = [
        "-profile" profile
        "-listen" "127.0.0.1:53"
        "-cache-size" "10MB"
        # Shows up as this host in the profile's logs.
        "-report-client-info"
        # (Avahi already does mDNS.)
        "-mdns" "disabled"
      ];
    };
    # For `nextdns status`, `nextdns log`, etc.
    environment.systemPackages = [ pkgs.nextdns ];

    # The system resolves through it, rather than `nextdns activate` editing
    # resolv.conf. And NetworkManager doesn't add the network's servers, which
    # would answer some queries around it.
    networking.nameservers = [ "127.0.0.1" ];
    networking.networkmanager.dns = "none";
  };
}
