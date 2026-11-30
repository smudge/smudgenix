# niri, a scrollable-tiling Wayland compositor. Its config is generated here
# (and validated at build time) and read from /etc/niri/config.kdl, then
# from each user's ~/.config/niri/smudgenix.kdl: the overrides their home
# flake writes (see ../../nix/modules/desktop.nix), if any.
{ config, lib, pkgs, ... }:

let
  inherit (config.smudgenix) apps desktop;
  cfg = desktop.niri;
  theme = import ../../theme pkgs;
  filePickerId = "smudgenix.filepicker";

  kdl = import ./niri-kdl.nix { inherit lib; };

  configFile = pkgs.writeText "niri-config.kdl" ''
    input {
        ${kdl.nested (kdl.keyboard desktop.keyRepeat)}
        ${kdl.nested (kdl.touchpad { tap = desktop.touchpad.tapToClick; })}
    }

    // niri's default theme ("default") isn't installed, so without this it
    // falls back to its built-in cursor, drawn unscaled (oversized on
    // regular-DPI displays). Sizes are logical, so hiDPI outputs scale it.
    cursor {
        xcursor-theme "Adwaita"
        xcursor-size 24
    }

    layout {
        gaps ${toString kdl.gaps}
        center-focused-column "never"
        preset-column-widths {
            ${lib.concatMapStringsSep "\n        " (p: "proportion ${builtins.toJSON p}") kdl.presetWidths}
        }
        default-column-width { proportion 0.5; }
        focus-ring {
            width 2
            active-color "${theme.accent}"
            inactive-color "${theme.colors.base02}"
        }
        border {
            off
        }
        shadow {
            on
            softness 30
            spread 5
            offset x=0 y=5
            color "#0007"
        }
    }

    overview {
        backdrop-color "${theme.colors.base00}"
    }

    // Let niri draw window decorations, rather than each app.
    prefer-no-csd

    hotkey-overlay {
        skip-at-startup
    }

    screenshot-path "~/Pictures/Screenshots/Screenshot from %Y-%m-%d %H-%M-%S.png"

    window-rule {
        geometry-corner-radius 8
        clip-to-geometry true
    }

    window-rule {
        match app-id=r#"firefox$"# title="^Picture-in-Picture$"
        open-floating true
    }

    // A session smx ai opens (its TUI and a shell, side by side): full width.
    window-rule {
        match app-id=r#"^smudgenix\.agent$"#
        open-maximized true
    }

    window-rule {
        match app-id=r#"^${lib.escapeRegex filePickerId}$"#
        match app-id=r#"^dev\.noctalia\.luciole-chooser$"#
        open-floating true
        default-column-width { proportion 0.6; }
        default-window-height { proportion 0.7; }
    }

    // Apps' opening widths (`smudgenix.desktop.windows`: ./window-widths.nix).
    ${kdl.windowRules desktop.windows}

    ${lib.optionalString config.smudgenix.gaming ''
      // Games ask for variable refresh rate, which applies on outputs that
      // turn it on (on demand: those that support it, with autoScale; or
      // per host, `output "DP-1" { variable-refresh-rate on-demand=true; }`).
      window-rule {
          match app-id=r#"^steam_app_"#
          match app-id=r#"^gamescope$"#
          variable-refresh-rate true
      }
    ''}
    ${kdl.binds (lib.filterAttrs (_: v: v != null) desktop.binds)}
    ${cfg.extraConfig}

    include optional=true "${kdl.homeFile}"
    ${lib.optionalString cfg.autoScale ''
      // Outputs' scales (niri uses the first block for each output, so any
      // above take their place).
      include optional=true "${kdl.scalesFile}"
    ''}
  '';

  validatedConfig = pkgs.runCommand "niri-config.kdl" { } ''
    ${lib.getExe config.programs.niri.package} validate -c ${configFile}
    cp ${configFile} $out
  '';
in
{
  options.smudgenix.desktop.niri = {
    enable = lib.mkEnableOption "the desktop: niri (scrollable tiling), with the Noctalia shell" // { default = true; };
    extraConfig = lib.mkOption {
      type = lib.types.lines;
      default = "";
      description = ''
        Extra niri config (KDL), appended to the generated config. Sections
        smudgenix already sets (e.g. `layout`) can't be repeated here.
      '';
    };
  };

  config = lib.mkMerge [ (lib.mkIf cfg.enable {
    programs.niri = {
      enable = true;
      # (With `apps.filePicker = "gtk"`) use the GTK file chooser, rather
      # than pulling in Nautilus.
      useNautilus = false;
    };

    environment.etc."niri/config.kdl".source = validatedConfig;
    environment.sessionVariables.NIRI_CONFIG = "/etc/niri/config.kdl";

    environment.systemPackages = with pkgs; [
      xwayland-satellite # X11 apps (niri starts it on demand)
      brightnessctl
      playerctl
      bluetui # bluetooth & audio, in the terminal
      wiremix
    ];

  })

  (lib.mkIf (cfg.enable && apps.filePicker != "gtk") {
    # GTK apps & Firefox only ask the portal for files (so not GTK's own
    # dialog) when GTK_USE_PORTAL is set, so set it for niri sessions
    # (niri-session passes the login shell's environment on).
    environment.extraInit = ''
      if [ "''${XDG_CURRENT_DESKTOP:-}" = niri ]; then export GTK_USE_PORTAL=1; fi
    '';
  })

  (lib.mkIf (cfg.enable && apps.filePicker == "luciole") {
    # Choose files with Luciole (./luciole.nix), as the file manager is.
    xdg.portal.extraPortals = [ (pkgs.callPackage ./luciole.nix { }) ];
    xdg.portal.config.niri."org.freedesktop.impl.portal.FileChooser" = lib.mkForce "luciole";
  })

  (lib.mkIf (cfg.enable && apps.filePicker == "yazi") {
    # Choose files with yazi, in a (floating) terminal.
    xdg.portal.extraPortals = [ pkgs.xdg-desktop-portal-termfilechooser ];
    xdg.portal.config.niri."org.freedesktop.impl.portal.FileChooser" = lib.mkForce "termfilechooser";
    systemd.user.services.xdg-desktop-portal-termfilechooser = {
      path = [ pkgs.yazi pkgs.xdg-terminal-exec apps.terminal ];
      environment.TERMCMD =
        if lib.getName apps.terminal == "alacritty"
        then "${lib.getExe apps.terminal} --class ${filePickerId} -e"
        else "xdg-terminal-exec --app-id=${filePickerId}";
    };
  }) ];
}
