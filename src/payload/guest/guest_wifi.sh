#!/bin/sh
# guest_wifi.sh - 访客 WiFi 定时开关（2.4G + 5G）
# 默认开放时段 07:00-22:00，可用环境变量覆盖: START=07:00 END=22:00
# 用法: guest_wifi.sh [check|on|off|status]

BASE=__BASE__/guest
LOG=$BASE/guest.log
STATE=/tmp/guest_wifi.state
START=${START:-__GUEST_START__}
END=${END:-__GUEST_END__}

# ifname + hostapd 控制套接字目录
WL2G=__WL2G__
WL5G=__WL5G__
SOCK2G=__SOCK2G__
SOCK5G=__SOCK5G__

mkdir -p "$BASE"

logline() { echo "[$(date '+%F %T')] $*" >> "$LOG"; }

rotate() {
  [ -f "$LOG" ] || return 0
  [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -gt 65536 ] || return 0
  tail -200 "$LOG" > "$LOG.tmp" 2>/dev/null && mv "$LOG.tmp" "$LOG"
}

state_of() {
  hostapd_cli -p "$2" -i "$1" status 2>/dev/null | sed -n 's/^state=//p'
}

set_if() {
  # $1=ifname $2=sock $3=enable|disable
  hostapd_cli -p "$2" -i "$1" "$3" >/dev/null 2>&1
}

set_both() {
  want="$1"
  changed=""
  for pair in "$WL2G|$SOCK2G" "$WL5G|$SOCK5G"; do
    ifc=${pair%%|*}
    sock=${pair#*|}
    cur=$(state_of "$ifc" "$sock")
    [ -z "$cur" ] && continue
    if [ "$want" = "enable" ] && [ "$cur" != "ENABLED" ]; then
      set_if "$ifc" "$sock" enable
      changed="$changed $ifc"
    elif [ "$want" = "disable" ] && [ "$cur" = "ENABLED" ]; then
      set_if "$ifc" "$sock" disable
      changed="$changed $ifc"
    fi
  done
  if [ -n "$changed" ]; then
    logline "访客 WiFi -> $want ($changed )"
  fi
}

in_window() {
  now=$(date +%H%M)
  s=$(echo "$START" | tr -d ':')
  e=$(echo "$END" | tr -d ':')
  awk -v n="$now" -v s="$s" -v e="$e" 'BEGIN { exit !(n + 0 >= s + 0 && n + 0 < e + 0) }'
}

apply() {
  if in_window; then set_both enable; else set_both disable; fi
  echo "window $START-$END, now $(date +%H:%M)"
}

case "$1" in
  on)   set_both enable;  echo "guest wifi on" ;;
  off)  set_both disable; echo "guest wifi off" ;;
  status)
    echo "wl14 $(state_of $WL2G $SOCK2G)"
    echo "wl15 $(state_of $WL5G $SOCK5G)"
    echo "window $START-$END, now $(date +%H:%M)"
    ;;
  check|"") apply ;;
  *) echo "用法: $0 [check|on|off|status]"; exit 1 ;;
esac

rotate
