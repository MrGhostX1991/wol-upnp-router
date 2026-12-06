# WOL + UPnP 路由器工具箱

> **适用机型**：小米 BE10000（非 Pro，老款万兆路由）实测通过；其他 OpenWrt 机型理论可行但未验证。
> **AI 生成声明**：本仓库的代码、脚本与文档**全部由 AI 生成**，可能存在错误，使用前请自行审查。
> **前提**：需要先 ROOT 路由器，见下方「先决条件」。

## 🤖 推荐给小白：让 AI 带你装

不会 ROOT、不会找 U 盘挂载点、不会传文件？不用学，让 AI 来。

1. 下载 [AI-GUIDE.md](AI-GUIDE.md)
2. 拖进 **DeepSeek Harness**（或任意能读文件的 AI 工具）
3. 说一句：**「按 AI-GUIDE.md 带我把这个装好」**

AI 会从「ROOT 固化」开始，一步一步带你：

- Docker 逃逸 + 固化 root（重启不丢）
- 把 U 盘插到路由器上，自动查出挂载点（如 `/mnt/usb-77bb0949`）
- 用 `tools/push-to-usb.ps1` 把安装文件从电脑推进 U 盘
- 在路由器上执行本地安装，最后验证 8081 / 8083 和 2FA

> 全程不用背命令；路由器**不需要能翻墙**——安装文件在电脑浏览器里带梯子下好即可。

喜欢自己动手？直接看下面的「手动安装步骤」。

---

给 **小米 BE10000（非 Pro，老款万兆路由）** 做的一键安装脚本，把下面四件事一次性装到 U 盘上，路由器内部几乎不占空间：

| 组件 | 作用 | 端口 |
|---|---|---|
| **WOL 网页** | 局域网唤醒设备、在线状态、唤醒历史、2FA | `8081` |
| **UPnP 控制台** | 查看/删除端口映射、白名单、拦截申请、事件日志 | `8083` |
| **访客 WiFi 定时** | 每天按时间段启停访客 SSID（2.4G/5G 同步） | — |
| **PCDN 监控** | 定时汇总流量/设备，可推送群晖 Chat | — |

安装脚本**不含任何账号、密码、域名、IP、密钥**：U 盘路径运行时探测，账号密码由你输入，2FA 密钥现场随机生成。

![UPnP 控制台](docs/screenshots/upnp-console.png)

---

## 功能

### WOL 插件
- 暗色卡片式界面，支持手机浏览器
- 设备增删改、在线状态、唤醒历史（含上次/上上次时间和耗时）
- 扫描局域网、TOTP 双因素、Basic 认证
- `uhttpd` 独立端口，守护脚本自动拉起

### UPnP 控制台
- 列出当前 NAT 端口映射，可逐条删除
- 白名单管理（添加/移除 IP）
- 单独阻止/解除某个 IP
- 最近事件日志（谁在申请、是否被拒）
- 默认拒绝：不在白名单的请求一律拦截

### 访客 WiFi 定时
- 用 `hostapd_cli` 只启停访客 BSS，**不重启射频、不影响主 WiFi**
- 2.4G/5G 同一个 SSID 同步开关
- 每分钟纠偏，路由器重启后自动恢复

### PCDN 监控
- 每天定时汇总，可选推送到群晖 Chat
- 依赖设备侧已有的统计文件，按需调整

---

## 支持环境

| 需求 | 说明 |
|---|---|
| 系统 | OpenWrt 18.06+ / 小米路由器固件 |
| 依赖 | `uhttpd`、`lua`、`iptables`、`miniupnpd`、`hostapd_cli`、`base64`、`tar`、`crond` |
| 存储 | 一个可写的 U 盘（ext4/FAT 均可，建议 ext4） |
| 权限 | root |

> 组件默认放在 U 盘 `router_bots/` 下，路由器内部只写 UPnP 配置和 cron。

---

## 先决条件：先把路由器 ROOT 了

本项目**不改固件**，只往 U 盘写脚本、往路由器写配置和 cron，所以你得先有一个 root shell。

还没 ROOT 的话，别折腾了，直接搜 **「大肥鱼 小米 BE10000 ROOT」**，按他的 **Docker 逃逸**路线走一遍就行——社区老哥都这么干，属于赛博祖传手艺，比研究官方漏洞省事多了。ROOT 完记得回来装脚本。

