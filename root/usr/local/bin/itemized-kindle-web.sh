#!/bin/sh
set -u

PATH=/usr/sbin:/usr/bin:/sbin:/bin
umask 022

TEMPLATE=/usr/local/lib/itemized-kindle/nginx-itemized-kindle.conf
NGINX_CONF=/etc/nginx/conf.d/itemized-kindle.conf
UHTTPD_SECTION=itemized_kindle
UHTTPD_HOME=/srv/itemized-kindle-uhttpd
DATA_DIR=/srv/itemized-kindle
FLAG=/etc/itemized-kindle.disabled
LOCK=/var/lock/itemized-kindle-web.lock

NGINX_WANT_RELOAD=0
UHTTPD_CHANGED=0

log() {
    logger -t itemized-kindle-web "$*" 2>/dev/null || true
}

err() {
    echo "itemized-kindle-web: $*" >&2
    log "$*"
}

uci_get() {
    uci -q get "$1" 2>/dev/null || true
}

get_port() {
    _port="$(uci_get itemized_kindle.board.port)"
    case "$_port" in
        ''|*[!0-9]*) _port=8081 ;;
    esac
    if [ "$_port" -lt 1 ] || [ "$_port" -gt 65535 ]; then
        _port=8081
    fi
    printf '%s' "$_port"
}

get_mode() {
    _mode="$(uci_get itemized_kindle.board.web_backend)"
    case "$_mode" in
        auto|nginx|uhttpd) ;;
        *) _mode=auto ;;
    esac
    printf '%s' "$_mode"
}

nginx_present() { command -v nginx >/dev/null 2>&1; }
uhttpd_present() { command -v uhttpd >/dev/null 2>&1; }
nginx_up() { pgrep nginx >/dev/null 2>&1; }
uhttpd_up() { pgrep uhttpd >/dev/null 2>&1; }

firewall_manageable() {
    [ -f /etc/config/firewall ] && [ -x /etc/init.d/firewall ]
}

firewall_rule_exists() {
    uci -q get firewall.itemized_http_block >/dev/null 2>&1
}

# The reverse proxy config is the known Itemized HTTPS listener. Only when
# that proxy is absent/unreachable do we open the LAN-only direct HTTP port.
itemized_proxy_ok() {
    _itemized_proxy_port=''
    _itemized_proxy_scheme=''
    nginx_up || return 1
    [ -f /etc/nginx/conf.d/itemized.conf ] || return 1
    _proxy_line="$(grep -E '^[[:space:]]*listen[[:space:]]+[0-9][0-9]*' /etc/nginx/conf.d/itemized.conf 2>/dev/null | head -1)"
    _proxy_port="$(printf '%s\n' "$_proxy_line" | sed -n 's/^[[:space:]]*listen[[:space:]]*\([0-9][0-9]*\).*/\1/p')"
    [ -n "$_proxy_port" ] || return 1
    netstat -lnt 2>/dev/null | grep -q "[:.]$_proxy_port[[:space:]]" || return 1
    case "$_proxy_line" in
        *ssl*) _itemized_proxy_scheme=https ;;
        *) _itemized_proxy_scheme=http ;;
    esac
    _itemized_proxy_port="$_proxy_port"
    return 0
}

sync_itemized_firewall() {
    _proxy_ok="$1"
    firewall_manageable || return 0
    _fw_changed=0

    if [ "$_proxy_ok" = 1 ]; then
        if ! firewall_rule_exists; then
            uci -q delete firewall.itemized_http_block >/dev/null 2>&1 || true
            uci set firewall.itemized_http_block=rule || return 1
            uci set firewall.itemized_http_block.name=itemized_http_block || return 1
            uci set firewall.itemized_http_block.src=lan || return 1
            uci set firewall.itemized_http_block.proto=tcp || return 1
            uci set firewall.itemized_http_block.dest_port=8080 || return 1
            uci set firewall.itemized_http_block.target=DROP || return 1
            uci commit firewall || return 1
            _fw_changed=1
        fi
    else
        if firewall_rule_exists; then
            uci delete firewall.itemized_http_block || return 1
            uci commit firewall || return 1
            _fw_changed=1
        fi
    fi

    if [ "$_fw_changed" = 1 ]; then
        /etc/init.d/firewall reload >/dev/null 2>&1 || {
            err "failed to reload firewall"
            return 1
        }
    fi
    return 0
}

