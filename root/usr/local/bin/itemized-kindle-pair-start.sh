#!/bin/sh
set -eu

PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
. /usr/local/lib/itemized-kindle/luci-api.sh

API_URL="$(ik_api_url)"
STATE="$ITEMIZED_KINDLE_PAIR_STATE"

mkdir -p /etc/itemized-kindle
chmod 700 /etc/itemized-kindle

TMP="$(mktemp "${STATE}.start.XXXXXX")"
TMP_OUT=''
cleanup() {
    rm -f "$TMP"
    [ -z "$TMP_OUT" ] || rm -f "$TMP_OUT"
}
trap cleanup EXIT HUP INT TERM

ik_api_curl -fsS --connect-timeout 5 --max-time 10 -X POST \
    -H 'Content-Type: application/json' \
    -d '{"client_name":"Kindle 冰箱看板"}' \
    "$API_URL/api/auth/pairing" > "$TMP" || {
        echo "failed to start Itemized pairing at $API_URL" >&2
        exit 1
    }

jq -e '(.user_code // "") != "" and (.poll_secret // "") != "" and (.verification_path // "") != ""' \
    "$TMP" >/dev/null 2>&1 || {
        echo "unexpected response from Itemized pairing API" >&2
        exit 1
    }

TMP_OUT="$(mktemp "${STATE}.state.XXXXXX")"
jq --arg api_url "$API_URL" --arg insecure "$(ik_api_insecure)" '
    . + {_api_url: $api_url, _api_insecure: $insecure}
' "$TMP" > "$TMP_OUT"
chmod 600 "$TMP_OUT"
mv -f "$TMP_OUT" "$STATE"
TMP_OUT=''

jq -r '
    "user_code=" + (.user_code // ""),
    "verification_path=" + (.verification_path // ""),
    "expires_in=" + ((.expires_in // 300) | tostring),
    "interval=" + ((.interval // 2) | tostring)
' "$STATE"
