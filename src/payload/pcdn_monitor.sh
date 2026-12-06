#!/bin/sh
# PCDN 监控：每天记录各 STA 流量，检测异常上传，推送到群晖 Chat
BASE=__BASE__/pcdn
STATS_DIR=$BASE/stats
ALERT_LOG=$BASE/monitor.log
THRESHOLD=$((1 * 1024 * 1024 * 1024))   # 日上传 > 1GB 告警
KEEP_DAYS=7                            # 只保留最近 7 天的统计
CHAT_URL="__CHAT_URL__"
mkdir -p "$STATS_DIR"

TODAY=$(date +%Y%m%d)
CUR="$STATS_DIR/$TODAY.txt"
PREV=$(ls "$STATS_DIR"/[0-9]*.txt 2>/dev/null | grep -v "$TODAY" | tail -1)
NOW=$(date '+%Y-%m-%d %H:%M:%S')
HOST=$(cat /proc/sys/kernel/hostname 2>/dev/null || echo "router")

collect() {
  for grp in wifi1 wifi0; do
    for ifc in wl0 wl1 wl2 wl4 wl5 wl7 wl13 wl16 wl17; do
      hostapd_cli -p /var/run/hostapd-$grp -i $ifc all_sta 2>/dev/null | awk -v IF=$ifc '
        /^[0-9a-f]{2}:/ {mac=$0; rx=""; tx=""}
        /rx_bytes=/ {rx=$0; sub("rx_bytes=","",rx)}
        /tx_bytes=/ {tx=$0; sub("tx_bytes=","",tx); if (mac != "") {printf "%s %s %s %s\n", mac, IF, rx, tx; mac=""}}'
    done
  done
}

collect > "$CUR"
COUNT=$(wc -l < "$CUR" 2>/dev/null | tr -d ' ')
echo "[$NOW] 记录 $COUNT 个设备" >> "$ALERT_LOG"

# 清理旧统计（保留最近 KEEP_DAYS 天）
find "$STATS_DIR" -name '[0-9]*.txt' -mtime +$KEEP_DAYS -delete 2>/dev/null

# 日志轮转（超过 2MB 截断保留最后 500 行）
if [ -f "$ALERT_LOG" ]; then
  SIZE=$(wc -c < "$ALERT_LOG" 2>/dev/null | tr -d ' ')
  if [ "${SIZE:-0}" -gt 2097152 ]; then
    tail -500 "$ALERT_LOG" > "$ALERT_LOG.tmp" && mv "$ALERT_LOG.tmp" "$ALERT_LOG"
  fi
fi

# 与昨日数据对比，异常上传推送到 Chat
if [ -n "$PREV" ] && [ -f "$PREV" ]; then
  while read -r mac ifc rx tx; do
    [ -z "$mac" ] && continue
    PRX=$(grep "^$mac " "$PREV" 2>/dev/null | awk '{print $3}' | head -1)
    [ -z "$PRX" ] && continue
    DELTA=$((rx - PRX))
    if [ "$DELTA" -gt "$THRESHOLD" ]; then
      MB=$((DELTA / 1024 / 1024))
      echo "[$NOW] ⚠️ PCDN 嫌疑: $mac ($ifc) 日上传 ${MB}MB" >> "$ALERT_LOG"
      curl -s -X POST "$CHAT_URL" \
        --data-urlencode "payload={\"text\":\"⚠️ PCDN 监控 [$HOST]: 设备 $mac ($ifc) 日上传 ${MB}MB，请检查！\"}" \
        >/dev/null 2>&1
    fi
  done < "$CUR"
fi

# ===== 每日日报推送（带静态名 + 上报名）=====
if [ -f "$CUR" ]; then
  NAMES_FILE=__BASE__/pcdn/device_names.txt
  LEASES=/tmp/dhcp.leases
  COUNT=$(wc -l < "$CUR" 2>/dev/null | tr -d ' ')

  # 生成 Top 上传（带名字）
  TOP_TX=$(sort -k4 -rn "$CUR" 2>/dev/null | head -3 | while read mac ifc rx tx; do
    MAC_UP=$(echo "$mac" | tr 'a-f' 'A-F')
    # 静态名（从设备清单导出映射）
    SNAME=$(grep -i "^$MAC_UP|" "$NAMES_FILE" 2>/dev/null | head -1 | cut -d'|' -f2)
    # 上报名（DHCP lease）
    REPORTED=$(grep -i "$mac " "$LEASES" 2>/dev/null | awk '{print $4}' | head -1)
    [ "$REPORTED" = "*" ] && REPORTED=""
    echo "$mac [静态:${SNAME:-无}|上报:${REPORTED:-无}] tx=$((tx/1048576))MB"
  done)

  TOP_RX=$(sort -k3 -rn "$CUR" 2>/dev/null | head -2 | while read mac ifc rx tx; do
    MAC_UP=$(echo "$mac" | tr 'a-f' 'A-F')
    SNAME=$(grep -i "^$MAC_UP|" "$NAMES_FILE" 2>/dev/null | head -1 | cut -d'|' -f2)
    REPORTED=$(grep -i "$mac " "$LEASES" 2>/dev/null | awk '{print $4}' | head -1)
    [ "$REPORTED" = "*" ] && REPORTED=""
    echo "$mac [静态:${SNAME:-无}|上报:${REPORTED:-无}] rx=$((rx/1048576))MB"
  done)

  REPORT="[主路由] PCDN 监控日报 $(date '+%F %H:%M')
--------------------------
设备数: ${COUNT:-0}

上传 Top3:
${TOP_TX:-无}

下载 Top2:
${TOP_RX:-无}"
  MSG_ESC=$(printf '%s' "$REPORT" | sed 's/"/\\"/g')
  curl -s -X POST "$CHAT_URL" --data-urlencode "payload={\"text\":\"$MSG_ESC\"}" >/dev/null 2>&1
fi