uhttpd_section_present() {
    uci -q get "uhttpd.$UHTTPD_SECTION" >/dev/null 2>&1
}

uhttpd_section_enabled() {
    [ "$(uci_get "uhttpd.$UHTTPD_SECTION.enabled")" = "1" ]
}

nginx_has_port() {
    [ -f "$NGINX_CONF" ] && grep -Eq "listen[[:space:]]+$PORT;" "$NGINX_CONF" 2>/dev/null
}

uhttpd_has_port() {
    _listen="$(uci_get "uhttpd.$UHTTPD_SECTION.listen_http")"
    case " $_listen " in
        *" 0.0.0.0:$PORT "*|*" $PORT "*) return 0 ;;
        *) return 1 ;;
    esac
}

nginx_ours() {
    nginx_up && nginx_has_port
}

uhttpd_ours() {
    uhttpd_up && uhttpd_section_enabled && uhttpd_has_port
}

port_owner() {
    _lines="$(netstat -lntp 2>/dev/null | awk -v p=":$PORT" '$4 ~ (p "$") {print}')"
    if [ -z "$_lines" ]; then
        echo free
        return
    fi

    _has_nginx=0
    _has_uhttpd=0
    _has_other=0

    # BusyBox netstat can report the Nginx master process as
    # "uci.conf -g d" instead of "nginx". Resolve the owning PID from the
    # listener line and use /proc/<pid>/comm, falling back to the displayed
    # program name only when the PID is unavailable.
    while IFS= read -r _line; do
        [ -n "$_line" ] || continue
        _pid="$(printf '%s\n' "$_line" | sed -n 's/.* \([0-9][0-9]*\)\/.*/\1/p')"
        _name=''
        if [ -n "$_pid" ] && [ -r "/proc/$_pid/comm" ]; then
            _name="$(cat "/proc/$_pid/comm" 2>/dev/null || true)"
        fi
        case "$_name" in
            nginx) _has_nginx=1; continue ;;
            uhttpd) _has_uhttpd=1; continue ;;
        esac
        case "$_line" in
            *nginx*) _has_nginx=1 ;;
            *uhttpd*) _has_uhttpd=1 ;;
            *) _has_other=1 ;;
        esac
    done <<EOF
$_lines
EOF

    if [ "$_has_nginx" = 1 ] && [ "$_has_uhttpd" = 1 ]; then
        echo other
    elif [ "$_has_other" = 1 ]; then
        echo other
    elif [ "$_has_nginx" = 1 ]; then
        echo nginx
    elif [ "$_has_uhttpd" = 1 ]; then
        echo uhttpd
    else
        echo other
    fi
}

detect_owner() {
    _owner="$(port_owner)"
    _nginx_ours=0
    _uhttpd_ours=0
    if [ "$_owner" = nginx ] && nginx_ours; then _nginx_ours=1; fi
    if [ "$_owner" = uhttpd ] && uhttpd_ours; then _uhttpd_ours=1; fi
}

choose_desired() {
    case "$MODE" in
        nginx)
            if nginx_present && nginx_up; then echo nginx; else echo none; fi
            ;;
        uhttpd)
            if uhttpd_present && uhttpd_up; then echo uhttpd; else echo none; fi
            ;;
        *)
            if nginx_present && nginx_up; then
                echo nginx
            elif uhttpd_present && uhttpd_up; then
                echo uhttpd
            else
                echo none
            fi
            ;;
    esac
}

sync_symlink() {
    mkdir -p "$UHTTPD_HOME" || return 1
    if [ -e "$FLAG" ]; then
        _target="$DATA_DIR/disabled.html"
    else
        _target="$DATA_DIR/index.html"
    fi
    if [ -L "$UHTTPD_HOME/index.html" ] && [ "$(readlink "$UHTTPD_HOME/index.html" 2>/dev/null || true)" = "$_target" ]; then
        return 0
    fi
    rm -f "$UHTTPD_HOME/index.html" || return 1
    ln -s "$_target" "$UHTTPD_HOME/index.html" || return 1
}

