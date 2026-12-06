#!/bin/sh
# UPnP 控制台 8083 守护（cron 每分钟）
W=__BASE__/upnp/www
AUTH=__BASE__/wol/httpd.conf

netstat -tln 2>/dev/null | grep -q ':8083 ' && exit 0
[ -d "$W" ] || exit 0
uhttpd -p 0.0.0.0:8083 -h "$W" -x /cgi-bin -c "$AUTH" -T 30 -f >/dev/null 2>&1 &
