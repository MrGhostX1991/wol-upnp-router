#!/bin/sh
# 定时记录已管理设备的在线状态（供“上次/上上次在线时间”使用）
# cron: */5 * * * * __BASE__/wol/online_track.sh >/dev/null 2>&1

BASE=__BASE__/wol
. "$BASE/cgi-bin/_online.sh" 2>/dev/null
[ -f "$BASE/devices.txt" ] || exit 0

while IFS='|' read -r NAME MAC; do
    [ -z "$NAME" ] && continue
    [ -z "$MAC" ] && continue
    MAC_LC=$(echo "$MAC" | tr 'A-F' 'a-f')
    IP=$(awk -v m="$MAC_LC" 'tolower($2)==m {print $3; exit}' /tmp/dhcp.leases 2>/dev/null)
    ONLINE=false
    if [ -n "$IP" ] && ping -c 1 -W 1 "$IP" >/dev/null 2>&1; then
        ONLINE=true
    fi
    online_record "$MAC" "$ONLINE"
done < "$BASE/devices.txt"
