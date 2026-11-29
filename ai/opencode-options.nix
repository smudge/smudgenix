# smudgenix's OpenCode plugins (./opencode-plugins), each enabled, with its
# options over its defaults (see its README.md): shared by the OS and homes,
# whose `opencode` runs its servers with them (see ./opencode-config.nix).
{ lib, ... }:

let
  plugin = name: description: {
    enable = lib.mkEnableOption description // { default = true; };
    options = lib.mkOption {
      type = lib.types.attrsOf lib.types.anything;
      default = { };
      example = { debug = true; };
      description = ''
        The ${name} plugin's options, over its own defaults (see
        ai/opencode-plugins/${name}/README.md).
      '';
    };
  };
in
{
  options.smudgenix.ai.plugins = {
    idle-compact = plugin "idle-compact" "compacting sessions while you're away from them";
    compaction-router = plugin "compaction-router" "choosing the model that writes each compaction's summary, by rule";
  };

  # (A missing file disables it.)
  config.smudgenix.ai.plugins.compaction-router.options.artificialAnalysisKey =
    lib.mkDefault "{file:~/.config/opencode/secrets/artificial-analysis-key}";
}
