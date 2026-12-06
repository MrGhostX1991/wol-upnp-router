#!/bin/sh
# ============================================================
# 一键安装：WOL 插件 / UPnP 控制台 / 访客 WiFi 定时 / PCDN 监控
#
# 特点：
#   - 自动识别 U 盘挂载点，确认后再写入
#   - 运行时由你输入账号、密码、可选的 Chat webhook
#   - 脚本内不含任何账号、密码、域名、IP、密钥
#   - 所有组件文件放在 U 盘，路由器内部只写必要配置与 cron
#
# 用法：
#   sh install.sh          正式安装
#   sh install.sh --dry    演练（写到 /tmp/wol_install_test，不动服务和 cron）
# ============================================================

DRY=0
[ "${1:-}" = "--dry" ] && DRY=1

say()  { printf '%s\n' "$*"; }
ask()  { printf '%s' "$*"; }

PAYLOAD_B64="
__PAYLOAD_B64__
"

# ---------------- 工具函数 ----------------
valid_ip() {
    echo "$1" | grep -qE '^([0-9]{1,3}\.){3}[0-9]{1,3}$'
}

valid_time() {
    echo "$1" | grep -qE '^([01][0-9]|2[0-3]):[0-5][0-9]$'
}

read_secret() {
    if [ -t 0 ]; then stty -echo 2>/dev/null; fi
    read -r _INPUT
    if [ -t 0 ]; then stty echo 2>/dev/null; echo; fi
}

gen_secret() {
    head -c 64 /dev/urandom 2>/dev/null | base64 | tr -dc "A-Z2-7" | cut -c1-32
}

lan_ip() {
    ip=$(uci -q get network.lan.ipaddr 2>/dev/null)
    [ -z "$ip" ] && ip=$(ip -4 addr show br-lan 2>/dev/null | sed -n 's/.*inet \([0-9.]*\)\/.*/\1/p' | head -1)
    [ -z "$ip" ] && ip="192.168.1.1"
    echo "$ip"
}

lan_esc() {
    echo "$1" | awk -F. '{ printf "%s%%.%s%%.%s%%", $1, $2, $3 }'
}

subnet() {
    echo "$1" | awk -F. '{ printf "%s.%s.%s", $1, $2, $3 }'
}

# ---------------- 1. 找 U 盘 ----------------
USB=""
if [ "$DRY" = "1" ]; then
    BASE=/tmp/wol_install_test
    say "演练模式：目标目录 $BASE（不写 U 盘、不动服务）"
else
    while [ -z "$USB" ]; do
        say ""
        say "请先把 U 盘插到路由器上（已插好就直接回车）。"
        ask "回车开始扫描 U 盘..."
        read -r _
        list=""
        for d in /mnt/usb-*; do
            [ -d "$d" ] || continue
            mount | grep -q " on $d " || continue
            touch "$d/.wtest.$$" 2>/dev/null || continue
            rm -f "$d/.wtest.$$"
            list="$list $d"
        done
        set -- $list
        n=$#
        if [ "$n" -eq 0 ]; then
            say "没有检测到可写的 U 盘，请插好后再试。"
            continue
        elif [ "$n" -eq 1 ]; then
            USB=$1
        else
            say "检测到多个 U 盘："
            i=0
            for d in $list; do i=$((i+1)); say "  $i) $d"; done
            ask "请选择编号: "
            read -r pick
            case "$pick" in
                ''|*[!0-9]*) say "输入无效"; continue ;;
            esac
            i=0
            for d in $list; do i=$((i+1)); [ "$i" = "$pick" ] && USB=$d; done
            [ -z "$USB" ] && { say "编号不存在"; continue; }
        fi

        say ""
        say "将使用 U 盘：$USB"
        df -h "$USB" | tail -1
        ask "确认使用这个 U 盘？[y/N]: "
        read -r ok
        case "$ok" in y|Y) ;; *) USB=""; say "已取消，重新扫描。";; esac
    done
    BASE="$USB/router_bots"
fi

# ---------------- 2. 交互输入 ----------------
say ""
say "=============================="
say "  账号与安全"
say "=============================="

USER=""
while [ -z "$USER" ]; do
    ask "网页登录用户名（不能包含冒号）: "
    read -r USER
    case "$USER" in *:*) say "用户名不能包含 ':'"; USER="";; esac
done

