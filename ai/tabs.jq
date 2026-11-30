# smx ai's tabs: OpenCode's TUI tabs (its tabs.json, in), as an smx.tabs (out):
# for each project's folder, the sessions in its project window's tabs, in
# order. $roots: for each folder tabs.json has that's there, its project's
# folder (see root_of in ./smx-ai.sh).
#
# Only a project's own folder's tabs count: that's where its window's TUI
# starts (and those are the tabs it opens with). A TUI started anywhere else
# (a subfolder, another checkout) isn't in the project's window, and the tabs
# OpenCode keeps for it would show there, but you couldn't see them or close
# them from it.
{type: "smx.tabs", tabs: (reduce ((.cwd // {}) | to_entries[]) as $e ({};
    if $roots[$e.key] != $e.key then . else .[$e.key] += [$e.value.tabs[]? | {id: .sessionID, title}] end)
  | with_entries(select(.value != [])))}
