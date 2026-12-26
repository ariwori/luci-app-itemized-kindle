#!/bin/sh
set -eu

PATH=/usr/sbin:/usr/bin:/sbin:/bin
FLAG=/etc/itemized-kindle.disabled
WEB=/usr/local/bin/itemized-kindle-web.sh

rm -f "$FLAG"

if [ -x "$WEB" ] && ! "$WEB" apply; then
    umask 022
    : > "$FLAG"
    chmod 644 "$FLAG"
    "$WEB" apply >/dev/null 2>&1 || true
    exit 1
fi

if ! /usr/local/bin/itemized-kindle-render.sh --force; then
    umask 022
    : > "$FLAG"
    chmod 644 "$FLAG"
    [ -x "$WEB" ] && "$WEB" apply >/dev/null 2>&1 || true
    exit 1
fi
