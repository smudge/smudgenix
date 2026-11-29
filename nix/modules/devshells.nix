# Dev shells, per project, instead of toolchains installed for the whole home.
#
#   smx env ruby postgres     # writes `.envrc: use devshell ruby postgres`
#
# `use devshell` (../devshells/direnvrc) loads the shell from this home's own
# flake, at `config.smudgenix.devshells.compose.ruby.postgres`, so shells
# follow the home's nixpkgs (and smudgenix), and update with it. Tools come
# from ../devshells/tools.nix and `smudgenix.devshells.tools`; any other name
# is a nixpkgs package. See the README's "Dev shells".
#
# (Takes smudgenix's nixpkgs-ruby input; see ../default.nix.)
nixpkgs-ruby:
{ config, pkgs, lib, ... }:

let
  cfg = config.smudgenix.devshells;
  system = pkgs.stdenv.hostPlatform.system;

  pkgsets = {
    nixpkgs = pkgs;
    # Old Rubies, with the nixpkgs (glibc, OpenSSL) they were built with.
    nixpkgs-ruby = nixpkgs-ruby.inputs.nixpkgs.legacyPackages.${system};
  };

  builtin = import ../devshells/tools.nix { inherit lib pkgsets nixpkgs-ruby system; };
in
{
  options.smudgenix.devshells = {
    enable = lib.mkEnableOption "per-project dev shells (direnv, and `use devshell` for `smx env`)" // {
      default = true;
    };

    tools = lib.mkOption {
      type = lib.types.attrsOf lib.types.raw;
      default = { };
      description = ''
        Your own tools for `smx env` / `use devshell`, over the built-in ones
        (ruby, postgres, rust, glib). Each is
        `{ module = pkgs: { packages = [ … ]; env = { … }; shellHook = "…"; }; }`
        (optionally with `lang`, which can't appear twice in a shell, and
        `pkgs`, the package set it needs), or `{ includes = [ "tool" … ]; }`.
      '';
      example = lib.literalExpression ''
        {
          gtk-app.includes = [ "rust" "glib" ];
          protoc.module = pkgs: { packages = [ pkgs.protobuf ]; env.PROTOC = "''${pkgs.protobuf}/bin/protoc"; };
        }
      '';
    };

    compose = lib.mkOption {
      type = lib.types.raw;
      readOnly = true;
      internal = true;
      description = "Every combination of tools and packages, as a shell (for `use devshell`).";
    };

    toolNames = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      readOnly = true;
      internal = true;
      description = "The tools' names (for `smx env`).";
    };
  };

  config = lib.mkMerge [
    (let tools = builtin // cfg.tools; in {
      smudgenix.devshells.compose =
        (import ../devshells/compose.nix { inherit lib pkgsets tools; }).tree;
      smudgenix.devshells.toolNames = lib.attrNames tools;
    })

    (lib.mkIf cfg.enable {
      programs.direnv = {
        enable = true;
        nix-direnv.enable = true;
        # (smx env looks for this comment.)
        stdlib = ''
          # smudgenix devshells: `use devshell`
          source ${../devshells/direnvrc}
        '';
      };
      # The .envrc `smx env` writes is yours, not the project's. (Repos that
      # commit one still see it.)
      programs.git.ignores = [ ".direnv/" ".envrc" ];
    })
  ];
}
