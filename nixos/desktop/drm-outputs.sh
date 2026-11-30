# The connected displays, from sysfs ($1, or /sys/class/drm), as JSON in the
# shape of `niri msg --json outputs` (just what ./output-scales.jq reads), for
# what starts without a compositor to ask: the login screen
# (./greeter-session.sh) and text consoles (../console-font.sh).
#
# Each one's mode is the preferred one (the kernel lists it first), or
# $MODE_WIDTH x $MODE_HEIGHT where offered (the greeter's [output] width and
# height). Its size is EDID's, in cm (bytes 21 and 22), as the kernel tells
# compositors (and so niri) in mm.

drm=${1:-/sys/class/drm}
mode_width=${MODE_WIDTH:-}
mode_height=${MODE_HEIGHT:-}

for status in "$drm"/card*-*/status; do
  [ -e "$status" ] || continue
  dir=${status%/status}
  [ "$(cat "$status")" = connected ] || continue
  name=${dir##*/}
  name=${name#card*-}

  mapfile -t modes < "$dir/modes"
  [ "${#modes[@]}" -gt 0 ] || continue  # (no usable mode yet)
  mode=${modes[0]}
  if [ -n "$mode_width" ]; then
    for m in "${modes[@]}"; do
      if [ "$m" = "${mode_width}x${mode_height}" ]; then mode=$m; break; fi
    done
  fi
  width=${mode%%x*}
  height=${mode#*x}
  height=${height%%[!0-9]*}  # (e.g. 1920x1080i)

  cm_width='' cm_height=''
  read -r cm_width cm_height < <(od -An -tu1 -j21 -N2 "$dir/edid" 2>/dev/null) || true

  jq -n --arg name "$name" --argjson width "$width" --argjson height "$height" \
    --argjson w "${cm_width:-0}" --argjson h "${cm_height:-0}" '{
      ($name): {
        name: $name,
        physical_size: (if $w > 0 and $h > 0 then [$w * 10, $h * 10] else null end),
        modes: [{ width: $width, height: $height, is_preferred: true }],
        current_mode: 0
      }
    }'
done | jq -s 'add // {}'
