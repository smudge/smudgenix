# Doxie scanners, without Doxie's (Windows/macOS-only) app:
#
# - Doxie Pro DX400 (USB 2740:000c): scanned from the browser with
#   ./doxie-scanner.nix, as each user's `doxie-scanner` service (started by
#   the launcher's "Doxie Scanner"), which crops, straightens and turns
#   pages upright, reorders them, and exports PDFs. While it runs, the
#   scanner's own button starts a scan too.
# - Doxie Go SE DX255: scans to its SD card, which shows up as a USB drive
#   (named DOXIE) when it's plugged in and switched on. (Don't scan while
#   it's mounted: the scanner can't write to the card then.)
#
# Then NAPS2, for the rest of what Doxie's app did: import either one's
# scans (or scan to it), crop, rotate, deskew, adjust colours, reorder and
# combine pages ("staple"), and save searchable (OCR'd) PDFs.
{ config, lib, pkgs, ... }:

let
  cfg = config.smudgenix.doxie;
  doxie-scanner = pkgs.callPackage ./doxie-scanner.nix { };
  url = "http://localhost:${toString cfg.port}";

  # The launcher's "Doxie Scanner": starts the service (if it isn't
  # running), waits for it to answer, then opens it in the browser.
  launcher = pkgs.writeShellApplication {
    name = "doxie-scanner-open";
    runtimeInputs = [ pkgs.systemd pkgs.curl pkgs.xdg-utils pkgs.libnotify ];
    text = ''
      systemctl --user start doxie-scanner.service
      for _ in $(seq 50); do
        if curl -sf -o /dev/null ${url}/api/version; then
          exec xdg-open ${url}
        fi
        sleep 0.1
      done
      notify-send -i scanner "Doxie Scanner didn't start" \
        "journalctl --user -u doxie-scanner says why."
      exit 1
    '';
  };
in
{
  options.smudgenix.doxie = {
    enable = lib.mkEnableOption "Doxie scanners: the Doxie Pro DX400 from the browser, plus NAPS2 for editing and OCR";
    port = lib.mkOption {
      type = lib.types.port;
      default = 8740;
      description = "The (localhost-only) port the DX400's web app listens on.";
    };
  };

  config = lib.mkIf cfg.enable {
    # The DX400 is opened by whoever's logged in at the seat. (Before
    # 73-seat-late.rules, which turns the uaccess tag into an ACL.)
    services.udev.packages = [
      (pkgs.writeTextDir "lib/udev/rules.d/70-doxie.rules" ''
        SUBSYSTEM=="usb", ATTR{idVendor}=="2740", ATTR{idProduct}=="000c", TAG+="uaccess"
      '')
    ];

    # Not started at login: the launcher starts it, and it runs until
    # logout (or `systemctl --user stop doxie-scanner`).
    systemd.user.services.doxie-scanner = {
      description = "Doxie Pro DX400 web app";
      unitConfig.ConditionUser = "!@system";
      partOf = [ "graphical-session.target" ];
      after = [ "graphical-session.target" ];
      environment = {
        DOXIE_LISTEN_ADDR = "127.0.0.1:${toString cfg.port}";
        # Its scans, until they're exported or deleted.
        DOXIE_DATA_DIR = "%S/doxie-scanner";
      };
      serviceConfig = {
        ExecStart = lib.getExe doxie-scanner;
        StateDirectory = "doxie-scanner";
        Restart = "on-failure";
        RestartSec = 5;
      };
    };

    # (./naps2.nix.)
    smudgenix.naps2.enable = true;

    environment.systemPackages = [
      (pkgs.makeDesktopItem {
        name = "doxie-scanner";
        desktopName = "Doxie Scanner";
        genericName = "Document Scanner";
        comment = "Scan with the Doxie Pro DX400";
        exec = lib.getExe launcher;
        icon = "scanner";
        categories = [ "Graphics" "Scanning" ];
      })
    ];
  };
}
