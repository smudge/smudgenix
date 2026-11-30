# Each output's scale, as niri config (KDL), from `niri msg --json outputs`
# (or the same shape, made from sysfs: ./drm-outputs.sh).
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
#   format:
#     "greeter": the login screen's `[output].scales` instead
#       ("DP-1:1.5; eDP-1:1.875"), for ./greeter-session.sh.
#     "console": the text console's font (../console-font.sh), aiming for
#       the same density: Terminus ("ter-v24n") at the height closest to
#       16px (the kernel's own font) times the densest output's ideal scale,
#       at 80x25 or more. Or "" with no output of known size.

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

# Outputs of known size, with their mode and ideal (unrounded) scale.
def sized:
  to_entries
  | map(.value
    | mode as $mode
    | select($mode != null and .physical_size != null
        and .physical_size[0] > 0 and .physical_size[1] > 0)
    | . + { mode: $mode, ideal: ideal($mode) });

def scales:
  sized
  | map(. as $o
    | (exact($o.mode) | min_by(. - $o.ideal | fabs)) as $scale
    | select($scale != null)
    | . + { scale: $scale });

# Terminus's console sizes: [height, width].
def console:
  sized as $outputs
  | if $outputs == [] then "" else
      ($outputs | map(.ideal) | max) as $ideal
      | ($outputs | map(.mode.width) | min) as $width
      | ($outputs | map(.mode.height) | min) as $height
      | [[16, 8], [18, 10], [20, 10], [22, 11], [24, 12], [28, 14], [32, 16]]
      | map(select($width / .[1] >= 80 and $height / .[0] >= 25))
      | if . == [] then "" else min_by(.[0] - 16 * $ideal | fabs) | "ter-v\(.[0])n" end
    end;

($ARGS.named.vrr // false) as $vrr
| ($ARGS.named.format // "niri") as $format
| if $format == "greeter" then
    scales | map("\(.name):\(.scale)") | join("; ")
  elif $format == "console" then
    console
  else
    scales
    | map("output \(.name | tojson) {\n    scale \(.scale)\n"
      + (if $vrr and .vrr_supported then "    variable-refresh-rate on-demand=true\n" else "" end)
      + "}")
    | join("\n")
  end
