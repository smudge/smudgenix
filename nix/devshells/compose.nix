# Shells composed from tools (./tools.nix, plus the home's own) and nixpkgs
# packages.
#
# `tree.a.b.c` is the shell with tools a, b and c. Every shell has every
# tool (and package) as a child, so any combination is reachable as an
# attribute path, e.g. `compose.ruby-3_1_5.postgres.yt-dlp`, without listing
# combinations in advance.
#
# pkgsets: the package sets a shell can be built from, by name. Each shell
# uses exactly one, so its compilers and libraries agree (old Rubies need
# their own glibc). `nixpkgs` is the default.
{ lib, pkgsets, tools }:

let
  expand = lib.concatMap (n:
    if tools ? ${n} && tools.${n} ? includes then expand tools.${n}.includes else [ n ]);

  fail = msg: throw "devshells: ${msg}";

  # (A tool's lang defaults to its name, and it can use any package set.)
  langOf = n: tools.${n}.lang or n;
  setOf = n: tools.${n}.pkgs or null;

  # The shell for a list of tool/package names, and the pkgs it's built from.
  compose = names:
    let
      parts = lib.unique (expand names);
      known = lib.filter (n: tools ? ${n}) parts;

      clashes = lib.filterAttrs (_: ns: lib.length ns > 1) (lib.groupBy langOf known);

      wanted = lib.unique (lib.filter (s: s != null) (map setOf known));
      set =
        if clashes != { } then
          fail "pick one of: ${lib.concatStringsSep ", " (lib.concatLists (lib.attrValues clashes))}"
        else if lib.length wanted > 1 then
          fail "${lib.concatStringsSep " and " wanted} can't share a shell (${lib.concatStringsSep ", " known})"
        else if wanted == [ ] then "nixpkgs"
        else lib.head wanted;
      pkgs = pkgsets.${set} or (fail "no package set named '${set}'");

      modules = map (n:
        if tools ? ${n} then (tools.${n}.module or (_: { })) pkgs
        else { packages = [ (pkgs.${n} or (fail "no tool or nixpkgs package named '${n}'")) ]; }
      ) parts;
    in {
      inherit pkgs;
      shell = pkgs.mkShell {
        name = "devshell-${lib.concatStringsSep "+" parts}";
        packages = lib.concatMap (m: m.packages or [ ]) modules;
        env = lib.foldl' (acc: m: acc // (m.env or { })) { } modules;
        shellHook = lib.concatMapStrings (m: m.shellHook or "") modules;
      };
    };

  children = names: pkgs:
    lib.mapAttrs (n: _: node (names ++ [ n ])) (pkgs // tools);

  node = names:
    # (The shell's own attributes, like `system` and `name`, win over
    # packages of the same name.)
    let c = compose names; in children names c.pkgs // c.shell;
in
{
  shell = names: (compose names).shell;
  tree = children [ ] pkgsets.nixpkgs;
}