> ROOT 有风险：可能失去保修、变砖、被家里人追问"为什么 Wi-Fi 又没了"。请自己权衡，别在主力办公路由上一次到位。

确认一下：

```sh
id                    # 应该看到 uid=0(root)
uci show system | head
```

---

## 手动安装步骤（U 盘放文件，路由器本地安装）

> GitHub 下载需要梯子。正确做法：**电脑浏览器（开梯子）下载文件 → 推到路由器 U 盘 → 路由器上本地安装**，全程不用在路由器上翻墙。

### 1. 先 ROOT

按 [AI-GUIDE.md](AI-GUIDE.md) 的「阶段 A」：后台装 Docker → 特权容器挂载宿主 → `passwd root` + 打开 `RootPasswordAuth` → 重启后依然是 root（`/data/etc` 持久化）。

### 2. U 盘插路由器，查挂载点

```sh
ls -d /mnt/usb-*
```

例如 `/mnt/usb-77bb0949`。

### 3. 电脑把文件推进 U 盘

Windows 下一条命令（自动探测挂载点）：

```powershell
.\tools\push-to-usb.ps1 -RouterIp 192.168.31.1 -Password '<root密码>'
```

或手动：

```powershell
pscp -pw <root密码> wol_install.sh root@192.168.31.1:/mnt/usb-77bb0949/
```

### 4. 路由器上本地安装

```sh
sh /mnt/usb-77bb0949/wol_install.sh
```

安装器会询问：

```
装到 U 盘？[Y/n]              → 回车
网页用户名 / 密码             → 自己定（不能含冒号，两次）
群晖 Chat webhook             → 没有就回车
访客 WiFi 时段                → 默认 07:00-22:00，回车
UPnP 白名单 IP                → 需要开端口的设备，回车=全部拒绝
确认安装？[y/N]               → y
```

装完打印：

```
WOL 页面 : http://<路由器IP>:8081/
UPnP 页面: http://<路由器IP>:8083/
2FA 密钥 : XXXXXXXXXXXXXXXX
```

把 2FA 密钥加到验证器（Google Authenticator / Microsoft Authenticator）并保存。
### 演练模式

不写 U 盘、不动服务，只把文件渲染到 `/tmp/wol_install_test`：

```sh
sh wol_install.sh --dry
```

---

## Android App（可选）

仓库附带编译好的**通用版** APK：`app/WOL-2.0.apk`

| 项 | 值 |
|---|---|
| 包名 | `com.wol.app` |
| 版本 | 2.0.5（versionCode 7） |
| 大小 | 92,819 字节 |
| SHA-256 | `734265b0ea20c02251def6da0d59cf83840a22760f8acfbdeb2e711b634cfa7a` |
| 最低系统 | Android 7.0 |
| 签名 | 自签名，证书 `CN=WOL`（通用信息，无个人身份） |

**通用设计**：安装后第一次打开会让你填**自己的**服务器地址 / 端口 / 是否 HTTPS、用户名、密码、2FA 密钥。

APK 里**没有内置任何域名、IP、账号或密钥**——已对 dex、资源、Manifest 做二进制扫描确认。

功能：

- 设备列表、唤醒、在线状态、上次/上上次唤醒时间
- 下拉刷新、与服务器完整同步
- 扫描局域网、添加 / 编辑 / 删除设备
- 2FA 登录

安装：允许"未知来源"后安装；如果之前装过其他签名的版本，需要先卸载。

---

## 配置说明

| 文件 | 作用 |
|---|---|
| `router_bots/wol/httpd.conf` | 网页 Basic 认证，格式 `/:用户名:密码` |
| `router_bots/wol/2fa_secret` | TOTP 密钥（base32） |
| `router_bots/wol/devices.txt` | 设备列表 |
| `router_bots/upnp/acl/whitelist` | UPnP 白名单（每行一个 IP） |
| `router_bots/upnp/acl/blacklist` | 单独阻止的 IP |
| `router_bots/guest/guest_wifi.sh` | 访客时段（`START` / `END`） |
| `router_bots/pcdn_monitor.sh` | PCDN 监控 + Chat webhook |
| `/etc/config/upnpd` | UPnP 规则（安装时按白名单生成） |

修改账号密码：

```sh
vi /mnt/usb-xxxx/router_bots/wol/httpd.conf
```

