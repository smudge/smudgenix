# Per-host NixOS flake.
#
# This file lives (uncommitted) at /etc/nixos/flake.nix alongside the
# generated hardware-configuration.nix, and holds everything specific to this
# machine. Apply with:
#
#   smx os config apply
#
# Pull in upstream changes (regenerating flake.lock from scratch) with:
#
#   smx os update

{
  description = "Per-host NixOS config";

  inputs.nixos.url = "github:smudge/smudgenix";

  outputs = { self, nixos }: let
    hostname = "<YOUR HOSTNAME HERE>";
  in {
    nixosConfigurations.${hostname} = nixos.lib.mkSystem {
      # Settings from `smx os config set` (if any; they win over this file's).
      settings = ./smudgenix.toml;
      modules = [
        ./hardware-configuration.nix
        # nixos.hardware.nixosModules.<YOUR NIXOS HARDWARE TYPE>
        ({ config, pkgs, ... }: {
          networking.hostName = hostname;
          time.timeZone = "UTC";
          # NixOS release of this host's first install. Never change it after
          # installing (`nixos-version` shows the current release):
          system.stateVersion = "26.11";

          smudgenix = {
            user = {
              name = "<YOUR USERNAME HERE>";
              description = "<YOUR HUMAN NAME HERE>";
              # Pre-fills the git identity in the generated home flake
              # (otherwise, fill it in there after first login):
              # git = { name = "<GIT NAME>"; email = "<GIT EMAIL>"; };
            };
            hiDPI = false;
            gaming = false;
            # Dual-booting Windows (lists it in GRUB, keeps the clock in
            # local time, and boots whichever OS booted last):
            # windowsCompat = true;
            desktop = {
              # niri (scrollable tiling) with the Noctalia shell; turn off for
              # a machine without a desktop:
              # niri.enable = true;
              # keyRepeat = { delay = 200; rate = 40; };
              # touchpad.tapToClick = true;
              # binds."Mod+T" = ''spawn "alacritty"'';
              # noctalia.settings.bar.default.position = "bottom";
            };
            # Default apps (installed, and set as defaults for their files):
            # apps = {
            #   browser = pkgs.firefox;
            #   terminal = pkgs.alacritty;
            #   fileManager = pkgs.yazi; # in the terminal (default: Luciole)
            #   imageViewer = pkgs.imv;
            #   pdfViewer = pkgs.papers; # default: the browser
            #   filePicker = "yazi"; # in niri (default: "luciole"; or "gtk")
            # };
            # Daily auto-update time, in `time.timeZone` (or any systemd
            # calendar spec via `autoUpdate.dates`):
            # autoUpdate.time = "04:00";
            # Reboot after updates that need it (default: notify instead):
            # autoUpdate.reboot = true;
          };

          # Host-specific overrides & additions go here.
        })
      ];
    };
    nixosConfigurations.default = self.nixosConfigurations.${hostname};
  };
}
