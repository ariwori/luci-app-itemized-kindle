#!/bin/sh
set -eu

PATH=/usr/sbin:/usr/bin:/sbin:/bin
FLAG=/etc/itemized-kindle.disabled
WEB=/usr/local/bin/itemized-kindle-web.sh
SERVICE=/etc/init.d/itemized-kindle

restore_disabled() {
    umask 022
    : > "$FLAG"
    chmod 644 "$FLAG"
    [ -x "$SERVICE" ] && "$SERVICE" stop >/dev/null 2>&1 || true
    [ -x "$WEB" ] && "$WEB" apply >/dev/null 2>&1 || true
    exit 1
}

rm -f "$FLAG"

if [ -x "$WEB" ] && ! "$WEB" apply; then
    restore_disabled
fi

if ! /usr/local/bin/itemized-kindle-render.sh; then
    restore_disabled
fi

if [ -x "$SERVICE" ]; then
    "$SERVICE" enable >/dev/null 2>&1 || true
    if ! "$SERVICE" start >/dev/null 2>&1; then
        restore_disabled
    fi
fi
