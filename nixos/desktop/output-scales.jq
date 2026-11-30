# Each output's scale, as niri config (KDL), from `niri msg --json outputs`
# (or the same shape, made from sysfs: ./greeter-outputs.sh).
#
# niri, given no scale, aims for a density (as Mutter does): 135 DPI under
# 20", 110 at 20" and over. It then rounds to a quarter (2880x1920 at
# 13.5": 1.879, so 2). Here, it's the closest scale that divides the mode
# into whole logical pixels (1.875: 1536x1024), so nothing's resampled
# unevenly. Outputs without a known size, or with no such scale from 1 to 4,
# are left to niri.
#
# Optional named args:
#   vrr (JSON bool): also ask for variable refresh rate (on demand: games'
#     window rules turn it on), where the output supports it.
#   format "greeter": the login screen's `[output].scales` instead
#     ("DP-1:1.5; eDP-1:1.875"), for ./output-scales.nix's greeter session.

# The preferred mode, which niri uses for outputs whose mode isn't set in its
# config (and only those use these blocks), rather than the current one: a
# mode set with `niri msg output` lasts only until outputs' config changes,
# as writing these does, so a scale for it would outlast it.
def mode:
  (.modes | map(select(.is_preferred)) + .)[0];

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

def scales:
  to_entries
  | map(.value
    | mode as $mode
    | select($mode != null and .physical_size != null
        and .physical_size[0] > 0 and .physical_size[1] > 0)
    | ideal($mode) as $ideal
    | (exact($mode) | min_by(. - $ideal | fabs)) as $scale
    | select($scale != null)
    | . + { scale: $scale });

($ARGS.named.vrr // false) as $vrr
| if ($ARGS.named.format // "niri") == "greeter" then
    scales | map("\(.name):\(.scale)") | join("; ")
  else
    scales
    | map("output \(.name | tojson) {\n    scale \(.scale)\n"
      + (if $vrr and .vrr_supported then "    variable-refresh-rate on-demand=true\n" else "" end)
      + "}")
    | join("\n")
  end
