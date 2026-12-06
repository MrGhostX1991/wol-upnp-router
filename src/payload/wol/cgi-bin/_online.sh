#!/bin/sh
# 设备在线历史记录
# 每台设备一个文件: __BASE__/wol/online/<MAC>
# 文件内容: 第1行 state(0/1), 第2行 last_seen, 第3行 prev_seen

WOL_ONLINE_DIR=${WOL_ONLINE_DIR:-__BASE__/wol/online}
mkdir -p "$WOL_ONLINE_DIR" 2>/dev/null

online_key() {
    echo "$1" | tr 'a-f' 'A-F' | tr ':-' '__'
}

online_path() {
    echo "$WOL_ONLINE_DIR/$(online_key "$1")"
}

online_read() {
    ONLINE_STATE=0
    ONLINE_LAST=""
    ONLINE_PREV=""
    _f=$(online_path "$1")
    [ -f "$_f" ] || return 0
    ONLINE_STATE=$(sed -n '1p' "$_f" 2>/dev/null)
    ONLINE_LAST=$(sed -n '2p' "$_f" 2>/dev/null)
    ONLINE_PREV=$(sed -n '3p' "$_f" 2>/dev/null)
    case "$ONLINE_STATE" in
        0|1) ;;
        *) ONLINE_STATE=0 ;;
    esac
    case "$ONLINE_LAST" in
        ""|*[!0-9]*) ONLINE_LAST="" ;;
    esac
    case "$ONLINE_PREV" in
        ""|*[!0-9]*) ONLINE_PREV="" ;;
    esac
    return 0
}

online_write() {
    _f=$(online_path "$1")
    mkdir -p "$WOL_ONLINE_DIR" 2>/dev/null
    printf '%s\n%s\n%s\n' "$ONLINE_STATE" "$ONLINE_LAST" "$ONLINE_PREV" > "$_f.tmp.$$" 2>/dev/null \
        && mv -f "$_f.tmp.$$" "$_f" 2>/dev/null
}

# online_record <MAC> <true|false|1|0>
# 设备在线时更新最近在线时间；离线再上线时把上一次的最近在线时间移入 prev。
# 为避免频繁写 flash，最近在线时间最多每 60 秒刷新一次。
online_record() {
    _mac="$1"
    _online="$2"
    [ -z "$_mac" ] && return 0

    _lock="/tmp/.wol_online_$(online_key "$_mac").lock"
    _i=0
    while ! mkdir "$_lock" 2>/dev/null; do
        _i=$((_i + 1))
        [ "$_i" -ge 10 ] && break
        sleep 1
    done

    online_read "$_mac"
    _now=$(date +%s)
    _changed=0
    if [ "$_online" = "1" ] || [ "$_online" = "true" ]; then
        if [ "$ONLINE_STATE" != "1" ]; then
            ONLINE_PREV="$ONLINE_LAST"
            ONLINE_LAST="$_now"
            ONLINE_STATE=1
            _changed=1
        elif [ -z "$ONLINE_LAST" ]; then
            ONLINE_LAST="$_now"
            _changed=1
        else
            _age=$((_now - ONLINE_LAST))
            if [ "$_age" -ge 60 ]; then
                ONLINE_LAST="$_now"
                _changed=1
            fi
        fi
    else
        if [ "$ONLINE_STATE" != "0" ]; then
            ONLINE_STATE=0
            _changed=1
        fi
    fi

    [ "$_changed" = "1" ] && online_write "$_mac"
    rmdir "$_lock" 2>/dev/null
    return 0
}

# 输出 JSON 字段（last/prev 为 0 表示暂无记录）
online_json_fields() {
    online_read "$1"
    printf '"last_online":%s,"prev_online":%s' "${ONLINE_LAST:-0}" "${ONLINE_PREV:-0}"
}
