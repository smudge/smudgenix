# Reopens apps' windows at their last widths (those that remember: see
# ./window-widths.nix): follows niri's event stream (with ./window-widths.jq),
# keeping each app's last width in $saved_file, and sets a new window's to
# its app's, just after it opens. Exits if no app remembers.
# (Set by Nix: os, home, saved_file, gaps, presets, widths.)

files=("$os")
if [ -f "$home" ]; then files+=("$home"); fi
# (A home's over the OS's.)
config=$(jq -cs 'reduce .[] as $c ({default: false, remember: {}};
  .default as $d | .default = ($c.default | if . == null then $d end) | .remember += $c.remember)' "${files[@]}")
if ! jq -e '.default or any(.remember[]; .)' <<<"$config" >/dev/null; then
  exit 0
fi

mkdir -p "$(dirname "$saved_file")"
saved=$(jq -c 'if type == "object" then . else {} end' "$saved_file" 2>/dev/null || echo '{}')

outputs() { niri msg --json outputs | jq -c '{Outputs: .}' || true; }

{
  outputs
  niri msg --json event-stream | while IFS= read -r event; do
    printf '%s\n' "$event"
    # (Outputs coming or going move workspaces; their scales are in the config.)
    case $event in
      '{"WorkspacesChanged"'* | '{"ConfigLoaded"'*) outputs ;;
    esac
  done
} | jq -rn --unbuffered --argjson config "$config" --argjson saved "$saved" \
      --argjson gaps "$gaps" --argjson presets "$presets" -f "$widths" \
  | while read -r what rest; do
    case $what in
      set)
        read -r id width <<<"$rest"
        niri msg action set-window-width --id "$id" "$width%" >/dev/null || true
        ;;
      save)
        printf '%s\n' "$rest" > "$saved_file.tmp"
        mv "$saved_file.tmp" "$saved_file"
        ;;
    esac
  done
