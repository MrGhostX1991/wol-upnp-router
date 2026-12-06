# 常见问题

## 安装相关

### 安装脚本提示“没有检测到可写的 U 盘”

- 确认 U 盘已插好并被识别：`ls /mnt/usb-*`
- 确认已挂载：`mount | grep usb`
- 确认可写：`touch /mnt/usb-xxxx/test && rm /mnt/usb-xxxx/test`
- 如果 U 盘分区没自动挂载，先手动挂载：
  ```sh
  mkdir -p /mnt/usb-manual
  mount /dev/sda1 /mnt/usb-manual
  ```

### 检测到多个 U 盘怎么办

脚本会列出编号，输入对应数字即可。建议只插一个 U 盘再安装。

### 重复安装会丢数据吗

不会。以下文件会保留：

- `wol/httpd.conf`（账号密码）
- `wol/2fa_secret`（2FA 密钥）
- `wol/devices.txt`（设备列表）
- `upnp/acl/whitelist`、`blacklist`
- 日志文件

**但 Chat webhook 需要重新输入**，因为 `pcdn_monitor.sh` 会被模板覆盖。

### 支持哪些路由器

OpenWrt 系固件基本都可以，包括小米路由器（XiaoQiang）。需要：

- `uhttpd`、`lua`、`iptables`、`base64`、`tar`
- 启用了 UPnP 的 `miniupnpd`
- 访客 WiFi 定时需要 `hostapd_cli`

## 使用相关

### UPnP 被拒绝会影响上网吗

不会。UPnP 只影响“外网主动连进来”的端口映射，设备正常上网、看视频、下载都不受影响。

### 为什么不在白名单的设备一直报“已拒绝”

这是正常的监控记录，说明它尝试过申请端口映射但被拦住。同一个 IP 30 分钟内只记一次，每天 04:00 汇总到 Chat。

### 访客 WiFi 能单独降低功率吗

不能。访客 SSID 和主 WiFi 共用同一个射频（phy），发射功率是按射频设置的，单独调低访客会连带主 WiFi。可行方案：

- 只保留 5G 访客（穿墙弱、室外衰减快）
- 单独用一个小功率 AP 做访客
- 接受现状，仅用时间控制

### 米家里访客 WiFi 显示已开启，但实际搜不到

正常。米家不知道定时脚本的存在，以实际 SSID 为准。每天 07:00 开、22:00 关。

### 8083 打不开

- 确认端口监听：`netstat -tln | grep 8083`
- 确认守护脚本在跑：`/mnt/usb-xxxx/router_bots/upnp/www_start.sh`
- 看 cron 是否包含 `www_start.sh`
- 检查防火墙是否放行内网访问 8083

### 忘记网页密码

编辑 `router_bots/wol/httpd.conf`，格式：

```
/:新用户名:新密码
```

两个页面同时生效。

### 忘记 2FA 密钥

查看 `router_bots/wol/2fa_secret`。如果文件丢失，可以重新生成：

```sh
head -c 64 /dev/urandom | base64 | tr -dc 'A-Z2-7' | cut -c1-32 > /mnt/usb-xxxx/router_bots/wol/2fa_secret
```

然后清空旧会话：

```sh
rm -f /tmp/.wol_2fa_sessions
```

### Chat 没有收到日报

- 确认 `pcdn_monitor.sh` 里的 `CHAT_URL` 已填写
- 手动测试：
  ```sh
  curl -s -X POST "$CHAT_URL" --data-urlencode 'payload={"text":"test"}'
  ```
- 检查 cron 是否包含 `upnp_report.sh` 与 `pcdn_monitor.sh`
- 群晖 Chat 机器人是否被禁用

### 路由器重启后需要手动操作吗

不需要。cron 会在 1 分钟内拉起 WOL、UPnP 控制台、watcher 和访客定时。`/tmp` 会话会清空，需要重新过 2FA。

## 卸载

见 [README 的卸载章节](../README.md#卸载)。

## 安全建议

- 不要把 8081 / 8083 直接映射到公网
- 需要外网访问时用 HTTPS 反向代理 + 2FA
- 定期更换密码和 2FA 密钥
- 旧备份文件可能含历史凭据，不用就删