prepare_nginx() {
    NGINX_WANT_RELOAD=0
    [ -f "$TEMPLATE" ] || { err "missing $TEMPLATE"; return 1; }
    [ -d "$(dirname "$NGINX_CONF")" ] || { err "missing Nginx conf.d directory"; return 1; }

    _tmp="$(mktemp /tmp/itemized-nginx.XXXXXX)" || return 1
    if ! sed "s/__PORT__/$PORT/g" "$TEMPLATE" > "$_tmp"; then
        rm -f "$_tmp"
        err "failed to render Nginx configuration"
        return 1
    fi
    if grep -q '__PORT__' "$_tmp"; then
        rm -f "$_tmp"
        err "unreplaced port placeholder in Nginx template"
        return 1
    fi

    if [ -f "$NGINX_CONF" ] && cmp -s "$_tmp" "$NGINX_CONF"; then
        rm -f "$_tmp"
        return 0
    fi

    _backup=''
    if [ -f "$NGINX_CONF" ]; then
        _backup="$(mktemp /tmp/itemized-nginx-backup.XXXXXX)" || { rm -f "$_tmp"; return 1; }
        cp "$NGINX_CONF" "$_backup" || { rm -f "$_tmp" "$_backup"; return 1; }
    fi

    if ! cp "$_tmp" "$NGINX_CONF"; then
        rm -f "$_tmp" "$_backup"
        err "failed to write $NGINX_CONF"
        return 1
    fi
    rm -f "$_tmp"
    chmod 644 "$NGINX_CONF" 2>/dev/null || true

    if ! nginx -t -c /etc/nginx/uci.conf -g "daemon off;" >/dev/null 2>&1; then
        if [ -n "$_backup" ]; then
            cp "$_backup" "$NGINX_CONF"
        else
            rm -f "$NGINX_CONF"
        fi
        rm -f "$_backup"
        err "Nginx configuration test failed"
        return 1
    fi
    rm -f "$_backup"
    NGINX_WANT_RELOAD=1
    return 0
}

remove_nginx_conf() {
    if [ -f "$NGINX_CONF" ]; then
        rm -f "$NGINX_CONF"
        NGINX_WANT_RELOAD=1
    fi
}

reload_nginx() {
    if ! nginx_up; then
        return 0
    fi
    if ! /etc/init.d/nginx reload >/dev/null 2>&1; then
        err "failed to reload Nginx"
        return 1
    fi
    return 0
}

set_uhttpd_option() {
    _key="$1"
    _want="$2"
    _now="$(uci_get "uhttpd.$UHTTPD_SECTION.$_key")"
    if [ "$_now" != "$_want" ]; then
        uci set "uhttpd.$UHTTPD_SECTION.$_key=$_want" || return 1
        UHTTPD_CHANGED=1
    fi
    return 0
}

uhttpd_disable_if_present() {
    if ! uhttpd_section_present; then
        return 0
    fi
    UHTTPD_CHANGED=0
    set_uhttpd_option enabled 0 || return 1
    if [ "$UHTTPD_CHANGED" = 1 ]; then
        uci commit uhttpd || return 1
        if uhttpd_up; then
            /etc/init.d/uhttpd reload >/dev/null 2>&1 || err "failed to reload uhttpd"
        fi
    fi
    return 0
}

uhttpd_enable() {
    UHTTPD_CHANGED=0
    if ! uhttpd_section_present; then
        uci set "uhttpd.$UHTTPD_SECTION=uhttpd" || return 1
        UHTTPD_CHANGED=1
    fi
    set_uhttpd_option enabled 1 || return 1
    set_uhttpd_option home "$UHTTPD_HOME" || return 1
    set_uhttpd_option index_page index.html || return 1
    set_uhttpd_option listen_http "0.0.0.0:$PORT" || return 1
    set_uhttpd_option no_dirlists 1 || return 1
    set_uhttpd_option no_symlinks 0 || return 1
    set_uhttpd_option rfc1918_filter 1 || return 1

    if [ "$UHTTPD_CHANGED" = 1 ]; then
        uci commit uhttpd || return 1
        if uhttpd_up; then
            /etc/init.d/uhttpd reload >/dev/null 2>&1 || err "failed to reload uhttpd"
        fi
    fi
    return 0
}

wait_for_port_owner() {
    _want="$1"
    _i=0
    while [ "$_i" -lt 5 ]; do
        _owner="$(port_owner)"
        if [ "$_owner" = "$_want" ]; then
            if [ "$_want" = nginx ]; then
                nginx_ours && return 0
            elif [ "$_want" = uhttpd ]; then
                uhttpd_ours && return 0
            else
                return 0
            fi
        fi
        _i=$((_i + 1))
        sleep 1
    done
    return 1
}

