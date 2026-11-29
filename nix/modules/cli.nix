{ pkgs, lib, ... }:

{
  home.packages = with pkgs; [
    jq
    bat
    eza
    fzf
    fd
    ncdu
    ripgrep
  ]
  ++ lib.optionals pkgs.stdenv.hostPlatform.isLinux [
    wl-clipboard
  ];

  # gh, which also signs git in to GitHub (over HTTPS) with its login, so
  # git never asks for a password there. Log in with `gh auth login`.
  programs.gh.enable = true;

  programs.autojump.enable = true;
  programs.autojump.enableBashIntegration = true;
}
