# OpenCode's config from smudgenix (its OPENCODE_CONFIG, over each user's
# own): the plugins in ./opencode-plugins that smudgenix.ai.plugins enables
# (see ./opencode-options.nix), then `extra` (the OS's smudgenix plugin).
# Shared by the OS and homes.
{ pkgs, plugins, extra ? [ ] }:

let
  inherit (pkgs) lib;
  # One store path, so the plugins' shared ./lib comes with them.
  dir = ./opencode-plugins;
in
pkgs.writeText "opencode.json" (builtins.toJSON {
  plugins =
    lib.mapAttrsToList (name: p: { package = "${dir}/${name}"; inherit (p) options; })
      (lib.filterAttrs (_: p: p.enable) plugins)
    ++ map (p: p // { package = "${dir}/${p.package}"; }) extra;
})
