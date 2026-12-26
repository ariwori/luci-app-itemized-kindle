#!/bin/sh
set -u

PATH=/usr/sbin:/usr/bin:/sbin:/bin
. /usr/local/lib/itemized-kindle/luci-api.sh

PAGE=/srv/itemized-kindle/index.html
CRONTAB=/etc/crontabs/root
FLAG=/etc/itemized-kindle.disabled
WEB_SCRIPT=/usr/local/bin/itemized-kindle-web.sh

PORT="$(uci -q get itemized_kindle.board.port 2>/dev/null || true)"
case "$PORT" in
    ''|*[!0-9]*) PORT=8081 ;;
esac

REFRESH_INTERVAL="$(uci -q get itemized_kindle.board.refresh_interval 2>/dev/null || true)"
case "$REFRESH_INTERVAL" in
    ''|*[!0-9]*) REFRESH_INTERVAL=1 ;;
esac
[ "$REFRESH_INTERVAL" -ge 1 ] || REFRESH_INTERVAL=1
[ "$REFRESH_INTERVAL" -le 1440 ] || REFRESH_INTERVAL=1440

exists=0
updated=''
cronjob=0
crond=0
nginx=0
api=0
token=0
enabled=1
refresh_service=0

if [ -e "$FLAG" ]; then
    enabled=0
fi

if [ -x /etc/init.d/itemized-kindle ] &&
   /etc/init.d/itemized-kindle running >/dev/null 2>&1; then
    refresh_service=1
fi

if [ -f "$PAGE" ]; then
    exists=1
    updated="$(date -r "$PAGE" '+%Y-%m-%d %H:%M:%S' 2>/dev/null || true)"
fi

if grep -Eq '^[[:space:]]*\* \* \* \* \* .*itemized-kindle-render\.sh' "$CRONTAB" 2>/dev/null; then
    cronjob=1
fi

if pgrep crond >/dev/null 2>&1; then
    crond=1
fi

if netstat -lnt 2>/dev/null | grep -q "[:.]$PORT[[:space:]]"; then
    nginx=1
fi

API_TOKEN_VALUE=''
if API_TOKEN_VALUE="$(ik_api_token 2>/dev/null)"; then
    token=1
    if ik_api_curl -fsS --connect-timeout 3 --max-time 5 -o /dev/null \
        -H "Authorization: Bearer $API_TOKEN_VALUE" \
        -H 'Accept: application/json' \
        "$(ik_api_url)/api/locations"; then
        api=1
    fi
fi

printf 'exists=%s\nupdated=%s\ncronjob=%s\ncrond=%s\nnginx=%s\napi=%s\ntoken=%s\nenabled=%s\nrefresh_interval=%s\nrefresh_service=%s\n' \
    "$exists" "$updated" "$cronjob" "$crond" "$nginx" "$api" "$token" "$enabled" "$REFRESH_INTERVAL" "$refresh_service"

if [ -x "$WEB_SCRIPT" ]; then
    "$WEB_SCRIPT" status 2>/dev/null || true
fi
