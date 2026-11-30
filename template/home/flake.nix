# Per-home home-manager flake.
#
# This file lives (uncommitted) at ~/.config/home-manager/flake.nix and holds
# everything specific to this machine/home. Create it with:
#
#   cd ~/.config/home-manager && nix flake init -t github:smudge/smudgenix#home
#
# then fill in the @placeholders@. Apply with:
#
#   smx config apply
#
# Pull in upstream changes (regenerating flake.lock from scratch) with:
#
#   smx update

{
  description = "Per-home home-manager config";

  inputs = {
    smudgenix.url = "github:smudge/smudgenix";

    # On a smudgenix NixOS host, replace `smudgenix.url` with these to follow
    # the system's smudgenix (and its nixpkgs) from /etc/nixos/flake.lock, so
    # home and system update in lockstep:
    # system.url = "path:/etc/nixos";
    # smudgenix.follows = "system/nixos";
  };

  outputs = { smudgenix, ... }: {
    homeConfigurations."@username@" = smudgenix.lib.mkHome {
      username = "@username@";
      system = "@system@";
      # Settings from `smx config set` (if any; they win over this file's).
      settings = ./smudgenix.toml;
      # home-manager release this home was first set up with. Never change it
      # after setup:
      stateVersion = "@stateVersion@";
      modules = [
        ({ config, pkgs, lib, ... }: {
          # Required: your git identity.
          smudgenix.git = {
            name = "@gitName@";
            email = "@gitEmail@";
          };

          # Home-specific overrides & additions go here, e.g.:
          # smudgenix.ai.enable = false;
          # home.packages = [ pkgs.hello ];
          # programs.git.settings.pull.rebase = false;
          # programs.git.settings.alias.co = "checkout";
          # programs.git.ignores = [ ".idea/" ];
          # Your own tools for per-project dev shells (`smx env gtk-app`):
          # smudgenix.devshells.tools.gtk-app.includes = [ "rust" "glib" ];
          # Your own desktop settings, over the OS's (niri sessions):
          # smudgenix.desktop.touchpad.tapToClick = true;
          # smudgenix.desktop.keyRepeat = { delay = 250; rate = 30; };
          # smudgenix.desktop.binds."Mod+T" = ''spawn "alacritty"'';
          # Apps' window widths, by app-id (`niri msg windows` shows open
          # windows'), as proportions of the screen. `width` is the width it
          # opens at; `remember` reopens it at the width its windows last had
          # (just after it opens, so it visibly resizes), with `width` for its
          # first time:
          # smudgenix.desktop.windows = {
          #   firefox = { width = 0.66667; remember = true; };
          #   "md.obsidian.Obsidian".remember = true;
          #   "org.gnome.Calculator".width = 0.33333;
          #   Alacritty.remember = false; # (even with rememberWidths)
          # };
          # Or have every app remember, but those that say otherwise:
          # smudgenix.desktop.rememberWidths = true;
          # And tweaks made in Noctalia's Settings:
          # smudgenix.desktop.noctalia.settings.bar.default.position = "bottom";
        })
      ];
    };
  };
}
