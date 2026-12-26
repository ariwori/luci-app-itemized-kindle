# Shared Itemized API configuration helpers for the LuCI scripts.
# This file is sourced by root-only scripts; it must not be executed directly.

ITEMIZED_KINDLE_DEFAULT_API_URL='http://127.0.0.1:8080'
ITEMIZED_KINDLE_DEFAULT_TOKEN_FILE='/etc/itemized-kindle/api-token'
ITEMIZED_KINDLE_PAIR_STATE='/etc/itemized-kindle/pairing.json'

ik_api_url() {
    _ik_url="${ITEMIZED_API_URL:-$(uci -q get itemized_kindle.board.api_url 2>/dev/null || true)}"
    [ -n "$_ik_url" ] || _ik_url="$ITEMIZED_KINDLE_DEFAULT_API_URL"
    printf '%s' "${_ik_url%/}"
}

ik_api_insecure() {
    case "${ITEMIZED_API_INSECURE:-$(uci -q get itemized_kindle.board.api_insecure 2>/dev/null || true)}" in
        1|true|yes) printf '1' ;;
        *) printf '0' ;;
    esac
}

ik_api_token_file() {
    printf '%s' "${ITEMIZED_API_TOKEN_FILE:-$ITEMIZED_KINDLE_DEFAULT_TOKEN_FILE}"
}

ik_api_token() {
    if [ -n "${ITEMIZED_API_TOKEN:-}" ]; then
        printf '%s' "$ITEMIZED_API_TOKEN"
        return 0
    fi

    _ik_file="$(ik_api_token_file)"
    [ -r "$_ik_file" ] || return 1
    _ik_token="$(tr -d '\r\n' < "$_ik_file")"
    [ -n "$_ik_token" ] || return 1
    printf '%s' "$_ik_token"
}

ik_api_curl() {
    if [ "$(ik_api_insecure)" = '1' ]; then
        curl -k "$@"
    else
        curl "$@"
    fi
}

ik_log() {
    logger -t itemized-kindle "$*" 2>/dev/null || true
}
