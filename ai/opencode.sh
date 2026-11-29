# opencode, using the server of the `opencode` user service (see
# ../nixos/ai.nix), where there is one: otherwise, opencode starts its own,
# with this terminal's environment (and so with its access to the desktop),
# for every agent it runs. Elsewhere, it's just opencode. Its own servers run
# with smudgenix's config, $config (its plugins; see ./opencode-config.nix),
# over the user's, as the service does.
#
#   opencode service start|stop|restart   the service (and any other server)

unit=opencode.service

ctl() { command systemctl --user "$@"; }

# opencode, with a server of its own.
own() {
  export OPENCODE_CONFIG="${OPENCODE_CONFIG:-$config}"
  exec "$opencode" "$@"
}

if ! command -v systemctl >/dev/null || ! ctl cat "$unit" &>/dev/null; then
  own "$@"
fi

# Explicitly a server of its own.
for arg in "$@"; do
  case "$arg" in --standalone | --server | --server=*) own "$@" ;; esac
done

start() {
  ctl start "$unit" 2>/dev/null && return
  if [ "$("$opencode" service status 2>/dev/null)" != stopped ]; then
    echo "opencode: another server is running, outside $unit (with this desktop's access); replace it with \`opencode service restart\`" >&2
  else
    echo "opencode: $unit didn't start; see \`journalctl --user -u $unit\`" >&2
  fi
  return 1
}

stop() {
  ctl stop "$unit"
  # (And any other server.)
  "$opencode" service stop >/dev/null
}

case "${1:-}" in
  serve) own "$@" ;;
  service)
    case "${2:-}" in
      start) start; exit ;;
      stop) stop; exit ;;
      restart) stop; start; exit ;;
      *) exec "$opencode" "$@" ;;
    esac
    ;;
esac

# (If the service didn't start, opencode uses whatever server is running, or
# starts its own.)
start || own "$@"
exec "$opencode" "$@"