PASS=""
while [ -z "$PASS" ]; do
    ask "密码（至少 4 位，不能包含冒号）: "
    read_secret; PASS="$_INPUT"
    ask "再输入一次: "
    read_secret
    [ "$PASS" != "$_INPUT" ] && { say "两次输入不一致"; PASS=""; continue; }
    case "$PASS" in *:*) say "密码不能包含 ':'"; PASS="";; esac
    [ ${#PASS} -lt 4 ] && { say "密码太短"; PASS=""; }
done

say ""
say "=============================="
say "  可选配置"
say "=============================="
say "群晖 Chat webhook 地址（直接回车跳过，不影响功能）"
ask "Chat URL: "
read -r CHAT

GS="07:00"; GE="22:00"
ask "访客 WiFi 开放开始时间 [$GS]: "
read -r t; [ -n "$t" ] && GS="$t"
ask "访客 WiFi 开放结束时间 [$GE]: "
read -r t; [ -n "$t" ] && GE="$t"
valid_time "$GS" || GS="07:00"
valid_time "$GE" || GE="22:00"

say ""
say "UPnP 白名单：只允许这些 IP 申请端口映射（空格或逗号分隔，回车=全部拒绝）"
ask "白名单 IP: "
read -r WL_RAW

EXISTING=0
[ -f "$BASE/wol/httpd.conf" ] && EXISTING=1

# ---------------- 3. 最终确认 ----------------
LAN_IP=$(lan_ip)
LAN_PREFIX=$(subnet "$LAN_IP")
GUEST_IP=$(uci -q get network.guest.ipaddr 2>/dev/null)
[ -z "$GUEST_IP" ] && GUEST_IP="10.10.10.1"
GUEST_PREFIX=$(subnet "$GUEST_IP")

say ""
say "=============================="
say "  安装摘要"
say "=============================="
say "目标目录 : $BASE"
say "路由器 IP: $LAN_IP"
say "用户名   : $USER"
say "密码     : ********"
say "Chat     : $([ -n "$CHAT" ] && echo '已配置' || echo '未配置')"
say "访客时段 : $GS - $GE"
say "UPnP 白名单: ${WL_RAW:-（空，全部拒绝）}"
[ "$EXISTING" = "1" ] && say "注意   : 检测到已有安装，账号/2FA/设备列表/白名单会保留"
say ""
ask "确认安装？[y/N]: "
read -r ok
case "$ok" in y|Y) ;; *) say "已取消"; exit 1;; esac

# ---------------- 4. 解包与渲染 ----------------
mkdir -p "$BASE" 2>/dev/null
say "正在写入文件到 $BASE ..."
echo "$PAYLOAD_B64" | base64 -d | tar -xzf - -C "$BASE" 2>/dev/null || {
    say "解包失败，请确认 U 盘可写"; exit 1
}

WL2G=$(uci -q get wireless.guest_2G.ifname 2>/dev/null); [ -z "$WL2G" ] && WL2G="wl14"
WL5G=$(uci -q get wireless.guest_5G.ifname 2>/dev/null); [ -z "$WL5G" ] && WL5G="wl15"
SOCK2G="/var/run/hostapd-$(uci -q get wireless.guest_2G.device 2>/dev/null || echo wifi0)"
SOCK5G="/var/run/hostapd-$(uci -q get wireless.guest_5G.device 2>/dev/null || echo wifi1)"
LAN_ESC=$(lan_esc "$LAN_IP")
GUEST_ESC=$(lan_esc "$GUEST_IP")
CHAT_ESC=$(printf '%s' "$CHAT" | sed 's/[&#\\]/\\&/g')

for f in $(find "$BASE" -type f ! -name '*.png' 2>/dev/null); do
    sed -i \
        -e "s#__BASE__#$BASE#g" \
        -e "s#__LAN_IP__#$LAN_IP#g" \
        -e "s#__LAN_ESC__#$LAN_ESC#g" \
        -e "s#__LAN_BROADCAST__#$(subnet "$LAN_IP").255#g" \
        -e "s#__GUEST_PREFIX__#$GUEST_PREFIX#g" \
        -e "s#__GUEST_ESC__#$GUEST_ESC#g" \
        -e "s#__WL2G__#$WL2G#g" \
        -e "s#__WL5G__#$WL5G#g" \
        -e "s#__SOCK2G__#$SOCK2G#g" \
        -e "s#__SOCK5G__#$SOCK5G#g" \
        -e "s#__GUEST_START__#$GS#g" \
        -e "s#__GUEST_END__#$GE#g" \
        "$f" 2>/dev/null
    sed -i "s#__CHAT_URL__#$CHAT_ESC#g" "$f" 2>/dev/null
done

mkdir -p "$BASE/wol/online" "$BASE/upnp/acl" "$BASE/upnp/backup" "$BASE/guest"
: > "$BASE/upnp/events.log" 2>/dev/null
: > "$BASE/upnp/acl/blacklist" 2>/dev/null

# 2FA 密钥（已有则保留，避免锁死）
if [ ! -f "$BASE/wol/2fa_secret" ]; then
    gen_secret > "$BASE/wol/2fa_secret"
    chmod 600 "$BASE/wol/2fa_secret"
fi
SECRET=$(cat "$BASE/wol/2fa_secret" 2>/dev/null)

# Basic 认证（已有则保留）
if [ ! -f "$BASE/wol/httpd.conf" ]; then
    printf '/:%s:%s\n' "$USER" "$PASS" > "$BASE/wol/httpd.conf"
    chmod 600 "$BASE/wol/httpd.conf"
fi

[ -f "$BASE/wol/devices.txt" ] || : > "$BASE/wol/devices.txt"
[ -f "$BASE/wol/wake_history.txt" ] || : > "$BASE/wol/wake_history.txt"

