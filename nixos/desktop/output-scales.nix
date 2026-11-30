# Outputs' scales, worked out from each one's size and resolution: niri's
# own aim (a density), at the closest scale that's pixel-exact for it
# (./output-scales.jq), rather than the closest quarter. Kept up to date by
# each session's user service (./output-scales.sh), in a file niri's config
# includes last, so any output's own block (`desktop.niri.extraConfig`, or a
# home's) is used in its place.
#
# And the login screen's, the same way, from sysfs each time it starts
# (./greeter-session.sh), unless its own settings give a scale.
{ config, lib, pkgs, ... }:

let
  inherit (config.smudgenix) desktop;
  kdl = import ./niri-kdl.nix { inherit lib; };

  outputScales = pkgs.writeShellApplication {
    name = "smudgenix-output-scales";
    runtimeInputs = [ pkgs.jq pkgs.systemd config.programs.niri.package ];
    text = ''
      file="$HOME"/${lib.escapeShellArg (lib.removePrefix "~/" kdl.scalesFile)}
      vrr=${lib.boolToString config.smudgenix.gaming}
      scales=${./output-scales.jq}
    '' + builtins.readFile ./output-scales.sh;
  };

  greeter = config.services.displayManager.noctalia-greeter;
  toml = pkgs.formats.toml { };
  # Its own [output] settings (all plain values), kept: the scales go last
  # in the same table.
  own = greeter.settings.output or { };
  greeterScales = desktop.niri.autoScale && greeter.enable && !(own ? scale || own ? scales);

  greeterOutputs = pkgs.writeShellApplication {
    name = "smudgenix-greeter-outputs";
    runtimeInputs = [ pkgs.jq pkgs.coreutils ];
    text = ''
      mode_width=${toString (own.width or "")}
      mode_height=${toString (own.height or "")}
    '' + builtins.readFile ./greeter-outputs.sh;
  };

  greeterSession = pkgs.writeShellApplication {
    name = "smudgenix-greeter-session";
    runtimeInputs = [ pkgs.jq pkgs.coreutils pkgs.gnugrep greeterOutputs ];
    text = ''
      base=${toml.generate "greeter.toml" (removeAttrs greeter.settings [ "output" ])}
      own=${toml.generate "greeter-output.toml" own}
      scales=${./output-scales.jq}
      session=${lib.getExe' greeter.package "noctalia-greeter-session"}
    '' + builtins.readFile ./greeter-session.sh;
  };
in
{
  options.smudgenix.desktop.niri.autoScale = lib.mkEnableOption ''
    scaling each output to its density, at a pixel-exact scale (e.g. 1.875
    on a 2880x1920 13.5" panel, where niri would pick 2). An output's own
    block in niri's config (with or without a scale) takes its place. With
    `smudgenix.gaming`, outputs that support variable refresh rate also
    turn it on for games. The login screen's scales are worked out the same
    way, unless its settings
    (`services.displayManager.noctalia-greeter.settings.output`) give
    `scale` or `scales`''
  // { default = desktop.niri.enable; defaultText = lib.literalExpression "config.smudgenix.desktop.niri.enable"; };

  config = lib.mkMerge [
    (lib.mkIf desktop.niri.autoScale {
      systemd.user.services.smudgenix-output-scales = {
        description = "Outputs' scales, for niri";
        partOf = [ "niri.service" ];
        after = [ "niri.service" ];
        wantedBy = [ "niri.service" ];
        serviceConfig = {
          ExecStart = lib.getExe outputScales;
          Restart = "always";
          RestartSec = 5;
        };
      };
    })

    (lib.mkIf greeterScales {
      smudgenix.desktop.noctalia.greeterSession = lib.getExe greeterSession;
    })
  ];
}
