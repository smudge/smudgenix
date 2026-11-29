{ config, pkgs, lib, ... }:

let
  cfg = config.smudgenix.ai;
in
{
  imports = [ ../../ai/opencode-options.nix ];

  config = lib.mkIf cfg.enable {
    home.packages = with pkgs; [
      claude-code
      # (Using the OS's server, where it has one; see ../../ai/opencode.sh.
      # Otherwise its own, with smudgenix.ai.plugins.)
      (import ../../ai/opencode.nix {
        inherit pkgs;
        config = import ../../ai/opencode-config.nix { inherit pkgs; inherit (cfg) plugins; };
      })
    ];

    # Claude Code's personal (uncommitted) project settings.
    programs.git.ignores = [ ".claude/settings.local.json" ];
  };
}
