# Doxie scanners, without Doxie's (Windows/macOS-only) app:
#
# - Doxie Pro DX400 (USB 2740:000c): scanned from the browser with
#   ./doxie-scanner.nix (started when its page is opened, e.g. by the
#   launcher's "Doxie Scanner", and stopped once it's been closed a while),
#   which crops, straightens and turns pages upright, reorders them, and
#   exports PDFs. While it runs, the scanner's own button starts a scan too.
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
  # Where the app itself listens, behind the proxy on cfg.port.
  backend = "127.0.0.1:${toString (cfg.port + 1)}";

  # Until the app answers, so the proxy (After= it) doesn't pass on the
  # first request to a port nothing's listening on yet.
  waitForApp = pkgs.writeShellScript "doxie-scanner-wait" ''
    for _ in $(seq 100); do
      ${lib.getExe pkgs.curl} -sf -o /dev/null http://${backend}/api/version && exit 0
      sleep 0.1
    done
    exit 1
  '';

  importScans = pkgs.writeShellApplication {
    name = "doxie-import";
    runtimeInputs = with pkgs; [ udisks util-linux findutils coreutils diffutils libnotify ];
    text = builtins.readFile ./doxie-import.sh;
  };
in
{
  options.smudgenix.doxie = {
    enable = lib.mkEnableOption "Doxie scanners: the Doxie Pro DX400 from the browser, plus NAPS2 for editing and OCR";
    port = lib.mkOption {
      type = lib.types.port;
      default = 8740;
      description = "The (localhost-only) port the DX400's web app is on. (The app itself uses the next one.)";
    };
    idleTimeout = lib.mkOption {
      type = lib.types.str;
      default = "15min";
      description = "How long the DX400's web app runs after its last connection (its page closed).";
    };
    importTo = lib.mkOption {
      type = lib.types.nullOr lib.types.str;
      default = null;
      example = "Scans";
      description = ''
        A folder, in the home folder, to move a Doxie Go's scans to whenever
        its SD card is plugged in, each named by when it was scanned
        (2026-12-06_143005.jpg, then _2, _3, ... in the same second). Each is
        deleted from the card once its copy is on disk and matches it; any
        that fail stay on the card. Null: left on it.
      '';
    };
    cardLabel = lib.mkOption {
      type = lib.types.str;
      default = "DOXIE";
      description = "The Doxie Go's SD card's (filesystem) label, as it's recognised by.";
    };
  };

  config = lib.mkIf cfg.enable {
    # The DX400 is opened by whoever's logged in at the seat. (Before
    # 73-seat-late.rules, which turns the uaccess tag into an ACL.) And a
    # Doxie Go's card, when it's plugged in, emptied into importTo by each
    # logged-in user's doxie-import@<device> (below).
    services.udev.packages = [
      (pkgs.writeTextDir "lib/udev/rules.d/70-doxie.rules" (''
        SUBSYSTEM=="usb", ATTR{idVendor}=="2740", ATTR{idProduct}=="000c", TAG+="uaccess"
      '' + lib.optionalString (cfg.importTo != null) ''
        ACTION=="add", SUBSYSTEM=="block", ENV{ID_FS_USAGE}=="filesystem", ENV{ID_FS_LABEL}=="${cfg.cardLabel}", TAG+="systemd", ENV{SYSTEMD_USER_WANTS}+="doxie-import@%k.service"
      ''))
    ];

    systemd.user.services."doxie-import@" = lib.mkIf (cfg.importTo != null) {
      description = "Move the Doxie Go's scans on %I to ~/${cfg.importTo}";
      unitConfig.ConditionUser = "!@system";
      environment.DOXIE_INBOX = "%h/${cfg.importTo}";
      serviceConfig = {
        Type = "oneshot";
        ExecStart = "${lib.getExe importScans} %I";
      };
    };

    # Started on demand: the first connection to cfg.port starts a proxy
    # (doxie-scanner) in front of the app (doxie-scanner-server). The proxy
    # exits once nothing's been connected for idleTimeout (the page, while
    # open, polls the scanner's status), and the app, no longer needed by
    # it, stops too.
    systemd.user.sockets.doxie-scanner = {
      description = "Doxie Pro DX400 web app";
      unitConfig.ConditionUser = "!@system";
      wantedBy = [ "sockets.target" ];
      listenStreams = [ "127.0.0.1:${toString cfg.port}" ];
    };

    systemd.user.services.doxie-scanner = {
      description = "Doxie Pro DX400 web app (proxy, until idle)";
      bindsTo = [ "doxie-scanner-server.service" ];
      after = [ "doxie-scanner-server.service" ];
      serviceConfig.ExecStart =
        "${config.systemd.package}/lib/systemd/systemd-socket-proxyd --exit-idle-time=${cfg.idleTimeout} ${backend}";
    };

    systemd.user.services.doxie-scanner-server = {
      description = "Doxie Pro DX400 web app";
      unitConfig.StopWhenUnneeded = true;
      environment = {
        DOXIE_LISTEN_ADDR = backend;
        # Its scans, until they're exported or deleted.
        DOXIE_DATA_DIR = "%S/doxie-scanner";
      };
      serviceConfig = {
        ExecStart = lib.getExe doxie-scanner;
        ExecStartPost = waitForApp;
        StateDirectory = "doxie-scanner";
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
        exec = "xdg-open ${url}";
        icon = "scanner";
        categories = [ "Graphics" "Scanning" ];
      })
    ];
  };
}
