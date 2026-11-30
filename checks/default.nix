# Builds an example host and home from the templates' shape, so a broken push
# fails `nix flake check` instead of a machine's next daily update. And tests
# smx ai's normalizer, OpenCode's plugins, dev shells (`use devshell`), and
# an NVIDIA gaming desktop's config.
{ self, nixpkgs }:

let
  system = "x86_64-linux";
  pkgs = nixpkgs.legacyPackages.${system};

  example = {
    nixpkgs.hostPlatform = system;
    fileSystems."/" = { device = "/dev/disk/by-label/nixos"; fsType = "ext4"; };
    networking.hostName = "example";
    system.stateVersion = "26.11";
    smudgenix.desktop.niri.enable = true;
    smudgenix.user = {
      name = "example";
      git = { name = "Example"; email = "example@example.com"; };
    };
  };

  host = self.lib.mkSystem {
    settings = ./smudgenix.toml;
    modules = [ example ];
  };

  # A gaming desktop with an NVIDIA GPU: evaluated (not built), so a kernel
  # its driver doesn't support yet fails here, not in a host's update. And
  # smudgenix's NVIDIA defaults apply to it, and not to the example host.
  nvidiaHost = self.lib.mkSystem {
    modules = [ example self.hardware.nixosModules.common-gpu-nvidia-nonprime { smudgenix.gaming = true; } ];
  };
  nvidia = let
    c = nvidiaHost.config;
    expect = cond: msg: lib.assertMsg cond "nvidia check: ${msg}";
    inherit (nixpkgs) lib;
  in
    assert expect c.hardware.nvidia.open "the open kernel modules";
    assert expect c.hardware.nvidia.powerManagement.kernelSuspendNotifier "the kernel's suspend notifier";
    assert expect (c.hardware.nvidia.moduleParams.nvidia.NVreg_PreserveVideoMemoryAllocations or 0 == 1) "VRAM kept across suspend";
    assert expect (c.environment.etc ? "nvidia/nvidia-application-profiles-rc.d/50-niri.json") "niri's VRAM profile";
    assert expect (c.environment.sessionVariables.LIBVA_DRIVER_NAME or null == "nvidia") "VA-API's driver";
    assert expect (!host.config.hardware.nvidia.enabled
      && !(host.config.environment.sessionVariables ? LIBVA_DRIVER_NAME)) "nothing NVIDIA on a host without it";
    pkgs.runCommand "nvidia-host" {
      drv = builtins.unsafeDiscardStringContext c.system.build.toplevel.drvPath;
    } "touch $out";

  home = self.lib.mkHome {
    username = "example";
    inherit system;
    stateVersion = "26.11";
    modules = [{
      smudgenix.git = { name = "Example"; email = "example@example.com"; };
      smudgenix.devshells.tools.gtk-app.includes = [ "rust" "glib" ];
    }];
  };

  # Dev shells: some compositions evaluate (just their .drv files: nothing
  # is built), and `use devshell` reads version files and pins.
  devshells = let
    compose = home.config.smudgenix.devshells.compose;
    shells = with compose; [
      ruby.postgres            # nixpkgs' Ruby
      ruby-3_1_5.postgres-16   # nixpkgs-ruby's, and its nixpkgs
      gtk-app.yt-dlp           # a home's own tool, and a plain package
    ];
  in pkgs.runCommand "devshells-tests" {
    # (Without their context, so evaluating them is the whole test.)
    drvs = map (s: builtins.unsafeDiscardStringContext s.drvPath) shells;
    nativeBuildInputs = [ pkgs.bash ];
  } ''
    export HOME=$TMPDIR USER=example
    source ${../nix/devshells/direnvrc}
    cd "$TMPDIR"
    expect() {
      if [ "$DEVSHELL_ATTR" != "$1" ]; then
        echo "expected $1, got $DEVSHELL_ATTR ($DEVSHELL_DESC)"; exit 1
      fi
    }
    devshell_resolve ruby postgres; expect ruby.postgres
    echo ruby-3.1.5 > .ruby-version
    devshell_resolve ruby postgres@16; expect ruby-3_1_5.postgres-16
    devshell_resolve ruby@3.3; expect ruby-3_3
    rm .ruby-version; echo 'ruby 2.7.8' > .tool-versions
    devshell_resolve ruby; expect ruby-2_7_8
    if devshell_resolve ruby@latest 2>/dev/null; then echo "took ruby@latest"; exit 1; fi
    touch $out
  '';
  # smx ai's normalizer, on recorded (and made-up) server events, its
  # decision log's fold, on a made-up log, and which TUI tabs it shows, on a
  # made-up tabs.json.
  ai = pkgs.runCommand "smx-ai-tests" { nativeBuildInputs = [ pkgs.jq pkgs.diffutils ]; } ''
    for events in ${../ai/tests}/*.events.jsonl; do
      expected=''${events%.events.jsonl}.expected.jsonl
      echo "$(basename "$events")"
      jq -cn -f ${../ai/normalize.jq} < "$events" | diff -u "$expected" -
    done
    for log in ${../ai/tests}/*.fold.json; do
      echo "$(basename "$log")"
      jq -c -f ${../ai/decisions.jq} "$log" | diff -u "''${log%.json}.expected.json" -
    done
    for state in ${../ai/tests}/*.state.json; do
      echo "$(basename "$state")"
      jq -c --argjson roots "$(cat "''${state%.state.json}.roots.json")" -f ${../ai/tabs.jq} "$state" \
        | diff -u "''${state%.json}.expected.json" -
    done
    touch $out
  '';

  # Outputs' scales (from made-up `niri msg --json outputs`), with and
  # without variable refresh rate, and that niri accepts them.
  output-scales = pkgs.runCommand "smudgenix-output-scales" { nativeBuildInputs = [ pkgs.jq pkgs.diffutils pkgs.niri ]; } ''
    tests=${../nixos/desktop/tests}
    jq -r --argjson vrr false -f ${../nixos/desktop/output-scales.jq} $tests/outputs.json \
      | diff -u $tests/outputs.expected.kdl -
    jq -r --argjson vrr true -f ${../nixos/desktop/output-scales.jq} $tests/outputs.json \
      | diff -u $tests/outputs.vrr.expected.kdl -
    niri validate -c $tests/outputs.vrr.expected.kdl
    touch $out
  '';

  # OpenCode's plugins parse, and their imports resolve (bar OpenCode's own),
  # from the store, as the example host's config has them.
  plugins = pkgs.runCommand "smudgenix-opencode-plugins" { nativeBuildInputs = [ pkgs.nodejs pkgs.jq ]; } ''
    config=${host.config.systemd.user.services.opencode.environment.OPENCODE_CONFIG}
    jq -r '.plugins[].package' "$config" | while read -r dir; do
      for f in "$dir"/*.js; do
        echo "$f"
        node --check "$f"
        { grep -o '^import .* from "\.\.\?/[^"]*"' "$f" || true; } | sed 's/.*from "\(.*\)"/\1/' | while read -r dep; do
          [ -f "$dir/$dep" ] || { echo "$f: missing $dep" >&2; exit 1; }
        done
      done
    done
    touch $out
  '';
in
{
  ${system} = {
    host = host.config.system.build.toplevel;
    home = home.activationPackage;
    inherit ai plugins devshells nvidia output-scales;
  };
}
