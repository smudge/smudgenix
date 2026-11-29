{ lib, pkgs, ... }:

let
  # The default browser (the OS's, via xdg-open), started in the background:
  # tools that open a page (like `gh auth login`) wait for $BROWSER to
  # exit, which a browser that wasn't already running only does once it's
  # closed.
  openInBackground = pkgs.writeShellScript "browser" ''
    ${pkgs.util-linux}/bin/setsid -f ${pkgs.xdg-utils}/bin/xdg-open "$@" >/dev/null 2>&1
  '';
in
{
  # (EDITOR and the vi/vim aliases come from nixvim.)
  home.sessionVariables.BROWSER = lib.mkDefault
    (if pkgs.stdenv.hostPlatform.isLinux then "${openInBackground}" else "firefox");

  programs.bash = {
    enable = true;
    enableCompletion = true;
    shellAliases = {
      ls = "eza";
      la = "eza -lagh --git";
      lt = "eza -T --git-ignore";
      cat = "bat --paging=never --style=plain";
      du = "ncdu --color dark -rr -x --exclude .git --exclude node_modules";
    };
    # `gap <pattern>`: stage only the changed hunks that match a pattern.
    initExtra = ''
      gap() {
        git diff -U1 | ${pkgs.patchutils}/bin/grepdiff "$1" --output-matching=hunk | git apply --cached
      }
    '';
    # (Terminals start in tmux; see ./tmux.nix.)
  };
}
