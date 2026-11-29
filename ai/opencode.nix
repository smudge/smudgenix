# opencode, wrapped to use the OS's `opencode` user service, if any (see
# ./opencode.sh), and otherwise to run its servers with smudgenix's config
# (`config`, from ./opencode-config.nix: its plugins). Shared by the OS and
# homes, so either one on PATH behaves the same.
{ pkgs, config }:

let
  inherit (pkgs) opencode;
in
(pkgs.writeShellApplication {
  name = "opencode";
  text = ''
    opencode=${pkgs.lib.getExe opencode}
    config=${config}
  '' + builtins.readFile ./opencode.sh;
}).overrideAttrs (old: {
  passthru = (old.passthru or { }) // { unwrapped = opencode; inherit config; };
  meta = (old.meta or { }) // { inherit (opencode.meta) description; mainProgram = "opencode"; };
})
