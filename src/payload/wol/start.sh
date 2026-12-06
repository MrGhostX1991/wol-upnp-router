#!/bin/sh
# 8081 WOL 守护：按端口判断，避免被 8082 的 uhttpd 骗过
netstat -tln 2>/dev/null | grep -q ':8081 ' && exit 0

# 清理可能卡在旧路径的 8081 进程
for p in $(pidof uhttpd); do
    grep -qa '8081' /proc/$p/cmdline 2>/dev/null && kill "$p" 2>/dev/null
done
sleep 1

uhttpd -p 0.0.0.0:8081 -h __BASE__/wol \
       -x /cgi-bin -c __BASE__/wol/httpd.conf -T 30 -f >/dev/null 2>&1 &
sleep 1
netstat -tln 2>/dev/null | grep -q ':8081 ' || logger -t wol_guard "8081 启动失败"
