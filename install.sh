#!/bin/sh
set -eu

ROUTER="${1:-root@192.168.50.2}"
ROOT="$(CDPATH= cd -- "$(dirname -- "$0")" && pwd)"

tar -C "$ROOT/htdocs" -cf - luci-static | ssh "$ROUTER" 'tar -x -o -f - -C /www'
tar -C "$ROOT/root" -cf - . | ssh "$ROUTER" 'tar -x -o -f - -C /'

ssh "$ROUTER" 'sh -s' <<'REMOTE'
set -eu

chown root:root \
    /www/luci-static/resources/view/itemized-kindle.js \
    /usr/share/luci/menu.d/luci-app-itemized-kindle.json \
    /usr/share/rpcd/acl.d/luci-app-itemized-kindle.json \
    /usr/share/luci-app-itemized-kindle/setup.sh \
    /etc/init.d/itemized-kindle \
    /usr/local/bin/itemized-kindle-render.sh \
    /usr/local/bin/itemized-kindle-web.sh \
    /usr/local/bin/itemized-kindle-status.sh \
    /usr/local/bin/itemized-kindle-locations.sh \
    /usr/local/bin/itemized-kindle-pair-start.sh \
    /usr/local/bin/itemized-kindle-pair-poll.sh \
    /usr/local/bin/itemized-kindle-board-enable.sh \
    /usr/local/bin/itemized-kindle-board-disable.sh \
    /usr/local/bin/itemized-kindle-board-port.sh \
    /usr/local/bin/itemized-kindle-board-token.sh \
    /usr/local/bin/itemized-kindle-daemon.sh \
    /usr/local/lib/itemized-kindle/luci-api.sh \
    /usr/local/lib/itemized-kindle/data.jq \
    /usr/local/lib/itemized-kindle/render.jq \
    /usr/local/lib/itemized-kindle/nginx-itemized-kindle.conf \
    /srv/itemized-kindle/disabled.html

chown root:root \
    /usr/share/luci-app-itemized-kindle \
    /usr/local/lib/itemized-kindle \
    /srv/itemized-kindle

chmod 644 \
    /www/luci-static/resources/view/itemized-kindle.js \
    /usr/share/luci/menu.d/luci-app-itemized-kindle.json \
    /usr/share/rpcd/acl.d/luci-app-itemized-kindle.json \
    /usr/local/lib/itemized-kindle/luci-api.sh \
    /usr/local/lib/itemized-kindle/data.jq \
    /usr/local/lib/itemized-kindle/render.jq \
    /usr/local/lib/itemized-kindle/nginx-itemized-kindle.conf \
    /srv/itemized-kindle/disabled.html

chmod 755 \
    /usr/share/luci-app-itemized-kindle/setup.sh \
    /etc/init.d/itemized-kindle \
    /usr/local/bin/itemized-kindle-render.sh \
    /usr/local/bin/itemized-kindle-web.sh \
    /usr/local/bin/itemized-kindle-status.sh \
    /usr/local/bin/itemized-kindle-locations.sh \
    /usr/local/bin/itemized-kindle-pair-start.sh \
    /usr/local/bin/itemized-kindle-pair-poll.sh \
    /usr/local/bin/itemized-kindle-board-enable.sh \
    /usr/local/bin/itemized-kindle-board-disable.sh \
    /usr/local/bin/itemized-kindle-board-port.sh \
    /usr/local/bin/itemized-kindle-board-token.sh \
    /usr/local/bin/itemized-kindle-daemon.sh

/usr/share/luci-app-itemized-kindle/setup.sh
rm -f /tmp/luci-indexcache*
rm -rf /tmp/luci-modulecache/
/etc/init.d/rpcd reload
REMOTE

echo "Installed. The new menu is 服务 → Itemized 看板; log out and back in if it is missing."
