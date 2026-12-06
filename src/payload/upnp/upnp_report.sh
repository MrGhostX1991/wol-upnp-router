#!/bin/sh
# upnp_report.sh - UPnP 日报（每天 04:00）
# 汇总最近 24 小时的新映射与被拒申请，推送群晖 Chat，并清理 7 天前日志

BASE=__BASE__/upnp
LOG=$BASE/events.log
WHITE=$BASE/acl/whitelist
STATE=/tmp/upnp_watch
CHAT_URL=$(grep '^CHAT_URL=' __BASE__/pcdn_monitor.sh 2>/dev/null | head -1 | cut -d'"' -f2)
KEEP_DAYS=7
MAX_BYTES=2097152

mkdir -p "$STATE"

# 先裁剪 7 天前的记录
if [ -f "$LOG" ]; then
  cut=$(date -d "@$(( $(date +%s) - KEEP_DAYS * 86400 ))" '+%Y-%m-%d' 2>/dev/null)
  [ -n "$cut" ] && awk -v c="$cut" 'substr($0,2,10) >= c' "$LOG" > "$LOG.tmp" 2>/dev/null && mv "$LOG.tmp" "$LOG"
  size=$(wc -c < "$LOG" 2>/dev/null || echo 0)
  [ "$size" -gt "$MAX_BYTES" ] && tail -3000 "$LOG" > "$LOG.tmp" && mv "$LOG.tmp" "$LOG"
fi

yday=$(date -d "@$(( $(date +%s) - 86400 ))" '+%Y-%m-%d')
recent=$(awk -v d="$yday" 'substr($0,2,10) >= d' "$LOG" 2>/dev/null)

maps=$(echo "$recent" | grep -c '🟢 UPnP 新映射')
atts=$(echo "$recent" | grep -c '🛡 UPnP 申请')
ips=$(echo "$recent" | grep '🛡 UPnP 申请' | sed -n 's/.*申请：\([0-9.]*\).*/\1/p' | sort -u | wc -l)
top=$(echo "$recent" | grep '🛡 UPnP 申请' | sed -n 's/.*申请：\([0-9.]*\).*/\1/p' | sort | uniq -c | sort -rn | head -3 | awk '{printf "%s×%s ", $2, $1}')

cur=$(iptables -t nat -L MINIUPNPD -n 2>/dev/null | grep -c DNAT)
wl=$(wc -l < "$WHITE" 2>/dev/null | tr -d ' ')

if [ -f "$STATE/watch.pid" ] && kill -0 "$(cat "$STATE/watch.pid" 2>/dev/null)" 2>/dev/null; then
  watch="正常"
else
  watch="⚠️未运行"
fi

msg="📊 UPnP 日报 $(date '+%m-%d') ｜ 新增映射 ${maps:-0} 条 ｜ 被拒申请 ${atts:-0} 次 / ${ips:-0} 个 IP ｜ 当前映射 ${cur:-0} 条 ｜ 白名单 ${wl:-0} 台 ｜ 监控 $watch"
[ -n "$top" ] && msg="$msg ｜ 主要来源: $top"

echo "$msg"

if [ -n "$CHAT_URL" ]; then
  curl -s -m 15 -X POST "$CHAT_URL" --data-urlencode "payload={\"text\":\"$msg\"}" >/dev/null 2>&1
fi
