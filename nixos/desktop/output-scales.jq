# Each output's scale, as niri config (KDL), from `niri msg --json outputs`.
#
# niri, given no scale, aims for a density (as Mutter does): 135 DPI under
# 20", 110 at 20" and over. It then rounds to a quarter (2880x1920 at
# 13.5": 1.879, so 2). Here, it's the closest scale that divides the mode
# into whole logical pixels (1.875: 1536x1024), so nothing's resampled
# unevenly. Outputs without a known size, or with no such scale from 1 to 4,
# are left to niri.
#
# $vrr: also ask for variable refresh rate (on demand: games' window rules
# turn it on), where the output supports it.

def mode:
  if .current_mode != null then .modes[.current_mode]
  else (.modes | map(select(.is_preferred)) + .)[0] end;

def ideal($mode):
  ((.physical_size[0] | . * .) + (.physical_size[1] | . * .) | sqrt / 25.4) as $inches
  | (($mode.width | . * .) + ($mode.height | . * .) | sqrt / $inches)
    / (if $inches < 20 then 135 else 110 end);

# Scales are N/120 (all Wayland's fractional-scale protocol can represent).
def exact($mode):
  [range(120; 481)
   | select(($mode.width * 120) % . == 0 and ($mode.height * 120) % . == 0)
   | select(($mode.width * 120 / .) * ($mode.height * 120 / .) >= 800 * 480)
   | . / 120];

to_entries
| map(.value
  | mode as $mode
  | select($mode != null and .physical_size != null
      and .physical_size[0] > 0 and .physical_size[1] > 0)
  | ideal($mode) as $ideal
  | (exact($mode) | min_by(. - $ideal | fabs)) as $scale
  | select($scale != null)
  | "output \(.name | tojson) {\n    scale \($scale)\n"
    + (if $vrr and .vrr_supported then "    variable-refresh-rate on-demand=true\n" else "" end)
    + "}")
| join("\n")
