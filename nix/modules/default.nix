{ config, lib, ... }:

{
  imports = [
    ./cli.nix
    ./git.nix
    ./shell.nix
    ./tmux.nix
    ./nvim.nix
    ./ai.nix
    ./apps.nix
    ./desktop.nix
    ./noctalia.nix
    ./theme.nix
  ];

  options.smudgenix = {
    ai.enable = lib.mkEnableOption "AI coding tools" // { default = true; };
    apps.enable = lib.mkEnableOption "GUI applications" // { default = true; };

    # Gone: toolchains are per project now (smudgenix.devshells). Still
    # accepted, with a warning, so a home that sets it keeps updating.
    dev.enable = lib.mkOption {
      type = lib.types.nullOr lib.types.bool;
      default = null;
      visible = false;
      description = "Removed; use `smx env` / `smx shell` instead.";
    };
  };

  config = {
    programs.home-manager.enable = true;
    warnings = lib.optional (config.smudgenix.dev.enable != null) ''
      smudgenix.dev.enable is gone, and nodejs, yarn and rustup are no longer
      installed for your whole home. Use per-project shells instead
      (`smx env rust`, `smx env nodejs yarn`) or `smx shell <pkg>`, and remove
      dev.enable from your flake.nix or smudgenix.toml (`smx config unset dev.enable`).'';
  };
}
