# Keeps $file (which niri's config includes last) up to date with each
# output's scale (./output-scales.jq): at login, and when outputs come and
# go. niri reloads its config when the file changes, and only then. (Not
# when a mode or scale is changed with `niri msg output`: that lasts only
# until outputs' config changes, so writing here would undo it.)
# (Set by Nix: file, vrr, scales.)

mkdir -p "$(dirname "$file")"

update() {
  local new
  new=$(niri msg --json outputs | jq -r --argjson vrr "$vrr" -f "$scales") || return 0
  if [ "$new" != "$(cat "$file" 2>/dev/null)" ]; then
    printf '%s\n' "$new" > "$file.tmp"
    mv "$file.tmp" "$file"
  fi
}

update

# udev's news of a connector changing (a monitor plugged in, or out), on the
# DRM card. niri sets the output up after it hears of it too, so wait a moment.
udevadm monitor --udev --subsystem-match=drm | while read -r source _ action _; do
  if [ "$source" = UDEV ] && [ "$action" = change ]; then
    sleep 2
    update
  fi
done
