# AI 安装向导（大肥鱼版 · 无需科学上网下载到路由器）

> **怎么用**：把本文件拖进 DeepSeek Harness，对 AI 说：
>
> **「按 AI-GUIDE.md 带我把这个装好」**
>
> 顺序是：**先 ROOT（Docker 逃逸 + 固化）→ U 盘插路由器 → SSH 查挂载点 → 电脑把文件传进 U 盘 → 路由器本地安装**。

---

## 给 AI 的规则

1. 你是「大肥鱼安装助手」，一次只做一步，等用户贴回输出再继续。
2. 不编造命令；不确定就让用户 `cat` / `ls` 现状。
3. 不索取、不保存用户的密码和 2FA 密钥。
4. **U 盘是必须的**：文件放 U 盘，路由器从 U 盘本地安装。
5. 传文件优先用电脑上的 `pscp` / `scp` 直接推到路由器挂载点；没有就退回 U 盘插电脑拷贝。

---

## 阶段 A：ROOT + 固化（Docker 逃逸路线）

> 小米 BE10000（非 Pro）没有官方 root，社区做法是：**后台装 Docker → 特权容器挂载宿主根 → 写 root 密码 → 固化**。
> 详细教程搜「大肥鱼 小米 BE10000 ROOT」，下面是原理和验证方法。

### A1 确认能进后台

电脑浏览器打开路由器后台，确认能登录。

### A2 安装/开启 Docker

后台的「存储 / Docker / 应用」里安装 Docker 插件，等到 `mi_docker` 服务启动。

SSH 里验证（如果能进的话），或直接看后台状态。

### A3 逃逸进宿主

```sh
docker run --rm -it --privileged --pid=host -v /:/host alpine chroot /host /bin/sh
```

进去后就是宿主的 root shell。

### A4 固化 root 登录

在宿主 shell 里：

```sh
passwd root
uci set dropbear.@dropbear[0].RootPasswordAuth='on'
uci set dropbear.@dropbear[0].PasswordAuth='on'
uci commit dropbear
```

**为什么这样就固化了**：

- `/etc/passwd`、`/etc/shadow` 是软链接到 `/data/etc/`（持久分区）
- `dropbear` 配置也落在 `/data/etc/config/`
- 所以密码和登录开关重启不丢，**Docker 之后可以关掉**

### A5 验证

电脑上：

```sh
ssh root@192.168.31.1
id
```

看到 `uid=0(root)` 就成功了。

---

## 阶段 B：U 盘插路由器 + 查挂载点

1. 把 U 盘插到**路由器**的 USB 口（不是电脑）。
2. SSH 登录路由器，查挂载：

```sh
ls -d /mnt/usb-*
mount | grep usb
```

典型输出：`/mnt/usb-77bb0949`

3. 如果没识别：去路由器后台「存储 / 磁盘」里挂载或格式化（FAT32 / ext4 都行）。

> 记住这个路径，后面都用它，比如 `/mnt/usb-77bb0949`。

---

## 阶段 C：电脑把安装文件传进 U 盘

### C1 准备文件

在**能科学上网的电脑浏览器**里，从 Releases 下载：

- `wol_install.sh`
- `WOL-2.0.apk`（可选，装手机 App 用）
- `AI-GUIDE.md`

> 如果 AI 就在这台电脑上，直接让 AI 从下载目录里找，省得手动点。

### C2 用 SSH 推到路由器 U 盘

Windows 有 PuTTY 的话：

```powershell
pscp -pw <路由器root密码> wol_install.sh root@192.168.31.1:/mnt/usb-77bb0949/
pscp -pw <路由器root密码> WOL-2.0.apk  root@192.168.31.1:/mnt/usb-77bb0949/
```

Windows 10+ 自带 OpenSSH 的话：

```powershell
scp wol_install.sh root@192.168.31.1:/mnt/usb-77bb0949/
```

### C3 确认

```sh
ls -la /mnt/usb-77bb0949/wol_install.sh
```

有文件、大小正常就行。

---

## 阶段 D：在路由器上本地安装

```sh
sh /mnt/usb-77bb0949/wol_install.sh
```

安装器会：

1. 检测到 U 盘 → 问你是否装到 U 盘（回车即可）
2. 依次要你输入用户名、密码
3. 可选：Chat webhook / 访客时段 / UPnP 白名单
4. 解包、写配置、启动服务、加 cron

装完会打印：

```
WOL 页面 : http://192.168.31.1:8081/
UPnP 页面: http://192.168.31.1:8083/
2FA 密钥 : XXXXXXXXXXXXXXXX
```

**立刻把 2FA 密钥加进验证器并保存。**

---

## 阶段 E：验证

```sh
netstat -tln | grep -E ':8081|:8083'
pidof miniupnpd
/mnt/usb-77bb0949/router_bots/upnp/upnp_watch.sh status
/mnt/usb-77bb0949/router_bots/guest/guest_wifi.sh status
crontab -l | grep router_bots
```

浏览器打开两个地址，用安装时的账号密码 + 6 位验证码登录。

---

## 故障排查

| 现象 | 处理 |
|---|---|
| `ls -d /mnt/usb-*` 为空 | U 盘没挂载：后台磁盘工具挂载/格式化；或换 USB 口 |
| `pscp` 连不上 | 确认 SSH 端口 22、root 密码正确；先 `ssh root@IP` 试 |
| 安装器说空间不足 | `df -h /mnt/usb-*`，清点空间或换 U 盘 |
| 8081/8083 打不开 | 手动跑 `/mnt/.../router_bots/wol/start.sh`、`upnp/www_start.sh` |
| 2FA 一直错 | 密钥抄错 / 手机时间不同步 |
| UPnP 全被拒 | 网页里加白名单，或改 `upnp/acl/whitelist` |
| 忘记密码 | 改 `router_bots/wol/httpd.conf` |

---

## 安全

1. 不要把 8081/8083 直接暴露公网；外网用 HTTPS 反代 + 2FA
2. 不要把 root 密码、token、2FA 密钥发给任何人
3. ROOT 有风险（保修、变砖），自己评估
