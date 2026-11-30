# Pieces of niri's config (KDL), shared by the OS's config (./niri.nix) and
# each home's overrides (../../nix/modules/desktop.nix).
{ lib }:

let
  kdlValue = v:
    if lib.isBool v then lib.boolToString v
    else if lib.isInt v then toString v
    else builtins.toJSON v;
  lines = lib.concatStringsSep "\n";
in
rec {
  # A bind: a niri action string, or an attrset of { action; <bind options> }
  # (e.g. repeat = false).
  bindType = lib.types.either lib.types.str (lib.types.attrsOf (lib.types.oneOf [
    lib.types.str lib.types.bool lib.types.int
  ]));

  bind = key: value: let
    b = if lib.isString value then { action = value; } else value;
    opts = lib.mapAttrsToList (k: v: " ${k}=${kdlValue v}") (removeAttrs b [ "action" ]);
  in "    ${key}${lib.concatStrings opts} { ${b.action}; }";

  binds = attrs: lines ([ "binds {" ] ++ lib.mapAttrsToList bind attrs ++ [ "}" ]);

  keyboard = { delay ? null, rate ? null }: lines ([ "keyboard {" ]
    ++ lib.optional (delay != null) "    repeat-delay ${toString delay}"
    ++ lib.optional (rate != null) "    repeat-rate ${toString rate}"
    ++ [ "}" ]);

  # (niri doesn't merge touchpad sections across files, so this is always
  # the whole of it.)
  touchpad = { tap }: lines ([
      "touchpad {"
      "    // Click by pressing down (and tapping, with `touchpad.tapToClick`)."
    ]
    ++ lib.optional tap "    tap"
    ++ [
      "    natural-scroll"
      "    // Two-finger click to right-click, rather than the bottom-right"
      "    // corner (as GNOME does). Touchpads with buttons keep them."
      "    click-method \"clickfinger\""
      "}"
    ]);

  # The layout's gaps and preset column widths (./niri.nix's), which
  # ./window-widths.jq works columns' proportions out with.
  gaps = 12;
  presetWidths = [ 0.33333 0.5 0.66667 ];

  # An app's windows' settings (`smudgenix.desktop.windows.<app-id>`).
  windowType = lib.types.submodule {
    options = {
      width = lib.mkOption {
        type = lib.types.nullOr (lib.types.numbers.between 0 1);
        default = null;
        example = 0.66667;
        description = ''
          The width its windows open at, as a proportion of the screen (unset:
          the layout's default, 0.5). With `remember`, only until it has a
          last width.
        '';
      };
      remember = lib.mkOption {
        type = lib.types.nullOr lib.types.bool;
        default = null;
        description = ''
          Whether its windows open at the width its windows last had (just
          after they open: niri sets it, so they visibly resize). Unset:
          `smudgenix.desktop.rememberWidths`.
        '';
      };
    };
  };

  # Their opening widths, as window rules (exact app-ids).
  windowRules = windows: lines (lib.mapAttrsToList (app: w: lines [
      "window-rule {"
      "    match app-id=r#\"^${lib.escapeRegex app}$\"#"
      "    default-column-width { proportion ${if lib.isInt w.width then "${toString w.width}.0" else builtins.toJSON w.width}; }"
      "}"
    ]) (lib.filterAttrs (_: w: w.width != null) windows));

  # And which remember, for ./window-widths.sh: {default, remember: {<app-id>: bool}}.
  windowsJSON = { default, windows }: builtins.toJSON {
    inherit default;
    remember = lib.mapAttrs (_: w: w.remember) (lib.filterAttrs (_: w: w.remember != null) windows);
  };
  windowsFile = "smudgenix/windows.json"; # (in /etc, and each home's ~/.config)

  # A section, indented to sit inside another (interpolated after 4 spaces).
  nested = s: lib.concatStringsSep "\n    " (lib.splitString "\n" s);

  # Where each user's home flake writes its overrides (read last, so they
  # win).
  homeFile = "~/.config/niri/smudgenix.kdl";

  # Where each session keeps its outputs' scales (./output-scales.nix):
  # read after that, so any output's own block is used in its place.
  scalesFile = "~/.local/state/smudgenix/niri-outputs.kdl";
}
