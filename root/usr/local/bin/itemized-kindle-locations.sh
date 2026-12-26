#!/bin/sh
set -eu

PATH=/usr/sbin:/usr/bin:/sbin:/bin
. /usr/local/lib/itemized-kindle/luci-api.sh

API_URL="$(ik_api_url)"
TOKEN="$(ik_api_token)" || {
    echo "Itemized API token is not configured" >&2
    exit 1
}

JSON="$(ik_api_curl -fsS --connect-timeout 5 --max-time 15 \
    -H "Authorization: Bearer $TOKEN" \
    -H 'Accept: application/json' \
    "$API_URL/api/locations")" || exit 1

printf '%s\n' "$JSON" | jq -c '
    [ .locations[]? | {id, name, is_freezer, path: (.hierarchy_name // .name)} ]
    | sort_by([ ((.path // "") | ascii_downcase), .id ])
'
