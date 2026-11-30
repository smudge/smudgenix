# Apps' windows' widths, by app-id (`smudgenix.desktop.windows`): the width
# each opens at (a niri window rule, in ./niri.nix), and whether it reopens
# at the width its windows last had (`remember`, or `rememberWidths` for
# every app). niri can't remember on its own, so each session's user service
# (./window-widths.sh) follows its windows' widths, and sets a new window's
# just after it opens. A home's own (../../nix/modules/desktop.nix) go over
# these.
#
#   smudgenix.desktop.windows = {
#     firefox = { width = 0.66667; remember = true; };
#     "md.obsidian.Obsidian".remember = true;
#     "org.gnome.Calculator".width = 0.33333;
#   };
#
# (`niri msg windows` shows open windows' app-ids.)
{ config, lib, pkgs, ... }:

let
  inherit (config.smudgenix) desktop;
  kdl = import ./niri-kdl.nix { inherit lib; };

  windowWidths = pkgs.writeShellApplication {
    name = "smudgenix-window-widths";
    runtimeInputs = [ pkgs.jq pkgs.coreutils config.programs.niri.package ];
    text = ''
      os=/etc/${kdl.windowsFile}
      home="$HOME"/.config/${kdl.windowsFile}
      saved_file="$HOME"/.local/state/smudgenix/window-widths.json
      gaps=${toString kdl.gaps}
      presets=${lib.escapeShellArg (builtins.toJSON kdl.presetWidths)}
      widths=${./window-widths.jq}
    '' + builtins.readFile ./window-widths.sh;
  };
in
{
  options.smudgenix.desktop = {
    windows = lib.mkOption {
      type = lib.types.attrsOf kdl.windowType;
      default = { };
      example = lib.literalExpression ''
        {
          firefox = { width = 0.66667; remember = true; };
          "md.obsidian.Obsidian".remember = true;
        }
      '';
      description = ''
        Apps' windows' widths, by app-id (exactly; `niri msg windows` shows
        open windows'): the width each opens at, and whether it reopens at
        its last.
      '';
    };
    rememberWidths = lib.mkOption {
      type = lib.types.bool;
      default = false;
      description = ''
        Whether every app's windows reopen at the width its windows last had,
        unless its `smudgenix.desktop.windows.<app-id>.remember` says
        otherwise. (Just after they open: niri sets it, so they visibly
        resize.)
      '';
    };
  };

  config = lib.mkIf desktop.niri.enable {
    environment.etc.${kdl.windowsFile}.text =
      kdl.windowsJSON { default = desktop.rememberWidths; inherit (desktop) windows; };

    # (It exits if no app remembers, the OS's or the home's: a home's
    # restarts it when its own change. The OS's apply from the next login.)
    systemd.user.services.smudgenix-window-widths = {
      description = "Apps' windows' last widths, for niri";
      partOf = [ "niri.service" ];
      after = [ "niri.service" ];
      wantedBy = [ "niri.service" ];
      serviceConfig = {
        ExecStart = lib.getExe windowWidths;
        Restart = "on-failure";
        RestartSec = 5;
      };
    };
  };
}
