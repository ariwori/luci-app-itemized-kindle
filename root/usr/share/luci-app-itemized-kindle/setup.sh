#!/bin/sh
set -u

PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 022

mkdir -p /etc/itemized-kindle /srv/itemized-kindle /srv/itemized-kindle-uhttpd
chmod 700 /etc/itemized-kindle 2>/dev/null || true
rm -f /etc/itemized-kindle/token.new
rm -f /var/run/itemized-kindle.last-render

if [ ! -f /etc/config/itemized_kindle ]; then
    cat > /etc/config/itemized_kindle <<'EOF'
config board 'board'
	option api_url 'http://127.0.0.1:8080'
	option api_insecure '0'
	option port '8081'
	option web_backend 'auto'
	option refresh_interval '1'
EOF
    chmod 644 /etc/config/itemized_kindle
fi

changed=0
if ! uci -q get itemized_kindle.board >/dev/null 2>&1; then
    uci set itemized_kindle.board=board && changed=1
fi

set_default() {
    _key="$1"
    _value="$2"
    if ! uci -q get "itemized_kindle.board.$_key" >/dev/null 2>&1; then
        uci set "itemized_kindle.board.$_key=$_value" && changed=1
    fi
}

set_default api_url 'http://127.0.0.1:8080'
set_default api_insecure '0'
set_default port '8081'
set_default web_backend 'auto'
set_default refresh_interval '1'

if [ "$changed" = 1 ]; then
    uci commit itemized_kindle
fi

mkdir -p /etc/crontabs
[ -f /etc/crontabs/root ] || : > /etc/crontabs/root
TMP_CRON="$(mktemp /tmp/itemized-kindle-cron.XXXXXX)" || TMP_CRON=''
if [ -n "$TMP_CRON" ]; then
    grep -v 'itemized-kindle-render.sh' /etc/crontabs/root > "$TMP_CRON" || true
    chmod 600 "$TMP_CRON"
    mv "$TMP_CRON" /etc/crontabs/root
fi
if ! grep -Fq '/usr/local/bin/itemized-kindle-web.sh' /etc/crontabs/root; then
    printf '%s\n' '* * * * * /usr/local/bin/itemized-kindle-web.sh apply >/dev/null 2>&1' >> /etc/crontabs/root
fi

if [ -x /etc/init.d/cron ]; then
    /etc/init.d/cron enabled >/dev/null 2>&1 || /etc/init.d/cron enable >/dev/null 2>&1
    /etc/init.d/cron reload >/dev/null 2>&1 || /etc/init.d/cron restart >/dev/null 2>&1
fi

# Apply the web configuration and render when a token is already available.
# Both operations may legitimately fail (no web server, missing token, etc.).
if [ -x /usr/local/bin/itemized-kindle-web.sh ]; then
    /usr/local/bin/itemized-kindle-web.sh apply >/dev/null 2>&1 || \
        logger -t luci-app-itemized-kindle 'web backend apply failed; check the LuCI page' 2>/dev/null
fi

if [ -x /usr/local/bin/itemized-kindle-render.sh ] &&
   [ -s /etc/itemized-kindle/api-token ] &&
   [ ! -e /etc/itemized-kindle.disabled ]; then
    /usr/local/bin/itemized-kindle-render.sh >/dev/null 2>&1 || \
        logger -t luci-app-itemized-kindle 'initial board render failed; check API settings and token' 2>/dev/null
fi

if [ -x /etc/init.d/itemized-kindle ]; then
    /etc/init.d/itemized-kindle enable >/dev/null 2>&1 || true
    if [ -e /etc/itemized-kindle.disabled ]; then
        /etc/init.d/itemized-kindle stop >/dev/null 2>&1 || true
    else
        /etc/init.d/itemized-kindle restart >/dev/null 2>&1 || true
    fi
fi

exit 0