do_status() {
    PORT="$(get_port)"
    MODE="$(get_mode)"
    _owner="$(port_owner)"
    _backend=none
    _conflict=0

    if [ "$_owner" = nginx ] && nginx_ours; then
        _backend=nginx
    elif [ "$_owner" = uhttpd ] && uhttpd_ours; then
        _backend=uhttpd
    elif [ "$_owner" != free ]; then
        _conflict=1
    fi

    _nginxp=0; nginx_present && _nginxp=1
    _nginxn=0; nginx_up && _nginxn=1
    _uhttpdp=0; uhttpd_present && _uhttpdp=1
    _uhttpdn=0; uhttpd_up && _uhttpdn=1
    _desired="$(choose_desired)"
    _proxy=0; itemized_proxy_ok && _proxy=1

    printf 'web_port=%s\n' "$PORT"
    printf 'web_mode=%s\n' "$MODE"
    printf 'web_desired=%s\n' "$_desired"
    printf 'web_backend=%s\n' "$_backend"
    printf 'web_port_owner=%s\n' "$_owner"
    printf 'web_conflict=%s\n' "$_conflict"
    printf 'web_nginx_present=%s\n' "$_nginxp"
    printf 'web_nginx_running=%s\n' "$_nginxn"
    printf 'web_uhttpd_present=%s\n' "$_uhttpdp"
    printf 'web_uhttpd_running=%s\n' "$_uhttpdn"
    printf 'web_proxy=%s\n' "$_proxy"
    printf 'web_proxy_port=%s\n' "$_itemized_proxy_port"
    printf 'web_proxy_scheme=%s\n' "$_itemized_proxy_scheme"
}

do_apply() {
    PORT="$(get_port)"
    MODE="$(get_mode)"
    _desired="$(choose_desired)"
    _owner="$(port_owner)"
    detect_owner

    _proxy=0
    itemized_proxy_ok && _proxy=1
    if ! sync_itemized_firewall "$_proxy"; then
        log "failed to synchronize direct Itemized HTTP firewall rule"
    fi

    # Never steal a port from an unrelated service. A backend is "ours"
    # only when its own configuration for this port is present/active.
    if [ "$_owner" != free ]; then
        if [ "$_owner" = nginx ] && [ "$_nginx_ours" != 1 ]; then
            err "port $PORT is occupied by another nginx service"
            return 1
        fi
        if [ "$_owner" = uhttpd ] && [ "$_uhttpd_ours" != 1 ]; then
            err "port $PORT is occupied by another uhttpd service"
            return 1
        fi
        if [ "$_owner" = other ]; then
            err "port $PORT is occupied by another service"
            return 1
        fi
    fi

    if ! sync_symlink; then
        err "failed to prepare $UHTTPD_HOME"
        return 1
    fi

    if [ "$_desired" = none ]; then
        err "no usable web server: nginx/uhttpd unavailable"
        return 1
    fi

    if [ "$_desired" = nginx ]; then
        if ! nginx_present; then
            err "nginx is not installed"
            return 1
        fi
        if ! prepare_nginx; then
            return 1
        fi

        if uhttpd_section_enabled; then
            uhttpd_disable_if_present || return 1
        fi

        if [ "$_owner" != nginx ] || [ "$NGINX_WANT_RELOAD" = 1 ]; then
            reload_nginx || return 1
        fi

        if ! wait_for_port_owner nginx; then
            err "nginx did not bind port $PORT"
            return 1
        fi
        return 0
    fi

    # uhttpd fallback
    if ! uhttpd_present; then
        err "uhttpd is not installed"
        return 1
    fi

    if [ "$_owner" = nginx ] || nginx_has_port; then
        remove_nginx_conf
        reload_nginx || return 1
    fi

    if ! uhttpd_enable; then
        return 1
    fi

    if ! wait_for_port_owner uhttpd; then
        err "uhttpd did not bind port $PORT"
        return 1
    fi
    return 0
}

case "${1:-apply}" in
    apply)
        mkdir -p "$(dirname "$LOCK")" 2>/dev/null || true
        exec 9>"$LOCK" || exit 1
        flock -n 9 || exit 0
        do_apply
        ;;
    status)
        do_status
        ;;
    *)
        echo "usage: $0 {apply|status}" >&2
        exit 2
        ;;
esac
