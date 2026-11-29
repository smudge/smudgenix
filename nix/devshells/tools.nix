# The built-in tools that `compose` (./compose.nix) builds shells from. A home
# adds its own with `smudgenix.devshells.tools` (../modules/devshells.nix).
#
# A tool is:
#   lang     tools with the same lang can't share a shell (one Ruby per
#            shell); defaults to the tool's name
#   pkgs     the package set (see compose.nix) it requires; defaults to null,
#            for any
#   module   pkgs -> { packages, env, shellHook }, built with the shell's pkgs
# or a composite: { includes = [ "tool" ... ]; }
#
# Versions are part of the name, with `_` for `.`: ruby-3_3, ruby-3_1_5,
# postgres-16. Any name that isn't here is looked up as a nixpkgs package.
{ lib, pkgsets, nixpkgs-ruby, system }:

let
  sys = pkgsets.nixpkgs;
  underscored = builtins.replaceStrings [ "." ] [ "_" ];

  # --- Ruby ---------------------------------------------------------------

  ruby = set: rb: pkgs: {
    packages = [ rb ] ++ (with pkgs; [
      pkg-config gnumake
      # For the usual native gems: psych, openssl, zlib, ffi, nokogiri,
      # sqlite3, pg.
      libyaml openssl zlib libffi libxml2 libxslt sqlite libpq
    ]);
    env = {
      NOKOGIRI_USE_SYSTEM_LIBRARIES = "1";
      # The pg gem uses the first pg_config on PATH, which could be a
      # Postgres from another nixpkgs. Use this shell's libpq.
      BUNDLE_BUILD__PG = "--with-pg-config=${pkgs.libpq.pg_config}/bin/pg_config";
      # Old native gems trip over GCC 14's newer errors.
      NIX_CFLAGS_COMPILE = toString [
        "-Wno-error=incompatible-pointer-types"
        "-Wno-error=implicit-function-declaration"
        "-Wno-error=int-conversion"
      ];
    } // lib.optionalAttrs pkgs.stdenv.hostPlatform.isLinux {
      # Locales that match this glibc (the system's may be a newer format).
      LOCALE_ARCHIVE = "${pkgs.glibcLocales}/lib/locale/locale-archive";
    };
    # Gems are shared by every project on this Ruby build. GEM_PATH leaves
    # out ~/.gem, which RubyGems searches by default and which may hold
    # native gems built against libraries that are gone.
    shellHook = ''
      export GEM_HOME="''${XDG_DATA_HOME:-$HOME/.local/share}/devshells/gems/ruby-${rb.version}-${set}"
      export GEM_PATH="$GEM_HOME:$(${rb}/bin/ruby -e 'print Gem.default_dir')"
      export PATH="$GEM_HOME/bin:$PATH"
    '';
  };

  rubyTool = set: rb: { lang = "ruby"; pkgs = set; module = ruby set rb; };

  # nixpkgs' ruby_X_Y for version "X.Y" or "X.Y.Z", if it has that minor
  # (and, for X.Y.Z, exactly that patch). nixpkgs comes from the binary
  # cache and matches the OS, so it's preferred.
  fromNixpkgs = v:
    let
      parts = lib.splitString "." v;
      name = "ruby_${lib.concatStringsSep "_" (lib.take 2 parts)}";
      found = builtins.tryEval "${sys.${name}.version}"; # removed ones throw
    in
      if lib.length parts >= 2 && sys ? ${name} && found.success
        && (lib.length parts == 2 || found.value == v)
      then sys.${name} else null;

  # ruby-2_6, ruby-3_1_5, ... for every version nixpkgs-ruby has (not its
  # major-only ruby-3).
  rubies = lib.mapAttrs' (name: rb:
    let
      v = lib.removePrefix "ruby-" name;
      nix = fromNixpkgs v;
    in lib.nameValuePair "ruby-${underscored v}"
      (if nix != null then rubyTool "nixpkgs" nix else rubyTool "nixpkgs-ruby" rb)
  ) (lib.filterAttrs (name: _: builtins.match "ruby-[0-9]+[.][0-9.]+" name != null)
      nixpkgs-ruby.packages.${system});

  # --- Postgres -----------------------------------------------------------

  postgres = pickPg: pkgs:
    let
      pg = pickPg pkgs;
      major = lib.versions.major pg.version;
    in {
      packages = [ pg ];
      # Runs on each direnv load, from the project directory.
      shellHook = ''
        export PGDATA="''${PGDATA:-$PWD/.direnv/postgres}"
        export PGHOST="$PGDATA"
        if [ ! -e "$PGDATA/PG_VERSION" ]; then
          echo "devshells: initializing postgres ${major} in $PGDATA" >&2
          initdb -E UTF8 --auth=trust >/dev/null
          cat >> "$PGDATA/postgresql.conf" <<CONF
        listen_addresses = '''
        unix_socket_directories = '$PGHOST'
        CONF
          echo "CREATE DATABASE \"$USER\";" | postgres --single -E postgres >/dev/null 2>&1
          echo "devshells: start it with: pg_ctl -l \"\$PGDATA/log\" start" >&2
        elif [ "$(cat "$PGDATA/PG_VERSION")" != "${major}" ]; then
          echo "devshells: $PGDATA is postgres $(cat "$PGDATA/PG_VERSION"), but this shell has ${major} (use postgres@$(cat "$PGDATA/PG_VERSION"))" >&2
        fi
      '';
    };

  postgresTool = pick: { lang = "postgres"; pkgs = null; module = postgres pick; };

  # postgres-16, ... for the majors the system's nixpkgs has. (Built from
  # the shell's own nixpkgs, which may not have every one.)
  postgreses = lib.mapAttrs' (name: _:
    let n = lib.removePrefix "postgresql_" name; in
    lib.nameValuePair "postgres-${n}" (postgresTool (pkgs:
      pkgs.${name} or (throw "devshells: this shell's nixpkgs has no postgres ${n}")))
  ) (lib.filterAttrs (name: _: builtins.match "postgresql_[0-9]+" name != null) sys);

in
rubies // postgreses // {
  ruby = rubyTool "nixpkgs" sys.ruby;
  postgres = postgresTool (pkgs: pkgs.postgresql);

  # --- Rust ---------------------------------------------------------------

  # Plain Rust toolchain from nixpkgs (no rustup needed).
  rust = {
    lang = "rust";
    pkgs = null;
    module = pkgs: {
      packages = with pkgs; [ cargo rustc clippy rustfmt rust-analyzer ];
      env.RUST_SRC_PATH = "${pkgs.rustPlatform.rustLibSrc}";
    };
  };

  # GLib/GIO (for crates like gio, glib-sys).
  glib = {
    lang = "glib";
    pkgs = null;
    module = pkgs: { packages = with pkgs; [ pkg-config glib ]; };
  };
}
