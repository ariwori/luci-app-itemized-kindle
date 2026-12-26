#!/bin/sh
set -eu

PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 077
. /usr/local/lib/itemized-kindle/luci-api.sh

STATE="$ITEMIZED_KINDLE_PAIR_STATE"

if [ ! -s "$STATE" ]; then
    echo "status=missing"
    exit 0
fi

SECRET="$(jq -r '.poll_secret // empty' "$STATE" 2>/dev/null || true)"
[ -n "$SECRET" ] || {
    rm -f "$STATE"
    echo "status=missing"
    exit 0
}

API_URL="$(jq -r '._api_url // empty' "$STATE" 2>/dev/null || true)"
[ -n "$API_URL" ] || API_URL="$(ik_api_url)"

INSECURE="$(jq -r '._api_insecure // empty' "$STATE" 2>/dev/null || true)"
[ -n "$INSECURE" ] || INSECURE="$(ik_api_insecure)"

ITEMIZED_API_URL="$API_URL"
ITEMIZED_API_INSECURE="$INSECURE"

TMP_RESP="$(mktemp /tmp/itemized-kindle-pair.XXXXXX)"
TMP_TOKEN=''
cleanup() {
    rm -f "$TMP_RESP"
    [ -z "$TMP_TOKEN" ] || rm -f "$TMP_TOKEN"
}
trap cleanup EXIT HUP INT TERM

BODY="$(jq -cn --arg s "$SECRET" '{poll_secret:$s}')"

HTTP="$(ik_api_curl -sS --connect-timeout 5 --max-time 10 -o "$TMP_RESP" -w '%{http_code}' \
    -X POST \
    -H 'Content-Type: application/json' \
    --data-binary "$BODY" \
    "$API_URL/api/auth/pairing/poll")" || {
        echo "status=error"
        echo "message=Itemized API request failed"
        exit 0
    }

case "$HTTP" in
    200)
        ;;
    401|404)
        rm -f "$STATE"
        echo "status=expired"
        exit 0
        ;;
    429)
        echo "status=error"
        echo "message=Itemized API rate limited"
        exit 0
        ;;
    *)
        echo "status=error"
        echo "message=Itemized API returned HTTP $HTTP"
        exit 0
        ;;
esac

STATUS="$(jq -r '.status // empty' "$TMP_RESP" 2>/dev/null || true)"
case "$STATUS" in
    pending|approving)
        echo "status=$STATUS"
        ;;
    denied)
        rm -f "$STATE"
        echo "status=denied"
        ;;
    approved)
        TOKEN="$(jq -r '.token // empty' "$TMP_RESP" 2>/dev/null || true)"
        if [ -z "$TOKEN" ]; then
            echo "status=error"
            echo "message=Itemized approved the request without returning a token"
            exit 0
        fi
        TOKEN_FILE="$(ik_api_token_file)"
        mkdir -p "$(dirname "$TOKEN_FILE")"
        chmod 700 "$(dirname "$TOKEN_FILE")"
        TMP_TOKEN="$(mktemp "${TOKEN_FILE}.tmp.XXXXXX")"
        printf '%s\n' "$TOKEN" > "$TMP_TOKEN"
        chmod 600 "$TMP_TOKEN"
        mv -f "$TMP_TOKEN" "$TOKEN_FILE"
        TMP_TOKEN=''
        rm -f "$STATE"
        echo "status=approved"
        ;;
    *)
        echo "status=error"
        echo "message=unexpected pairing status"
        ;;
esac
