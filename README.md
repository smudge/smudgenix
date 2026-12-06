# smudgenix

Bootstraps and keeps a system up to date. Host-specific config lives in a
small, uncommitted per-host flake; user-level (sudo-free) home-manager config
lives in a small, uncommitted per-home flake. Both build on this repo.

```
github:smudge/smudgenix ─┬─► /etc/nixos/flake.nix              (per-host)  → smx os config apply
                         └─► ~/.config/home-manager/flake.nix  (per-home)  → smx config apply
```

## NixOS

Generate the per-host flake next to your `hardware-configuration.nix`, then
fill it in (hostname, `system.stateVersion`, `smudgenix.*` options, hardware
module, overrides):

```bash
cd /etc/nixos
sudo nix --extra-experimental-features 'nix-command flakes' flake init -t github:smudge/smudgenix
sudoedit /etc/nixos/flake.nix
sudo nixos-rebuild switch
```

On each user's first login, a user service generates
`~/.config/home-manager/flake.nix` from the `smudgenix.user.homeTemplate`
template (default: `github:smudge/smudgenix#home`) and applies it, so every
user manages their own home without sudo. It never clones or overwrites
anything; edit that file for per-home overrides. The primary user's git
identity is pre-filled from `smudgenix.user.git` if set; otherwise you are
notified to fill it in, and it is applied on the next update. The generated
flake follows the system's smudgenix (via `/etc/nixos/flake.lock`), so home
and system share one smudgenix and nixpkgs, and update in lockstep.


Systems are flake-only: channels are disabled, and `<nixpkgs>` (e.g. for
`nix-shell -p`) resolves to the system's flake-pinned nixpkgs.

The desktop is niri with the Noctalia shell. Its bar hides when windows need
the space, and shows whenever something drops from it. Super is the leader
key: tap it alone for the Control Center, hold it and the bar peeks out; keep
holding and its shortcuts show, until you let go (`smudgenix.desktop.leader`).
Super+Shift+/ shows them too, with the bar's icons by those that open it.
Super and the F-row open the bar's pages, by the icon on the key (volume,
media, brightness, network), and the rest beside them.
Folders open in Luciole, Noctalia's file manager, which also picks files for
other apps (`smudgenix.apps`).

An NVIDIA GPU is a nixos-hardware module in the host flake
(`common-gpu-nvidia-nonprime` on a desktop, `common-gpu-nvidia` for a
laptop's PRIME offload; see the template). Hosts with one then default to
NVIDIA's open kernel modules (drivers older than 590 keep the proprietary
ones), keep video memory across suspend, decode video in Firefox, and spare
niri the driver's extra video memory. Other hosts get none of it.

Each display is scaled to its density (niri's aim: 135 DPI under 20", 110
over), at the closest scale that divides it into whole pixels: 1.875 on a
2880x1920 13.5" laptop, 1.5 on a 27" 4K monitor. That's worked out at login
and whenever one is plugged in. A display's own block
(`output "<name>" { scale 2; }`, in `desktop.niri.extraConfig`) is used
instead, and `desktop.niri.autoScale = false` leaves them all to niri. The
login screen's displays are scaled the same way, each time it starts,
unless `services.displayManager.noctalia-greeter.settings.output` gives a
`scale` or `scales`. Text consoles (Ctrl+Alt+F2 and on) get a Terminus
font sized to match, unless `console.font` is set. Only the boot menu
needs telling: `hiDPI = true` doubles its font.

`smudgenix.gaming` installs Steam, with GE-Proton, Steam Input for X11 games
on Wayland, gamemode, gamescope, MangoHud and ntsync; games turn on variable
refresh rate on displays that support it (unless a display's own block
leaves it out).

