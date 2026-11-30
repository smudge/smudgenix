# Apps' last widths: niri's event stream in (JSON lines, plus
# ./window-widths.sh's own {"Outputs": <niri msg --json outputs>}, before the
# stream and after anything that can change them), what to do out:
#
#   set <window id> <percent>    (a window that just opened: its app's last width)
#   save <JSON>                  (apps' last widths, {<app-id>: <proportion>},
#                                whenever one changes)
#
# Only for apps that remember ($config: {default, remember: {<app-id>: bool}},
# ./niri-kdl.nix's windowsJSON), and only tiled windows: their columns' widths,
# as proportions of their outputs (as niri works them out, with $gaps; within
# a hundredth of one of $presets, that), not while fullscreen. A new window
# opened into a column with others keeps that column's width.
#
#   jq -rn --unbuffered --argjson config … --argjson saved … \
#     --argjson gaps 12 --argjson presets '[0.5]' -f window-widths.jq

def remembers($app): $app != null and ($config.remember[$app] | if . == null then $config.default end);

def abs: if . < 0 then -. else . end;
def near($a; $b): ($a - $b | abs) < 0.005;

# A tiled window's column's proportion of its output, or null.
def proportion($win):
  (.outputs[.workspaces[$win.ws | tostring] // ""] // null) as $out
  | if $out == null or $win.col == null or $win.tile == null then null
    else $win.tile as [$w, $h]
    | if $w >= $out.width - 0.5 and $h >= $out.height - 0.5 then null # (fullscreen)
      else (($w + $gaps) / ($out.width - $gaps) | if . > 1 then 1 end) as $p
      | first(($presets[] | select(. - $p | abs < 0.01)), ($p * 100000 | round) / 100000)
      end
    end;

def percent: (. * 100000 | round) / 1000 | tostring;

# What's known of a window: app, ws, and where it is: col and row (null when
# floating), and tile (its tile's size).
def place($layout): ($layout.pos_in_scrolling_layout // [null, null]) as [$col, $row]
  | {$col, $row, tile: $layout.tile_size};
def window($w): {app: $w.app_id, ws: $w.workspace_id} + place($w.layout);

# Its width now: its app's last width, if it remembers (unless it's being
# set to that, and hasn't settled there yet).
def record($id):
  .windows[$id] as $win
  | proportion($win) as $p
  | if $p == null or ($win.opened | not) or (remembers($win.app) | not) then .
    elif $win.pending != null then
      if near($p; $win.pending) or $win.waited >= 5 then .windows[$id] |= del(.pending, .waited)
      else .windows[$id].waited += 1 end
    elif .saved[$win.app] == $p then .
    else .saved[$win.app] = $p | .out += ["save \(.saved | tojson)"] end;

# A window that's opened (or first has an app-id): its app's last width, if
# it remembers one, and it's at the top of its column (so not one opened into
# another's).
def opened($id):
  .windows[$id] as $win
  | .windows[$id].opened = true
  | (.saved[$win.app] // null) as $last
  | proportion($win) as $p
  | if (remembers($win.app) | not) or $last == null or $p == null or near($p; $last) or $win.row != 1
    then .
    else .windows[$id] += {pending: $last, waited: 0} | .out += ["set \($id) \($last | percent)"] end;

def step($e):
  if $e.Outputs then
    .outputs = ($e.Outputs | with_entries(select(.value.logical != null) | .value = .value.logical))
  elif $e.WorkspacesChanged then
    .workspaces = ([$e.WorkspacesChanged.workspaces[] | {key: (.id | tostring), value: .output}] | from_entries)
  elif $e.WindowsChanged then
    # (All of them, as when the stream starts: any it didn't know of were
    # open already.)
    .windows as $known
    | .windows = ([$e.WindowsChanged.windows[] | (.id | tostring) as $id
        | {key: $id, value: (($known[$id] // {opened: (.app_id != null)}) + window(.))}] | from_entries)
  elif $e.WindowOpenedOrChanged then
    $e.WindowOpenedOrChanged.window as $w | ($w.id | tostring) as $id
    | .windows[$id] = ((.windows[$id] // {opened: false}) + window($w))
    | if .windows[$id].opened or $w.app_id == null then record($id) else opened($id) end
  elif $e.WindowLayoutsChanged then
    reduce $e.WindowLayoutsChanged.changes[] as [$n, $layout] (.;
      ($n | tostring) as $id
      | if .windows[$id] == null then . else .windows[$id] += place($layout) | record($id) end)
  elif $e.WindowClosed then
    del(.windows[$e.WindowClosed.id | tostring])
  else . end;

foreach inputs as $e ({windows: {}, workspaces: {}, outputs: {}, saved: $saved};
  .out = [] | step($e);
  .out[])
