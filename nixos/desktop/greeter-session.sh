# The login screen's session (greetd's command, as its user): each time it
# starts (at boot, and after each logout), first writes its greeter.toml
# with the connected displays' scales (./output-scales.jq, as the desktop's
# own), in place of NixOS's link to the same settings without them. Left to
# itself, it scales each to its DPI over 96, unrounded (1.134 on a 27"
# 1440p monitor), so it's blurry. If anything fails, the link stays (or the
# last file does), so it still starts. Displays plugged in while it's up
# get its own scale until it next starts.
# (Set by Nix: base, own, mode_width, mode_height, scales, session.)

state=${NOCTALIA_GREETER_STATE_DIR:-/var/lib/noctalia-greeter}

write() {
  local list
  # At boot, the GPU's driver may still be finding its displays.
  for _ in $(seq 50); do
    grep -qx connected /sys/class/drm/card*-*/status 2>/dev/null && break
    sleep 0.1
  done
  # (Without any, as when none's size is known, it scales them itself: but
  # not by the last displays' scales, which may not be these.)
  list=$(MODE_WIDTH=$mode_width MODE_HEIGHT=$mode_height smudgenix-drm-outputs \
    | jq -r --arg format greeter -f "$scales") || list=''
  umask 022
  {
    cat "$base"
    printf '\n[output]\n'
    cat "$own"
    if [ -n "$list" ]; then printf 'scales = %s\n' "$(jq -n --arg s "$list" '$s')"; fi
  } > "$state/greeter.toml.tmp" || return
  mv -f "$state/greeter.toml.tmp" "$state/greeter.toml"
}

write || echo "smudgenix: couldn't write the login screen's scales, so it picks its own" >&2

exec "$session" "$@"
