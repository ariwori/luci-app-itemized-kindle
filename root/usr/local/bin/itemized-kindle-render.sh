#!/bin/sh
set -eu

PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 022

if [ -e /etc/itemized-kindle.disabled ]; then
    exit 0
fi

OUT="${ITEMIZED_KINDLE_OUT:-/srv/itemized-kindle/index.html}"
JQ_FILE="${ITEMIZED_KINDLE_JQ:-/usr/local/lib/itemized-kindle/render.jq}"
DATA_JQ="${ITEMIZED_KINDLE_DATA_JQ:-/usr/local/lib/itemized-kindle/data.jq}"

FORCE=0
if [ "${1:-}" = "--force" ]; then
    FORCE=1
fi

REFRESH_INTERVAL="$(uci -q get itemized_kindle.board.refresh_interval 2>/dev/null || true)"
case "$REFRESH_INTERVAL" in
    ''|*[!0-9]*) REFRESH_INTERVAL=1 ;;
esac
[ "$REFRESH_INTERVAL" -ge 1 ] || REFRESH_INTERVAL=1
[ "$REFRESH_INTERVAL" -le 1440 ] || REFRESH_INTERVAL=1440
REFRESH_SECONDS=$((REFRESH_INTERVAL * 60))

LAST_FILE=/var/run/itemized-kindle.last-render
SCHEDULE=0
[ "$OUT" = "/srv/itemized-kindle/index.html" ] && SCHEDULE=1

if [ "$SCHEDULE" = 1 ] && [ "$FORCE" != 1 ]; then
    NOW="$(date +%s)"
    LAST="$(cat "$LAST_FILE" 2>/dev/null || true)"
    case "$LAST" in
        ''|*[!0-9]*) LAST=0 ;;
    esac
    if [ "$LAST" -gt "$NOW" ]; then
        LAST=0
    fi
    if [ "$LAST" -gt 0 ] && [ $((NOW - LAST)) -lt "$REFRESH_SECONDS" ]; then
        exit 0
    fi
fi

DATE="$(date '+%Y-%m-%d')"
TIME="$(date '+%H:%M')"

log() {
    echo "itemized-kindle: $*" >&2
    logger -t itemized-kindle "$*" 2>/dev/null || true
}

fail() {
    log "$*"
    exit 1
}

API_URL="${ITEMIZED_API_URL:-$(uci -q get itemized_kindle.board.api_url 2>/dev/null || true)}"
[ -n "$API_URL" ] || API_URL='http://127.0.0.1:8080'
API_URL="${API_URL%/}"

API_INSECURE="${ITEMIZED_API_INSECURE:-$(uci -q get itemized_kindle.board.api_insecure 2>/dev/null || true)}"
case "$API_INSECURE" in
    1|true|yes) API_INSECURE=1 ;;
    *) API_INSECURE=0 ;;
esac

TOKEN_FILE="${ITEMIZED_API_TOKEN_FILE:-/etc/itemized-kindle/api-token}"
API_TOKEN="${ITEMIZED_API_TOKEN:-}"
if [ -z "$API_TOKEN" ] && [ -r "$TOKEN_FILE" ]; then
    API_TOKEN="$(tr -d '\r\n' < "$TOKEN_FILE")"
fi
[ -n "$API_TOKEN" ] || fail "Itemized API token is not configured in $TOKEN_FILE"

LOCATION_ID="$(uci -q get itemized_kindle.board.location 2>/dev/null || true)"
case "$LOCATION_ID" in
    ''|*[!0-9]*) LOCATION_ID='' ;;
esac

api_curl() {
    if [ "$API_INSECURE" = '1' ]; then
        curl -k "$@"
    else
        curl "$@"
    fi
}

mkdir -p "$(dirname "$OUT")"
TMP_DIR="$(mktemp -d /tmp/itemized-kindle.XXXXXX)" || fail "cannot create temporary directory"
TMP_HTML="${OUT}.tmp.$$"
trap 'rm -rf "$TMP_DIR"; rm -f "$TMP_HTML"' EXIT HUP INT TERM

LOCS="$TMP_DIR/locations.json"
ITEMS="$TMP_DIR/items.json"

api_curl -fsS --connect-timeout 5 --max-time 20 \
    -H "Authorization: Bearer $API_TOKEN" \
    -H 'Accept: application/json' \
    "$API_URL/api/locations" -o "$LOCS" \
    || fail "failed to fetch locations from Itemized API ($API_URL)"

api_curl -fsS --connect-timeout 5 --max-time 20 \
    -H "Authorization: Bearer $API_TOKEN" \
    -H 'Accept: application/json' \
    "$API_URL/api/items?status=in_stock" -o "$ITEMS" \
    || fail "failed to fetch items from Itemized API ($API_URL)"

jq -e '.locations | type == "array"' "$LOCS" >/dev/null 2>&1 \
    || fail "unexpected response from Itemized locations API"
jq -e '.items | type == "array"' "$ITEMS" >/dev/null 2>&1 \
    || fail "unexpected response from Itemized items API"

RENDER_DATA="$(jq -n \
    --slurpfile locations "$LOCS" \
    --slurpfile items "$ITEMS" \
    --arg root "$LOCATION_ID" \
    --arg today "$DATE" \
    -f "$DATA_JQ")" \
    || fail "failed to group Itemized API data"

ROOT_ID="$(printf '%s' "$RENDER_DATA" | jq -r '.root_id // empty')"
[ -n "$ROOT_ID" ] || log "selected board location not found; rendering an empty board"
TITLE="$(printf '%s' "$RENDER_DATA" | jq -r '.title // "冰箱看板"')"
JSON="$(printf '%s' "$RENDER_DATA" | jq -c '.rows // []')"

printf '%s' "$JSON" \
    | jq -r \
        --arg date "$DATE" \
        --arg updated "$TIME" \
        --arg title "$TITLE" \
        --arg refresh_seconds "$REFRESH_SECONDS" \
        --arg interval_minutes "$REFRESH_INTERVAL" \
        -f "$JQ_FILE" \
    > "$TMP_HTML" \
    || fail "failed to render board HTML"

mv -f "$TMP_HTML" "$OUT"

if [ "$SCHEDULE" = 1 ]; then
    printf '%s\n' "$(date +%s)" > "$LAST_FILE" 2>/dev/null || true
fi