> 两个页面共用同一份认证，改一次即可。

### 修改访客时段

```sh
vi /mnt/usb-xxxx/router_bots/guest/guest_wifi.sh
# 改 START=07:00 / END=22:00
```

### 临时开关访客 WiFi

```sh
/mnt/usb-xxxx/router_bots/guest/guest_wifi.sh on
/mnt/usb-xxxx/router_bots/guest/guest_wifi.sh off
/mnt/usb-xxxx/router_bots/guest/guest_wifi.sh status
```

---

## 安全模型

- **Basic 认证 + TOTP 双因素**，两个端口共用
- 页面默认只监听内网，建议**不要直接暴露到公网**；需要外网访问时用反向代理并启用 HTTPS
- `httpd.conf` 中的密码为明文（uhttpd 格式），文件权限 600
- 安装脚本不收集、不上传任何数据

更多见 [SECURITY.md](SECURITY.md)。

---

## 重装与升级

- 重新运行安装脚本即可
- **账号、2FA 密钥、设备列表、白名单会保留**（脚本检测到已有安装会提示）
- **Chat webhook 需要重新输入**：`pcdn_monitor.sh` 会被模板覆盖
- 升级前建议备份 `router_bots/` 目录

---

## 卸载

```sh
# 1. 删除 cron 中所有指向 router_bots 的行
vi /etc/crontabs/root

# 2. 停服务
kill $(cat /tmp/upnp_watch/watch.pid) 2>/dev/null
/mnt/usb-xxxx/router_bots/guest/guest_wifi.sh on
/etc/init.d/miniupnpd stop

# 3. 恢复 UPnP 原始配置（如果安装时备份过）
cp /mnt/usb-xxxx/router_bots/upnp/backup/upnpd.orig.bak /etc/config/upnpd

# 4. 删除目录
rm -rf /mnt/usb-xxxx/router_bots

# 5. 重启 cron
/etc/init.d/cron restart
```

---

## 目录结构

```
.
├── install.sh              # 生成好的单文件安装脚本（可直接用）
├── AI-GUIDE.md             # 给 AI 助手的安装向导（小白专用）
├── build.sh                # 从 src/ 重新生成 install.sh
├── app/
│   └── WOL-2.0.apk         # 通用版 Android App
├── src/
│   ├── install.sh.tpl      # 安装逻辑模板（含 __PAYLOAD_B64__ 占位符）
│   └── payload/            # 组件源码（占位符版）
│       ├── wol/
│       ├── upnp/
│       ├── guest/
│       └── pcdn_monitor.sh
├── docs/
│   ├── FAQ.md
│   └── screenshots/
├── SECURITY.md
├── LICENSE
└── README.md
```

组件源码中的占位符：

| 占位符 | 替换为 |
|---|---|
| `__BASE__` | U 盘下的 `router_bots` 路径 |
| `__LAN_IP__` | 路由器 LAN IP |
| `__LAN_ESC__` / `__GUEST_ESC__` | Lua 模式转义后的网段 |
| `__LAN_BROADCAST__` | 广播地址 |
| `__GUEST_PREFIX__` | 访客网段前缀 |
| `__WL2G__` / `__WL5G__` | 访客接口名 |
| `__SOCK2G__` / `__SOCK5G__` | hostapd 控制套接字目录 |
| `__GUEST_START__` / `__GUEST_END__` | 访客开放时段 |
| `__CHAT_URL__` | 群晖 Chat webhook |

---

## 开发构建

修改 `src/` 后重新生成单文件脚本：

```bash
./build.sh
```

产物 `install.sh` 会内嵌 base64 压缩后的 payload，方便直接分发。

---

## 常见问题

见 [docs/FAQ.md](docs/FAQ.md)。

---

## 隐私

- 仓库和脚本中**不包含任何真实账号、密码、域名、IP、MAC、密钥**
- APK 已做二进制扫描，未内置服务器地址、端口、账号或密钥
- 运行时探测环境、由用户输入、随机生成密钥
- 无遥测、无外联（除你自己配置的 Chat webhook）

---

## License

[MIT](LICENSE)

## 免责声明

本工具会修改路由器网络配置（UPnP、防火墙、WiFi）。请自行评估风险，先在测试环境验证。因使用导致的网络中断或配置丢失，作者不承担责任。
