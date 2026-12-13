{ config, lib, pkgs, ... }:

{
  options.smudgenix.gaming = lib.mkEnableOption "Steam (and controller support)";

  # Firewall openings for Remote Play or dedicated servers are left to
  # per-host config.
  config = lib.mkIf config.smudgenix.gaming {
    programs.steam = {
      enable = true;
      # GE-Proton (more fixes and codecs than Valve's), to pick per game in
      # its Compatibility settings.
      extraCompatPackages = lib.mkDefault [ pkgs.proton-ge-bin ];
      # Steam Input (controller layouts) in X11 games on a Wayland desktop.
      extest.enable = lib.mkDefault true;
      protontricks.enable = lib.mkDefault true;
    };
    hardware.steam-hardware.enable = true;
    # Xbox controllers, wired or via Microsoft's USB wireless adapter.
    hardware.xone.enable = lib.mkDefault true;

    # `gamemoderun %command%` (in a game's launch options): higher priority
    # and the performance CPU governor while it runs.
    programs.gamemode.enable = lib.mkDefault true;
    # `gamescope -- %command%`: a game in its own compositor, for upscaling,
    # frame limits and resolutions the desktop doesn't use. (Not
    # capSysNice: Steam's sandbox won't start a binary with capabilities.)
    # (Not mkDefault, which programs.steam already sets it to.)
    programs.gamescope.enable = true;

    # Windows' sync primitives, in the kernel, for Proton's (and Wine's)
    # games: smoother frame pacing in some. Wine opens it read-only.
    boot.kernelModules = [ "ntsync" ];
    services.udev.extraRules = ''
      KERNEL=="ntsync", MODE="0644"
    '';

    # `mangohud %command%`: frame rate, frame times and temperatures, in game.
    environment.systemPackages = [ pkgs.mangohud ];
  };
}
