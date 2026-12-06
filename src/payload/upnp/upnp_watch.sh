#!/bin/sh
# upnp_watch.sh - UPnP 申请/映射监控
# 运行状态放 /tmp（内存），事件日志放 U 盘；日志保留 7 天
# 用法: upnp_watch.sh [stop|status|trim]

BASE=__BASE__/upnp
STATE=/tmp/upnp_watch
LOG=$BASE/events.log
PID=$STATE/watch.pid
SEEN=$STATE/seen_attempts
RULES_PREV=$STATE/rules.prev
LEASES_PREV=$STATE/leases.prev
WHITE=$BASE/acl/whitelist
INTERVAL=${INTERVAL:-2}
ATTEMPT_TTL=${ATTEMPT_TTL:-1800}
KEEP_DAYS=${KEEP_DAYS:-7}
MAX_BYTES=2097152

mkdir -p "$STATE"

logline() { echo "[$(date '+%F %T')] $*" >> "$LOG"; }

trim_log() {
  [ -f "$LOG" ] || return 0
  cut=$(date -d "@$(( $(date +%s) - KEEP_DAYS * 86400 ))" '+%Y-%m-%d' 2>/dev/null)
  if [ -n "$cut" ]; then
    awk -v c="$cut" 'substr($0,2,10) >= c' "$LOG" > "$LOG.tmp" 2>/dev/null && mv "$LOG.tmp" "$LOG"
  fi
  size=$(wc -c < "$LOG" 2>/dev/null || echo 0)
  if [ "$size" -gt "$MAX_BYTES" ]; then
    tail -3000 "$LOG" > "$LOG.tmp" 2>/dev/null && mv "$LOG.tmp" "$LOG"
  fi
}

case "$1" in
  stop)
    if [ -f "$PID" ]; then
      p=$(cat "$PID" 2>/dev/null)
      [ -n "$p" ] && grep -q upnp_watch /proc/$p/cmdline 2>/dev/null && kill "$p" 2>/dev/null
      rm -f "$PID"
    fi
    echo "stopped"
    exit 0
    ;;
  status)
    if [ -f "$PID" ]; then
      p=$(cat "$PID" 2>/dev/null)
      if [ -n "$p" ] && kill -0 "$p" 2>/dev/null && grep -q upnp_watch /proc/$p/cmdline 2>/dev/null; then
        echo "running pid $p"
      else
        echo "stopped"
      fi
    else
      echo "stopped"
    fi
    exit 0
    ;;
  trim)
    trim_log
    echo "trimmed"
    exit 0
    ;;
esac

# 单实例
if [ -f "$PID" ]; then
  p=$(cat "$PID" 2>/dev/null)
  if [ -n "$p" ] && kill -0 "$p" 2>/dev/null && grep -q upnp_watch /proc/$p/cmdline 2>/dev/null; then
    exit 0
  fi
  rm -f "$PID"
fi
echo $$ > "$PID"
trap 'cur=$(cat "$PID" 2>/dev/null); [ "$cur" = "$$" ] && rm -f "$PID"' EXIT INT TERM

[ -f "$LOG" ] || : > "$LOG"
trim_log

# 初始化基线，避免把启动前的旧映射当成新事件
iptables -t nat -S MINIUPNPD 2>/dev/null | grep '^-A' | sort > "$RULES_PREV"
sort /tmp/upnp.leases 2>/dev/null > "$LEASES_PREV"
: > "$SEEN" 2>/dev/null

while true; do
  # 1) 新映射（租约）
  sort /tmp/upnp.leases 2>/dev/null > "$STATE/leases.now"
  newl=$(awk 'NR==FNR{o[$0]=1;next} !($0 in o)' "$LEASES_PREV" "$STATE/leases.now")
  if [ -n "$newl" ]; then
    echo "$newl" | while IFS= read -r l; do
      [ -n "$l" ] && logline "🟢 UPnP 新映射：$l"
    done
  fi
  mv "$STATE/leases.now" "$LEASES_PREV"

  # 2) 规则变化（仅记录）
  iptables -t nat -S MINIUPNPD 2>/dev/null | grep '^-A' | sort > "$STATE/rules.now"
  newr=$(awk 'NR==FNR{o[$0]=1;next} !($0 in o)' "$RULES_PREV" "$STATE/rules.now")
  [ -n "$newr" ] && echo "$newr" | while IFS= read -r r; do [ -n "$r" ] && logline "规则新增: $r"; done
  mv "$STATE/rules.now" "$RULES_PREV"

  # 3) 谁在申请：只看发往 __LAN_IP__:5351 的连接（TCP=UPnP，UDP=NAT-PMP）
  grep 'dport=5351' /proc/net/nf_conntrack 2>/dev/null \
    | sed -n 's/.*src=\(192\.168\.[0-9][0-9.]*\) dst=192\.168\.31\.1 sport=[0-9]* dport=5351.*/\1/p' \
    | grep -v '^192\.168\.31\.1$' \
    | sort -u > "$STATE/who.now"

  now=$(date +%s)
  while IFS= read -r ip; do
    [ -z "$ip" ] && continue
    grep -qx "$ip" "$WHITE" 2>/dev/null && continue
    last=$(awk -v ip="$ip" '$1==ip{print $2}' "$SEEN" 2>/dev/null | tail -1)
    if [ -z "$last" ] || [ $((now - last)) -gt $ATTEMPT_TTL ]; then
      case "$ip" in
        __GUEST_PREFIX__.*) logline "🛡 UPnP 申请：$ip（访客网络）" ;;
        *) logline "🛡 UPnP 申请：$ip" ;;
      esac
      grep -v "^$ip " "$SEEN" > "$SEEN.tmp" 2>/dev/null
      echo "$ip $now" >> "$SEEN.tmp"
      mv "$SEEN.tmp" "$SEEN"
    fi
  done < "$STATE/who.now"

  # 清理过期去重记录
  if [ -f "$SEEN" ]; then
    awk -v n="$now" -v t="$ATTEMPT_TTL" '$2 > n-t' "$SEEN" > "$SEEN.tmp" 2>/dev/null && mv "$SEEN.tmp" "$SEEN"
  fi

  sleep "$INTERVAL"
done
