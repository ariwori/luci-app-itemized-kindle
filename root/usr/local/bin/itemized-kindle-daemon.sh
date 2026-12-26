#!/bin/sh
set -u

PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 022

SLEEP_PID=''

stop_daemon() {
    if [ -n "$SLEEP_PID" ]; then
        kill "$SLEEP_PID" 2>/dev/null || true
        wait "$SLEEP_PID" 2>/dev/null || true
    fi
    exit 0
}

trap stop_daemon TERM INT HUP

wait_interval() {
    sleep "$1" &
    SLEEP_PID=$!
    wait "$SLEEP_PID" 2>/dev/null || true
    SLEEP_PID=''
}

while true; do
    if /usr/local/bin/itemized-kindle-render.sh >/dev/null 2>&1; then
        INTERVAL="$(uci -q get itemized_kindle.board.refresh_interval 2>/dev/null || true)"
        case "$INTERVAL" in
            ''|*[!0-9]*) INTERVAL=1 ;;
        esac
        [ "$INTERVAL" -ge 1 ] || INTERVAL=1
        [ "$INTERVAL" -le 1440 ] || INTERVAL=1440
        wait_interval $((INTERVAL * 60))
    else
        # Keep retrying while the API/token is temporarily unavailable.
        wait_interval 60
    fi
done
