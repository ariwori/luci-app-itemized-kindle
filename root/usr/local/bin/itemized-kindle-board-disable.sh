#!/bin/sh
set -eu

PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 022

: > /etc/itemized-kindle.disabled
chmod 644 /etc/itemized-kindle.disabled

# Stop the scheduled render service. The init script also refuses to start
# while the disabled flag is present.
if [ -x /etc/init.d/itemized-kindle ]; then
    /etc/init.d/itemized-kindle stop >/dev/null 2>&1 || true
fi

# Keep the Nginx guard, uhttpd index symlink, and selected web backend in sync.
if [ -x /usr/local/bin/itemized-kindle-web.sh ]; then
    /usr/local/bin/itemized-kindle-web.sh apply >/dev/null 2>&1 || true
fi
