{ config, pkgs, lib, ... }:

let
  cfg = config.smudgenix.ai;
in
{
  imports = [ ../../ai/opencode-options.nix ];

  options.smudgenix.ai.codex.enable = lib.mkEnableOption ''
    OpenAI's Codex CLI (`codex`). It runs with its own sandbox, not
    smudgenix's (which is OpenCode's), and keeps its state in ~/.codex'';

  config = lib.mkIf cfg.enable {
    home.packages = with pkgs; [
      claude-code
      # (Using the OS's server, where it has one; see ../../ai/opencode.sh.
      # Otherwise its own, with smudgenix.ai.plugins.)
      (import ../../ai/opencode.nix {
        inherit pkgs;
        config = import ../../ai/opencode-config.nix { inherit pkgs; inherit (cfg) plugins; };
      })
    ] ++ lib.optional cfg.codex.enable codex;

    # Claude Code's personal (uncommitted) project settings. (The rest of
    # .claude/, and Codex's .codex/, are a project's shared config.)
    programs.git.ignores = [ ".claude/settings.local.json" ];
  };
}
