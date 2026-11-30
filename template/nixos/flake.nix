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
        # An NVIDIA GPU, on a desktop (smudgenix then defaults it to the open
        # kernel modules, VRAM kept across suspend, and video decoding):
        # nixos.hardware.nixosModules.common-gpu-nvidia-nonprime
        # Or on a laptop, alongside its integrated GPU (PRIME offload; set
        # its bus IDs below):
        # nixos.hardware.nixosModules.common-gpu-nvidia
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
            # A larger boot menu font, for a high-DPI display (everything
            # after it is sized to each display's density by itself):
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
              # Apps' window widths, by app-id (`niri msg windows` shows
              # them): the width each opens at, and whether it reopens at its
              # last (just after opening, so it visibly resizes). Each home's
              # own (smudgenix.desktop.windows, in its flake) go over these:
              # windows = {
              #   firefox = { width = 0.66667; remember = true; };
              #   "md.obsidian.Obsidian".remember = true;
              # };
              # rememberWidths = true; # every app, but those that say otherwise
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
            # All DNS through a NextDNS (subscription) profile, abcdef for
            # abcdef.dns.nextdns.io:
            # nextdns.profile = "abcdef";
          };

          # Host-specific overrides & additions go here.

          # NVIDIA laptops: the GPUs' bus IDs (`lspci -D | grep -E 'VGA|3D'`,
          # written as "PCI:<bus>:<device>:<function>", in decimal):
          # hardware.nvidia.prime = { intelBusId = "PCI:0:2:0"; nvidiaBusId = "PCI:1:0:0"; };
          # NVIDIA's driver branch (default "stable"; or e.g. "beta", or
          # "legacy_580" for GTX 9xx and 10xx cards):
          # hardware.nvidia.branch = "beta";
          # Each output gets a pixel-exact scale for its density (and, with
          # gaming, variable refresh rate for games, where it's supported),
          # unless it has its own block (`niri msg outputs` lists them):
          # smudgenix.desktop.niri.extraConfig = ''
          #   output "eDP-1" { scale 2; variable-refresh-rate on-demand=true; }
          # '';
          # (Or none at all: smudgenix.desktop.niri.autoScale = false;)
        })
      ];
    };
    nixosConfigurations.default = self.nixosConfigurations.${hostname};
  };
}
