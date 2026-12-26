#!/bin/sh
set -eu

PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 022

: > /etc/itemized-kindle.disabled
chmod 644 /etc/itemized-kindle.disabled

# Keep the Nginx guard, uhttpd index symlink, and selected web backend in sync.
if [ -x /usr/local/bin/itemized-kindle-web.sh ]; then
    /usr/local/bin/itemized-kindle-web.sh apply >/dev/null 2>&1 || true
fi