# UPnP 白名单（已有则保留）
touch "$BASE/upnp/acl/whitelist"
if [ ! -s "$BASE/upnp/acl/whitelist" ] && [ -n "$WL_RAW" ]; then
    echo "$WL_RAW" | tr ',' ' ' | tr ' ' '\n' | while IFS= read -r ip; do
        [ -z "$ip" ] && continue
        valid_ip "$ip" && echo "$ip" >> "$BASE/upnp/acl/whitelist"
    done
fi

chmod +x "$BASE"/wol/start.sh "$BASE"/wol/online_track.sh \
         "$BASE"/upnp/upnp_watch.sh "$BASE"/upnp/upnp_report.sh "$BASE"/upnp/www_start.sh \
         "$BASE"/upnp/upnp_ctl "$BASE"/guest/guest_wifi.sh "$BASE"/pcdn_monitor.sh \
         "$BASE"/wol/cgi-bin/* "$BASE"/upnp/www/cgi-bin/* 2>/dev/null

# ---------------- 5. UPnP 配置 ----------------
if [ "$DRY" = "0" ]; then
    [ -f /etc/config/upnpd ] && cp -a /etc/config/upnpd "$BASE/upnp/backup/upnpd.orig.bak"
    {
        echo "config upnpd 'config'"
        echo "	option enable_natpmp '1'"
        echo "	option secure_mode '1'"
        echo "	option log_output '1'"
        echo "	option download '1024'"
        echo "	option upload '512'"
        echo "	option external_iface 'wan'"
        echo "	option internal_iface 'lan'"
        echo "	option port '5351'"
        echo "	option upnp_lease_file '/tmp/upnp.leases'"
        echo ""
        while IFS= read -r ip; do
            [ -z "$ip" ] && continue
            echo "config perm_rule"
            echo "	option action 'allow'"
            echo "	option ext_ports '1024-65535'"
            echo "	option int_addr '$ip/32'"
            echo "	option int_ports '1-65535'"
            echo "	option comment 'Allowed: $ip'"
            echo ""
        done < "$BASE/upnp/acl/whitelist"
        echo "config perm_rule"
        echo "	option action 'deny'"
        echo "	option ext_ports '0-65535'"
        echo "	option int_addr '0.0.0.0/0'"
        echo "	option int_ports '0-65535'"
        echo "	option comment 'Default deny'"
    } > /etc/config/upnpd
    /etc/init.d/miniupnpd enable 2>/dev/null
    /etc/init.d/miniupnpd restart >/dev/null 2>&1
fi

# ---------------- 6. cron ----------------
add_cron() {
    grep -qF "$1" /etc/crontabs/root 2>/dev/null || echo "$1" >> /etc/crontabs/root
}

if [ "$DRY" = "0" ]; then
    add_cron "* * * * * $BASE/wol/start.sh >/dev/null 2>&1"
    add_cron "*/5 * * * * $BASE/wol/online_track.sh >/dev/null 2>&1"
    add_cron "* * * * * $BASE/upnp/upnp_watch.sh >/dev/null 2>&1"
    add_cron "0 4 * * * $BASE/upnp/upnp_report.sh >/dev/null 2>&1"
    add_cron "* * * * * $BASE/upnp/www_start.sh >/dev/null 2>&1"
    add_cron "* * * * * $BASE/guest/guest_wifi.sh >/dev/null 2>&1"
    add_cron "0 5 * * * $BASE/pcdn_monitor.sh >/dev/null 2>&1"
    /etc/init.d/cron restart >/dev/null 2>&1

    # ---------------- 7. 启动服务 ----------------
    "$BASE/wol/start.sh"
    "$BASE/upnp/www_start.sh"
    start-stop-daemon -S -b -x "$BASE/upnp/upnp_watch.sh" 2>/dev/null
    "$BASE/guest/guest_wifi.sh" check >/dev/null 2>&1
fi

# ---------------- 8. 完成 ----------------
say ""
say "=============================="
say "  安装完成"
say "=============================="
say "目录     : $BASE"
say "WOL 页面 : http://$LAN_IP:8081/"
say "UPnP 页面: http://$LAN_IP:8083/"
say "用户名   : $USER"
say "2FA 密钥 : $SECRET"
say "（请把 2FA 密钥添加到验证器，例如 Google Authenticator）"
say ""
say "访客 WiFi: 每天 $GS - $GE 开放（2.4G/5G）"
say "UPnP     : 白名单 $(wc -l < "$BASE/upnp/acl/whitelist") 台，其他默认拒绝"
[ -n "$CHAT" ] && say "Chat 日报: 每天 04:00 推送 UPnP 汇总，05:00 推送 PCDN 流量"
[ -z "$CHAT" ] && say "Chat     : 未配置，UPnP/PCDN 不会推送"
say ""
say "如需修改账号密码，编辑 $BASE/wol/httpd.conf"
say "如需修改 2FA 密钥，编辑 $BASE/wol/2fa_secret"
