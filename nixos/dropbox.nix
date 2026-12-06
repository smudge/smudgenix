# Dropbox, mounted (by rclone, as each user's `dropbox` service) at
# ~/Dropbox: the whole tree is there at once, and a file is only downloaded
# when something opens it. What's saved or copied in is uploaded in the
# background; changes from elsewhere show up within a minute or so. Opened
# files are cached (in ~/.cache/rclone, up to `cacheSize`) for a while.
#
# Each user links their account once, with `rclone config` (see the README);
# until then the service is skipped.
{ config, lib, pkgs, ... }:

let
  cfg = config.smudgenix.dropbox;
  rclone = lib.getExe pkgs.rclone;
  mountPoint = "%h/${cfg.mountPoint}";

  # Skips (rather than fails) the service until the remote's configured.
  linked = pkgs.writeShellScript "dropbox-linked" ''
    ${rclone} listremotes | ${pkgs.gnugrep}/bin/grep -qxF ${lib.escapeShellArg "${cfg.remote}:"}
  '';
in
{
  options.smudgenix.dropbox = {
    enable = lib.mkEnableOption "Dropbox, mounted on demand (via rclone) in each user's home";

    remote = lib.mkOption {
      type = lib.types.str;
      default = "dropbox";
      description = "The rclone remote to mount (as named in `rclone config`).";
    };

    mountPoint = lib.mkOption {
      type = lib.types.str;
      default = "Dropbox";
      description = "Where to mount it, relative to the home folder. (Must be empty.)";
    };

    cacheSize = lib.mkOption {
      type = lib.types.str;
      default = "10G";
      example = "2G";
      description = ''
        How much of what's been opened to keep, for opening again (and
        offline). Files waiting to upload are kept regardless.
      '';
    };

    extraArgs = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [ ];
      example = [ "--vfs-cache-max-age=24h" ];
      description = "More `rclone mount` flags.";
    };
  };

  config = lib.mkIf cfg.enable {
    environment.systemPackages = [ pkgs.rclone ];

    systemd.user.services.dropbox = {
      description = "Dropbox, mounted at ~/${cfg.mountPoint}";
      unitConfig.ConditionUser = "!@system";
      # From login, not just the desktop's (for terminals and SSH too).
      wantedBy = [ "default.target" ];
      # rclone runs the setuid fusermount3 to mount and unmount.
      path = [ "/run/wrappers" ];
      serviceConfig = {
        Type = "notify";
        ExecCondition = linked;
        ExecStartPre = "${pkgs.coreutils}/bin/mkdir -p ${lib.escapeShellArg mountPoint}";
        ExecStart = lib.escapeShellArgs ([
          rclone "mount" "${cfg.remote}:" mountPoint
          # Files read and written through a local cache: apps can seek and
          # write in place, and only what's opened is downloaded.
          "--vfs-cache-mode=full"
          "--vfs-cache-max-size=${cfg.cacheSize}"
          # Folder listings kept until Dropbox says they've changed (which
          # rclone asks every minute), not refetched on every visit.
          "--dir-cache-time=1000h"
        ] ++ cfg.extraArgs);
        # A mount left behind by a crash would keep it from mounting again.
        ExecStopPost = "-/run/wrappers/bin/fusermount3 -uz ${lib.escapeShellArg mountPoint}";
        Restart = "on-failure";
        RestartSec = 30;
      };
    };
  };
}
