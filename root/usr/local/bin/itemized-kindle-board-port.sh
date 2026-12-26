#!/bin/sh
set -eu

PATH=/usr/sbin:/usr/bin:/sbin:/bin
NEW="${1:-}"
OLD="${2:-}"
WEB=/usr/local/bin/itemized-kindle-web.sh

case "$NEW" in
    ''|*[!0-9]*) echo "itemized-kindle-board-port: invalid new port" >&2; exit 2 ;;
esac
case "$OLD" in
    ''|*[!0-9]*) echo "itemized-kindle-board-port: invalid old port" >&2; exit 2 ;;
esac
if [ "$NEW" -lt 1 ] || [ "$NEW" -gt 65535 ] || [ "$OLD" -lt 1 ] || [ "$OLD" -gt 65535 ]; then
    echo "itemized-kindle-board-port: port out of range" >&2
    exit 2
fi
if [ "$NEW" = "$OLD" ]; then
    exit 0
fi

# The helper commits only when the LuCI page has not staged other changes yet;
# the page saves those after the port switch succeeds.
uci set itemized_kindle.board.port="$NEW"
uci commit itemized_kindle

if "$WEB" apply; then
    exit 0
fi

uci set itemized_kindle.board.port="$OLD"
uci commit itemized_kindle
if ! "$WEB" apply >/dev/null 2>&1; then
    echo "itemized-kindle-board-port: also failed to restore port $OLD" >&2
fi
exit 1
