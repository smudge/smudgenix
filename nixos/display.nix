{ config, lib, pkgs, ... }:

let
  theme = import ../theme pkgs;
  inherit (theme.fonts) mono;
  size = if config.smudgenix.hiDPI then 32 else 16;

  # Converted here once (it warns about every ligature), not by each install.
  grubFont = pkgs.runCommand "${lib.toLower mono.name}-${toString size}.pf2" { } ''
    ${pkgs.grub2}/bin/grub-mkfont -s ${toString size} -o $out \
      ${mono.package}/share/fonts/opentype/${mono.name}-Regular.otf 2>/dev/null
  '';

  consoleFont = pkgs.writeShellApplication {
    name = "smudgenix-console-font";
    runtimeInputs = [ pkgs.jq pkgs.kbd (pkgs.callPackage ./desktop/drm-outputs.nix { }) ];
    text = ''
      fonts=${pkgs.terminus_font}/share/consolefonts
      scales=${./desktop/output-scales.jq}
    '' + builtins.readFile ./console-font.sh;
  };
in
{
  # Wayland compositors scale apps themselves (see ./desktop/output-scales.nix),
  # and text consoles are sized to their displays (below), so this only
  # covers the boot menu, which the firmware draws before any of them.
  options.smudgenix.hiDPI = lib.mkEnableOption "a larger boot menu font, for a high-DPI primary display";

  config = {
    hardware.graphics.enable = true;

    # The boot menu, in smudge's monospace font: at the display's own
    # resolution (firmware offers few others), so twice as large on hiDPI.
    boot.loader.grub.font = lib.mkDefault "${grubFont}";

    # Text consoles' fonts, for their displays' density, as each login
    # prompt starts (./console-font.sh). A host's `console.font` is used
    # instead.
    systemd.services."getty@".serviceConfig.ExecStartPre =
      lib.mkIf (config.console.font == null) [ "-${lib.getExe consoleFont} %I" ];
  };
}
