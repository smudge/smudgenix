# The default desktop apps (`smudgenix.apps.*`): installed, opened by their
# keybinds, and set as the default for their file types. Terminal apps (like
# yazi) open in the terminal, via xdg-terminal-exec.
{ config, lib, pkgs, ... }:

let
  cfg = config.smudgenix.apps;

  # Each app's desktop entry, e.g. "firefox.desktop". (Checked at build time.)
  desktopEntry = pkg: cfg.desktopEntries.${lib.getName pkg} or "${lib.getName pkg}.desktop";

  defaultsFor = pkg: types: lib.genAttrs types (_: lib.mkDefault (desktopEntry pkg));

  checkEntries = pkgs.runCommand "smudgenix-app-desktop-entries" { } (lib.concatMapStrings (pkg: ''
    if [ ! -e ${pkg}/share/applications/${desktopEntry pkg} ]; then
      echo "smudgenix: ${lib.getName pkg} has no ${desktopEntry pkg}; set smudgenix.apps.desktopEntries.${lib.getName pkg} to one of:" >&2
      ls ${pkg}/share/applications >&2 || true
      exit 1
    fi
  '') (lib.unique (builtins.attrValues apps)) + "touch $out");

  apps = { inherit (cfg) browser terminal fileManager imageViewer pdfViewer; };

  # (Not in nixpkgs yet: ./luciole.nix.)
  luciole = pkgs.callPackage ./luciole.nix { };

  # How terminals whose desktop entry doesn't say so take an app-id, so
  # `xdg-terminal-exec --app-id=…` sets one (niri's window rules match on it:
  # the file picker's, and smx ai's sessions'). Added to a copy of the entry,
  # which takes the original's place.
  appIdArgs = { alacritty = "--class="; foot = "--app-id="; };
  terminalEntry = desktopEntry cfg.terminal;
  terminalWithAppId = lib.hiPrio (pkgs.runCommand "${lib.getName cfg.terminal}-desktop-entry" { } ''
    entry=${cfg.terminal}/share/applications/${terminalEntry}
    mkdir -p $out/share/applications
    if grep -q '^X-TerminalArgAppId=' "$entry"; then
      cp "$entry" $out/share/applications/
    else
      sed '/^\[Desktop Entry\]$/a X-TerminalArgAppId=${appIdArgs.${lib.getName cfg.terminal}}' \
        "$entry" > $out/share/applications/${terminalEntry}
    fi
  '');
in
{
  options.smudgenix.apps = {
    browser = lib.mkPackageOption pkgs "firefox" { };
    terminal = lib.mkPackageOption pkgs "alacritty" { };
    fileManager = lib.mkOption {
      type = lib.types.package;
      default = luciole;
      defaultText = lib.literalMD "Luciole (Noctalia's file manager)";
      description = "The file manager.";
    };
    imageViewer = lib.mkPackageOption pkgs "imv" { };
    pdfViewer = lib.mkOption {
      type = lib.types.package;
      default = cfg.browser;
      defaultText = lib.literalExpression "config.smudgenix.apps.browser";
      description = "The PDF viewer (by default, the browser).";
    };

    filePicker = lib.mkOption {
      type = lib.types.enum [ "luciole" "yazi" "gtk" ];
      default = "luciole";
      description = ''
        The file chooser apps use in tiling sessions (via the desktop portal):
        Luciole's, yazi in a terminal, or GTK's dialog.
      '';
    };

    desktopEntries = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      default = { };
      example = { kitty = "kitty.desktop"; };
      description = ''
        Desktop entries of apps (by package name) whose entry isn't
        `<name>.desktop`, for any app smudgenix doesn't already know.
      '';
    };

    entries = lib.mkOption {
      type = lib.types.attrsOf lib.types.str;
      internal = true;
      readOnly = true;
      description = "Each app's desktop entry file (e.g. for `gio launch`).";
    };
  };

  config = lib.mkIf config.smudgenix.desktop.niri.enable {
    smudgenix.apps.entries = lib.mapAttrs (_: pkg: "${pkg}/share/applications/${desktopEntry pkg}") apps;

    smudgenix.apps.desktopEntries = lib.mapAttrs (_: lib.mkDefault) {
      alacritty = "Alacritty.desktop";
      luciole = "dev.noctalia.luciole.desktop";
      eog = "org.gnome.eog.desktop";
      ghostty = "com.mitchellh.ghostty.desktop";
      loupe = "org.gnome.Loupe.desktop";
      nautilus = "org.gnome.Nautilus.desktop";
      papers = "org.gnome.Papers.desktop";
    };

    environment.systemPackages = lib.unique (builtins.attrValues apps)
      ++ lib.optional (appIdArgs ? ${lib.getName cfg.terminal}) terminalWithAppId;
    system.checks = [ checkEntries ];

    # Luciole in the smudge palette, as the bar's: Noctalia writes its
    # ~/.config/luciole/colors.toml, as it renders the theme.
    smudgenix.desktop.noctalia.settings.theme.templates = lib.mkIf
      (lib.getName cfg.fileManager == "luciole" || cfg.filePicker == "luciole")
      (lib.mapAttrs (_: lib.mkDefault) {
        enable_builtin_templates = true;
        builtin_ids = [ "luciole" ];
      });

    # Default apps by file type. (Hosts can override any one of them.)
    xdg.mime.defaultApplications =
      defaultsFor cfg.browser [
        "text/html"
        "application/xhtml+xml"
        "x-scheme-handler/http"
        "x-scheme-handler/https"
      ]
      // defaultsFor cfg.pdfViewer [ "application/pdf" ]
      // defaultsFor cfg.fileManager [ "inode/directory" ]
      // defaultsFor cfg.imageViewer [
        "image/png"
        "image/jpeg"
        "image/gif"
        "image/webp"
        "image/avif"
        "image/heif"
        "image/jxl"
        "image/bmp"
        "image/tiff"
        "image/svg+xml"
      ];

    # Open terminal apps (e.g. from file managers, or the launcher) in the
    # chosen terminal.
    xdg.terminal-exec = {
      enable = true;
      settings.default = [ (desktopEntry cfg.terminal) ];
    };
    environment.sessionVariables.TERMINAL = lib.getExe cfg.terminal;
  };
}
