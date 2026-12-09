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

  # A NextDNS subscriber's host resolves only through it; other hosts are
  # left on the network's DNS.
  nextdnsHost = self.lib.mkSystem {
    modules = [ example { smudgenix.nextdns.profile = "abc123"; } ];
  };
  nextdns = let
    c = nextdnsHost.config;
    expect = cond: msg: lib.assertMsg cond "nextdns check: ${msg}";
    inherit (nixpkgs) lib;
  in
    assert expect c.services.nextdns.enable "the service";
    assert expect (lib.elem "abc123" c.services.nextdns.arguments) "the profile";
    assert expect (c.networking.nameservers == [ "127.0.0.1" ]
      && c.networking.networkmanager.dns == "none") "resolving through it alone";
    assert expect (!host.config.services.nextdns.enable
      && host.config.networking.networkmanager.dns != "none") "nothing NextDNS on a host without a profile";
    pkgs.runCommand "nextdns-host" {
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
  # without variable refresh rate, and that niri accepts them. And the login
  # screen's and text consoles' fonts, from the same, and from a made-up
  # sysfs: a 27" 1440p monitor, a 13.5" 2880x1920 laptop panel, one with no
  # size in its EDID, one with no modes yet, and one unplugged.
  output-scales = let
    jq = ../nixos/desktop/output-scales.jq;
    sysfs = pkgs.runCommand "made-up-sysfs-drm" { } ''
      connector() {  # name status "modes" cm-width cm-height
        mkdir -p $out/$1
        echo "$2" > $out/$1/status
        printf "$3" > $out/$1/modes
        { head -c 21 /dev/zero; printf "\\x$(printf %02x $4)\\x$(printf %02x $5)"; head -c 105 /dev/zero; } > $out/$1/edid
      }
      connector card1-DP-2 connected '2560x1440\n1920x1080\n' 60 34
      connector card1-eDP-1 connected '2880x1920\n1920x1200\n' 29 19
      connector card1-DP-3 connected '1920x1080\n' 0 0
      connector card1-DP-4 connected "" 53 30
      connector card1-HDMI-A-1 disconnected '2560x1440\n' 60 34
      mkdir $out/card1 $out/renderD128
    '';
  in pkgs.runCommand "smudgenix-output-scales" {
    nativeBuildInputs = [ pkgs.jq pkgs.diffutils pkgs.niri pkgs.coreutils (pkgs.callPackage ../nixos/desktop/drm-outputs.nix { }) ];
  } ''
    tests=${../nixos/desktop/tests}
    jq -r --argjson vrr false -f ${jq} $tests/outputs.json \
      | diff -u $tests/outputs.expected.kdl -
    jq -r --argjson vrr true -f ${jq} $tests/outputs.json \
      | diff -u $tests/outputs.vrr.expected.kdl -
    niri validate -c $tests/outputs.vrr.expected.kdl

    expect() {
      if [ "$2" != "$1" ]; then echo "expected '$1', got '$2'"; exit 1; fi
    }
    expect "eDP-1:1.875; eDP-2:1.5666666666666667; DP-1:1.5; DP-2:1; HDMI-A-1:1; eDP-3:1.6; DP-4:1.5" \
      "$(jq -r --arg format greeter -f ${jq} $tests/outputs.json)"
    export LC_ALL=C
    expect "DP-2:1; eDP-1:1.875" \
      "$(smudgenix-drm-outputs ${sysfs} | jq -r --arg format greeter -f ${jq})"
    # (Its [output] width and height, where a display offers them.)
    expect "DP-2:1; eDP-1:1.25" \
      "$(MODE_WIDTH=1920 MODE_HEIGHT=1200 smudgenix-drm-outputs ${sysfs} | jq -r --arg format greeter -f ${jq})"
    expect "" "$(smudgenix-drm-outputs $TMPDIR | jq -r --arg format greeter -f ${jq})"

    # Consoles: for the densest display, so the laptop's here.
    console() { jq -r --arg format console -f ${jq}; }
    expect ter-v32n "$(smudgenix-drm-outputs ${sysfs} | console)"
    expect "" "$(smudgenix-drm-outputs $TMPDIR | console)"
    one() { jq --arg name "$1" '{ ($name): .[$name] }' $tests/outputs.json | console; }
    expect ter-v16n "$(one DP-2)"      # 27" 1440p
    expect ter-v24n "$(one DP-1)"      # 27" 4K
    expect ter-v24n "$(one eDP-2)"     # 13.5" 2256x1504
    expect ter-v32n "$(one eDP-1)"     # 13.5" 2880x1920
    # A 5" 800x480 (ideal 22px) gets 18px, the largest at 80x25.
    expect ter-v18n "$(echo '{"x": {"name": "x", "physical_size": [109, 65],
      "modes": [{"width": 800, "height": 480, "is_preferred": true}]}}' | console)"
    touch $out
  '';

  # Apps' last widths, on made-up niri events: some apps remembering (one
  # with a last width already), and all but one. And the windows' rules and
  # settings, as the OS writes them, are niri's and the service's.
  window-widths = let
    kdl = import ../nixos/desktop/niri-kdl.nix { inherit (nixpkgs) lib; };
    windows = {
      firefox = { width = 0.66667; remember = true; };
      "org.gnome.Calculator" = { width = 1; remember = null; };
      foot = { width = null; remember = false; };
    };
  in pkgs.runCommand "smudgenix-window-widths" {
    nativeBuildInputs = [ pkgs.jq pkgs.diffutils pkgs.niri ];
    rules = pkgs.writeText "rules.kdl" (kdl.windowRules windows);
    settings = kdl.windowsJSON { default = false; inherit windows; };
  } ''
    tests=${../nixos/desktop/tests}
    widths() { jq -rn --argjson config "$1" --argjson saved "$2" --argjson gaps ${toString kdl.gaps} \
      --argjson presets '${builtins.toJSON kdl.presetWidths}' -f ${../nixos/desktop/window-widths.jq} < $tests/windows.events.jsonl; }
    widths '{"default":false,"remember":{"firefox":true,"obsidian":true,"foot":false}}' '{"firefox":0.66667}' \
      | diff -u $tests/windows.expected.txt -
    widths '{"default":true,"remember":{"foot":false}}' '{}' | diff -u $tests/windows.all.expected.txt -
    niri validate -c $rules
    [ "$settings" = '{"default":false,"remember":{"firefox":true,"foot":false}}' ] || { echo "settings: $settings"; exit 1; }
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
  # A reminder: Obsidian's --password-store wrapper (../nix/modules/apps.nix)
  # is only needed before Electron 46. From 46, safeStorage's keys come from
  # the Secret Service on desktops Chromium doesn't know (like niri) too, so
  # this fails then, to say the wrapper (and this check) can go. (nixpkgs runs
  # Obsidian on its own Electron, so this reads which, from its wrapper.)
  obsidian-electron = let
    inherit (nixpkgs) lib;
    major = builtins.match ".*/nix/store/[a-z0-9]+-electron-([0-9]+)[.].*"
      home.pkgs.obsidian.drvAttrs.installPhase;
  in
    assert lib.assertMsg (major != null) "obsidian-electron check: can't find Obsidian's Electron in its wrapper";
    assert lib.assertMsg (lib.toInt (builtins.head major) < 46) ''
      obsidian-electron check: Obsidian now runs on Electron ${builtins.head major},
      which finds the Secret Service without --password-store. Try Obsidian's
      secrets without its wrapper in nix/modules/apps.nix, then remove the
      wrapper and this check.'';
    pkgs.runCommand "obsidian-electron" { } "touch $out";
  # A reminder: Discord's build_info.json patch (../nix/modules/apps.nix) is
  # only needed until nixpkgs points Discord at its modules itself
  # (nixpkgs#596428). This fails once it does, to say the patch can go.
  discord-modules = let
    inherit (nixpkgs) lib;
  in
    assert lib.assertMsg
      (!lib.hasInfix "localModulesRoot" (home.pkgs.discord.unwrappedDiscord.drvAttrs.postInstall or "")) ''
      discord-modules check: nixpkgs' Discord now sets localModulesRoot itself.
      Remove the build_info.json override in nix/modules/apps.nix, and this check.'';
    pkgs.runCommand "discord-modules" { } "touch $out";
in
{
  ${system} = {
    host = host.config.system.build.toplevel;
    home = home.activationPackage;
    inherit ai plugins devshells nvidia nextdns output-scales window-widths obsidian-electron discord-modules;
  };
}
