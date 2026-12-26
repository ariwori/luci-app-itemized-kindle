#!/bin/sh
set -eu

PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077

TEMP_FILE=/etc/itemized-kindle/token.new
TOKEN_FILE=/etc/itemized-kindle/api-token

. /usr/local/lib/itemized-kindle/luci-api.sh

mkdir -p /etc/itemized-kindle
chmod 700 /etc/itemized-kindle

if [ ! -f "$TEMP_FILE" ]; then
    echo "itemized-kindle-board-token: missing token input" >&2
    exit 1
fi

SIZE="$(wc -c < "$TEMP_FILE" 2>/dev/null || echo 0)"
if [ "$SIZE" -le 0 ] || [ "$SIZE" -gt 4096 ]; then
    rm -f "$TEMP_FILE"
    echo "itemized-kindle-board-token: invalid token size" >&2
    exit 1
fi

TOKEN="$(tr -d '\r\n' < "$TEMP_FILE")"
rm -f "$TEMP_FILE"

if [ -z "$TOKEN" ]; then
    echo "itemized-kindle-board-token: token is empty" >&2
    exit 1
fi

if printf '%s' "$TOKEN" | grep -q '[[:space:]]'; then
    echo "itemized-kindle-board-token: token contains whitespace" >&2
    exit 1
fi

NEW_FILE="$(mktemp /etc/itemized-kindle/api-token.XXXXXX)"
printf '%s\n' "$TOKEN" > "$NEW_FILE"
chmod 600 "$NEW_FILE"
mv -f "$NEW_FILE" "$TOKEN_FILE"

# A manual token replaces any in-progress browser pairing.
rm -f "$ITEMIZED_KINDLE_PAIR_STATE"