`smudgenix.dropbox.enable = true` mounts each user's Dropbox at `~/Dropbox`,
with [rclone](https://rclone.org/) (no Dropbox client). The whole tree is
there at once, and a file is only downloaded when something opens it; what's
saved or copied in uploads in the background, and changes from elsewhere show
up within a minute or so. Opened files stay cached in `~/.cache/rclone` (up to
`dropbox.cacheSize`, default `"10G"`), for a while. Link each user's account
once, after the rebuild (it opens a browser to sign in), then start the mount
(it starts on its own at every login after that):

```bash
rclone config create dropbox dropbox
systemctl --user start dropbox
```

Until then the `dropbox` service is skipped. `dropbox.mountPoint` (in the home
folder, and empty) and `dropbox.remote` (another rclone remote's name) change
what's mounted where; `dropbox.extraArgs` adds `rclone mount` flags. If it
won't mount, `systemctl --user status dropbox` and `journalctl --user -u
dropbox` say why.

Browsing it doesn't download anything: `ls`/`eza` only read names and sizes,
and Luciole leaves out thumbnails, previews and file details there (as on any
network drive). Opening a file, or anything that reads them all (`grep -r`,
`git status` in a repo inside it, another file manager's thumbnails), does.

`smudgenix.doxie.enable` sets up Doxie scanners without Doxie's app. A
Doxie Pro DX400 scans from the browser with
[doxie-scanner](https://github.com/andiapps-dev/doxie-scanner), which
crops, straightens and turns pages upright, reorders them and exports PDFs.
"Doxie Scanner" in the launcher opens it (at http://localhost:8740), which
starts it; it stops once its page has been closed for 15 minutes
(`doxie.idleTimeout`). While it runs, the scanner's own button also starts a
scan. A Doxie Go SE's SD card shows up as a
drive named DOXIE when it's plugged in and switched on; with
`doxie.importTo = "Scans"`, plugging it in moves its scans to `~/Scans`
instead, named by when they were scanned (`2026-12-06_143005.jpg`, then
`_2`, `_3`, ... in the same second), deleting each from the card only once
its copy is on disk and matches it, then ejects the card and says so. Any
that fail stay on the card. For the rest, NAPS2
imports either one's scans to crop, rotate, deskew, adjust colours, reorder
and combine pages, and saves searchable (OCR'd) PDFs.

`smudgenix.naps2.enable` (on with `doxie`) installs NAPS2 with smudgenix's
defaults: pages kept across restarts until deleted (never on save), searchable
PDFs by Tesseract's "Best" English model, and files named by date and time
(`2026-12-06-14_30_05.pdf`). Anything changed in NAPS2's Settings still wins.
`smudgenix.naps2.settings` adds or changes defaults, by the element names in
`~/.config/naps2/config.xml` (e.g. `{ OcrMode = "Fast"; PdfSettings.Compat =
"PdfA2B"; }`).

With a [NextDNS](https://nextdns.io/) subscription,
`smudgenix.nextdns.profile = "<id>"` (from `<id>.dns.nextdns.io`) sends all
of the host's DNS through that profile, over DNS-over-HTTPS, and nothing to
the network's own servers. It's off without one.

## Userland only (any Nix-enabled home)

On macOS, another distro, or anywhere without sudo, use just the home-manager
half. Fill in the `@placeholders@`, including your git identity (required), and
`stateVersion` (the current home-manager release, e.g. from
`home-manager --version`), then apply:

```bash
mkdir -p ~/.config/home-manager && cd ~/.config/home-manager
nix flake init -t github:smudge/smudgenix#home
$EDITOR flake.nix
nix run home-manager -- switch
```

## Updates

Updates are driven by what is pushed upstream:

- `nixos-upgrade.timer` refreshes `/etc/nixos/flake.lock` and rebuilds daily, at
  `smudgenix.autoUpdate.time` (default `"04:00"`) in `time.timeZone`, or at any
  systemd calendar spec given as `smudgenix.autoUpdate.dates`.
  It never reboots unless `smudgenix.autoUpdate.reboot = true`; instead, the
  primary user gets a desktop notification when an update needs a reboot.
- `home-manager-auto-update` (user) refreshes
  `~/.config/home-manager/flake.lock` and re-applies right after each system
  switch (picking up the system's new smudgenix), and daily.

## Agents

OpenCode's server runs as each user's `opencode` service, from login (and
`opencode` starts it, if it's stopped, and uses it), and agents' commands
run without the desktop's environment, even the one a client passes on
(`smudgenix.ai.server.unsetEnvironment`), so nothing they run finds niri or
your windows by accident. Nor can they reach its sockets (only the session
bus, the SSH agent and GnuPG's, of `$XDG_RUNTIME_DIR`:
`smudgenix.ai.server.runtimeDir`), change what runs at login (user units,
autostart: `server.readOnly`), or gain privileges.
`opencode service start|stop|restart` goes through the service, and
`smx ai doctor` checks all of it.

And each command runs in its own sandbox (`smudgenix.ai.sandbox`, through
smudgenix's OpenCode plugin): everything read-only but its project, tools'
caches and `/tmp`; none of OpenCode's own files (its password, its saved
permissions), keyrings, private keys or browsers' profiles; its own
processes (not the server's); and of the session bus, only the keyring. So
an agent can't answer its own requests, or start something outside the
sandbox (`systemd-run --user`).

What it can still do: read the rest of your home, use the network, sign with
the SSH agent, and ask the keyring for any secret (git's and `gh`'s
credentials need it), so take care what you let agents read. Edits and
writes that go through OpenCode's own tools, not a shell, aren't sandboxed:
its permission rules govern those.

OpenCode's servers (the service, and any `opencode` starts itself, on the OS
or in a home) also run smudgenix's other plugins, over your own config:
idle-compact, which compacts sessions while you're away from them, and
compaction-router, which picks the model that writes each summary by rule
(see their READMEs, in `ai/opencode-plugins`). Each one is
`smudgenix.ai.plugins.<name>.enable`, with its options in `.options`.

Each home gets Claude Code and OpenCode, and Codex too with
`smx config set ai.codex.enable true`. Codex uses its own sandbox, not the
one above. Git ignores only Claude Code's `.claude/settings.local.json` for
you: the rest of `.claude/`, and Codex's `.codex/`, are a project's shared
config (Codex keeps its own state in `~/.codex`).

On the desktop, the bar's agents capsule is grey unless an agent needs you
or is at work, and you're only interrupted (a notification) when one needs
you or fails. Mod+A (or a click on it) is a launcher: your active projects, those with
tabs open in their OpenCode TUIs (and the one you're in first, even if it
isn't: that's how one starts), each with its tabs' sessions, marked when an
agent's at work or needs you. Closing a tab takes it off (`x` does, there); a
project whose tabs are all closed isn't shown, but Tab shows every recent
project. Enter on a project starts a session there; on
a session, opens it. Either way it's the project's own window (a tmux
session, `smx-<project>-<hash>`), opened full width: its OpenCode TUI, on that
session's tab (smudgenix's OpenCode plugin tells a running TUI which), and
beside it a shell in its folder. You work there, as you would with OpenCode
anyway, switching between its sessions' tabs. From a terminal,
`smx ai new ["<what to do>"]` starts one in the folder you're in, and `smx
ai open <session>`, `close`, `status` and `watch` do the rest. Closing a
session archives it (nothing's deleted) and closes its tab.

What you decide goes in a decision log: one line each, like a changelog,
kept privately in `~/.local/share/smudgenix/decisions.jsonl`, and only what
you write there yourself. A line is a direction (where the work is going), a
constraint (a must), a decision, or something left open on purpose; it's
yours (all your projects) or a project's. `smx ai decide "<line>" [--why
"<why>"]` adds one, for the project you're in by default. Nothing's ever
edited: `--supersedes <id>`, `smx ai reopen` and `withdraw` add lines too,
and `smx ai log` shows it all, newest first (`--current`: only what stands
now).

## Dev shells

Toolchains are per project, not installed for your whole home: `cd` into a
project and get its tools, without committing (or git-ignoring) anything in
it. For a one-off, `smx shell <pkg>` or `smx run <pkg>`.

```bash
smx env ruby                 # Ruby from .ruby-version / .tool-versions (else nixpkgs' ruby)
smx env ruby@3.3 postgres    # pin a version, plus a per-project Postgres
smx env rust yt-dlp          # any nixpkgs package composes in too
smx env                      # list the tools
```

`smx env` writes a one-line `.envrc` (git-ignored for your whole home), and
direnv loads it:

```sh
use devshell ruby@3.3 postgres
```

`use devshell` builds the shell from your home flake, at
`homeConfigurations.<you>.config.smudgenix.devshells.compose.ruby-3_3.postgres`,
so shells use the home's nixpkgs and update with it (`smx update`).
nix-direnv caches each one until its version files, or your home's
`flake.nix`, `flake.lock` or `smudgenix.toml`, change.

- **Tools** are ruby, postgres, rust and glib (`nix/devshells/tools.nix`).
  Any other name is a nixpkgs package. Versions are part of the name
  (`ruby-3_3`, `postgres-16`), and any combination of tools is a shell, in
  any order. Two versions of one language in a shell are an error.
- **Your own tools** go in your home flake, as `smudgenix.devshells.tools`:
  ```nix
  smudgenix.devshells.tools.gtk-app.includes = [ "rust" "glib" ];
  smudgenix.devshells.tools.protoc.module = pkgs: {
    packages = [ pkgs.protobuf ];
    env.PROTOC = "${pkgs.protobuf}/bin/protoc";
  };
  ```
- **Ruby**: `ruby` with no version file is nixpkgs' `ruby`. A version (`@3.4`,
  or `3.4` / `3.1.5` in `.ruby-version` or `.tool-versions`) is nixpkgs'
  `ruby_3_4` if it has that minor (or that exact patch), and otherwise comes
  from [nixpkgs-ruby](https://github.com/bobvanderlinden/nixpkgs-ruby) (2.1
  onwards; `smx env` lists them), with the nixpkgs it was built with, for the whole shell, so
  native gems compile against matching libraries. Those not in a binary cache
  build from source the first time. Gems are shared per Ruby build, in
  `~/.local/share/devshells/gems/`; if a native one breaks after an update,
  `gem pristine --extensions --all`. Build deps for the usual native gems
  (pg, nokogiri, ffi, psych, sqlite3) are included.
- **Postgres** (`postgres`, `postgres@16`) keeps its data with the project,
  in `.direnv/postgres` (or an exported `PGDATA`), socket only. The first load
  runs `initdb` and creates a database named after you; start it with
  `pg_ctl -l "$PGDATA/log" start`.
- `smudgenix.devshells.enable = false` turns off direnv and `use devshell`.
- Homes without smx (outside a smudgenix NixOS) still have `use devshell`:
  write the `.envrc` line yourself, then `direnv allow`.

## smx

`smx`, installed for every user, works on your home, and never needs sudo.
`smx os` works on the OS, shared by every user, and asks for sudo only to
change it. `smx help` and `smx os help` list everything.

```bash
smx update          # get the latest (the OS's smudgenix) for your home, and apply it
smx config          # browse your settings, and change them
smx config set ai.enable false
smx config diff     # what applying would change
smx config apply    # apply your changes
smx history         # your home's generations
smx revert [<gen>]  # back to the previous generation, or to <gen>

smx os update       # regenerate /etc/nixos/flake.lock, and apply it
smx os config set hiDPI true
smx os config apply
smx os revert [<gen>]

smx env ruby postgres # this project's dev shell (see "Dev shells")
smx shell ripgrep jq # a shell with these packages, from the OS's nixpkgs
smx run cowsay hi    # run one, without installing it
smx search pdf       # find packages
smx clean [30d]      # delete your generations older than that (14d), and what nothing uses
smx os clean [30d]
```

The OS commands take `--try` (only until the next reboot) or `--on-reboot`
(from the next reboot). After a revert, automatic updates wait until the next
`update` or `config apply`.

The OS sets everyone's defaults, and each home can change the desktop's
for itself: `smx config set desktop.touchpad.tapToClick true`, or keyboard
repeat, keybinds (`desktop.binds`) and Noctalia's settings
(`desktop.noctalia.settings`). Unset, they're the OS's. Super's shortcuts
show a home's keybinds over the OS's, and its pills' icons (`glyph`).

`config set` writes `smudgenix.toml`, next to the flake (which reads it with
`settings = ./smudgenix.toml;`). Its keys are `smudgenix.*` options, checked
against their types, and they win over the same options set in `flake.nix`.
For anything else, `config edit --nix` edits `flake.nix` itself, and checks
it before applying. `config reset` puts both back as they were last applied.

In a terminal, smx shows each step on one line (and builds with
nix-output-monitor), keeping Nix's own output in
`~/.local/state/smudgenix/logs/` unless it warns or fails; `--verbose`
shows all of it. After applying, it lists the packages that changed.

Updates use your `gh` login, if any, to avoid GitHub rate limits.

For local iteration, `config apply --local <checkout>` uses a smudgenix
checkout instead of the locked one. To work on smudgenix's Noctalia plugins
(`noctalia/plugins/`), `smx config set desktop.noctalia.pluginsFrom
<checkout>` uses the checkout's, and Noctalia reloads them as you edit them.
