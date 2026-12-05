# Android TV / 盒子 ADB 调试原理、流程与常用命令实战指南

> 本文基于一次真实的 **当贝盒子 H5 Pro（Android 14）+ TVBox / 影视（FongMi）** 无线 ADB 远程排障过程整理，旨在梳理 ADB 底层机制、标准化排障思路以及高频命令用法，方便后续排查各类 Android / TV 设备问题时快速复用。

---

## 一、ADB 核心原理与连接机制（先懂“为什么”）

### 1.1 ADB 三端架构

ADB（Android Debug Bridge）是一个标准的 **C/S 架构**，由三部分组成：

```mermaid
flowchart LR
    C["ADB Client（电脑终端执行 adb 命令）"] <-->|"本机 TCP 5037"| S["ADB Server（电脑后台守护进程）"]
    S <-->|"USB 或局域网 TCP / TLS"| D["adbd（Android 设备端守护进程）"]
```

- **Client**：你在终端敲的每一条 `adb ...` 命令。
- **Server**：电脑后台常驻进程（监听本机 `5037` 端口），负责管理连接和发现设备（包括 mDNS）。
- **adbd**：运行在盒子/手机里的系统守护进程，负责接收命令并执行 `shell`、`install`、`logcat` 等操作。

> **关键认知**：电脑能 `ping` 通盒子 IP（如 `192.168.8.202`）只说明**网络层互通**；如果盒子端的 `adbd` 没有在网络端口监听，ADB 连接依然会被拒绝（`Connection refused`）。

### 1.2 传统网络 ADB vs Android 11+/14 无线调试

| 对比维度 | 传统网络 ADB（Android 10 及以下常见） | 无线调试 Wireless Debugging（Android 11+ / 14） |
| :--- | :--- | :--- |
| 监听端口 | 固定 `5555` 端口（明文 TCP） | **随机动态端口**（TLS 加密通道） |
| 首次连接 | `adb connect <IP>:5555`，电视弹窗点授权 | 先 `adb pair <IP>:<配对端口>` + 6 位配对码，再连接 |
| 局域网发现 | 手动填 IP | 支持 mDNS 自动广播 `_adb-tls-connect._tcp`，配对后常自动连上 |
| 持久性 | 部分固件重启后需重开 | 重启或 Wi-Fi 断开重连后，Android 14 **自动关闭无线调试** |

### 1.3 国产盒子隐藏开发者选项的本质与拉起原理

当贝 OS、小米 PatchWall 等深度定制系统通常只是把原生设置入口从自家桌面 UI 里**藏起来了**，底层的原生 `com.android.tv.settings`（特别是 `DevelopmentActivity`）依然存在。
- 因此在定制系统的「关于 → 软件版本」连点 7 次常常无效；
- 通过安装极小的 Intent 拉起工具（如 `android-tv-developer-enabler` 或 `Activity Launcher`），直接向系统发送 `android.settings.APPLICATION_DEVELOPMENT_SETTINGS` Intent，即可把被隐藏的原生「开发者选项」唤出并开启无线调试。

### 1.4 常见断连原因

1. **系统安全策略**：Android 14 在设备重启、休眠断网、Wi-Fi 重连后会自动关闭「无线调试」，重启后原有连接端口会返回 `Connection refused`。
2. **本机 mDNS 缓存失效**：盒子的随机端口变了，或电脑端 `adb server` 没收到新广播，需重启 `adb server` 刷新发现。

---

## 二、通用 ADB 排障五步工作流

面对任何“App 报错 / 连不上网 / 加载为空”的问题，推荐按以下固定顺序推进，避免盲猜：

```mermaid
flowchart TD
    S1["1. 建立与验证 ADB 连接"] --> S2["2. 系统环境与网络体检（排除底层问题）"]
    S2 --> S3["3. Logcat 精准抓现行（定位真实报错与路径）"]
    S3 --> S4["4. 远程操控与 UI/截图验证（无遥控器复现）"]
    S4 --> S5["5. 修复配置并冷启动复测（形成闭环）"]
```

- **第 1 步（连上）**：确认 `adb devices -l` 为 `device` 状态。
- **第 2 步（排雷）**：先用 1 分钟排除时间错误、DNS 失败、系统代理残留、权限被拒等低级基础问题。
- **第 3 步（找根因）**：不要靠肉眼猜 UI 提示，直接用 `logcat` 锁定目标进程 PID 看异常堆栈和页面跳转链。
- **第 4 步（动起来）**：用 `uiautomator dump` + `input` + App 局域网接口远程操作，用 `screencap` 看真实画面。
- **第 5 步（闭环）**：`am force-stop` 冷启动后再次抓日志和画面，确认不是缓存假象。

---

## 三、连接、发现与断连恢复命令

### 3.1 环境检查与配对连接

```bash
# 1. 确认本机 adb 版本（Android 11+ 无线配对需要较新版 platform-tools，建议 >= 30）
which adb && adb version

# 2. Android 14 无线调试首次配对（保持电视配对弹窗打开）
adb pair 192.168.8.202:37975
# 按提示输入电视上的 6 位配对码

# 3. 手动连接（配对后若未自动连上，填无线调试主界面的 IP:连接端口，或传统 5555）
adb connect 192.168.8.202:44279
adb connect 192.168.8.202:5555
```

### 3.2 设备状态与 mDNS 服务刷新

```bash
# 查看当前已连接设备及机型详情（确认状态是 device 而非 offline/unauthorized）
adb devices -l

# 查看 adb 发现的局域网无线调试广播服务（可直接看到最新的随机连接端口）
adb mdns services

# 断连或状态卡死时，重启电脑端 adb 守护进程刷新 mDNS
adb kill-server && adb start-server
```

### 3.3 Mac 侧局域网辅助诊断（当 adb 连不上时）

```bash
# 1. 验证盒子是否在线
ping -c 3 -W 2 192.168.8.202

# 2. 查看本机网卡与子网（注意识别 utun* 等 Clash/VPN 虚拟网卡）
ifconfig | grep -E "inet |flags=" | grep -v "127.0.0.1"

# 3. 通过局域网 ARP 表核对设备 MAC 地址（确认 IP 没漂移）
arp -a | grep "192.168.8."

# 4. 用 macOS 原生 Bonjour 工具检查盒子是否仍在广播无线调试端口
dns-sd -B _adb-tls-connect._tcp
```

---

## 四、系统环境与网络体检命令（排除底层干扰）

连上设备后，把以下排查打包成一次 `adb shell` 快速过一遍：

### 4.1 系统基础信息与时间校验

```bash
adb shell '
date                              # HTTPS 证书校验强依赖系统时间，时间错会导致所有 HTTPS 失败
getprop ro.build.version.release  # 查看 Android 主版本（如 14）
getprop ro.product.model          # 查看设备型号（如 DBBOX-B2S）
'
```

### 4.2 网络、DNS、代理与监听端口

```bash
adb shell '
# 查看网卡 IPv4 / IPv6 地址
ip addr | grep -E "inet |inet6 "

# 查看当前默认网络、DNS 服务器地址、是否通过网络校验（VALIDATED）
dumpsys connectivity | grep -E "DnsAddresses|PrivateDns|HttpProxy|Validated|Active default"

# 检查盒子是否误配了系统全局代理或私人 DNS
settings get global http_proxy
settings get global global_http_proxy_host
settings get global private_dns_mode

# 查看设备当前监听的所有 TCP 端口（例如发现 9978/9979 网页服务、5555 ADB 端口）
ss -tln

# 在盒子内部直接测试域名解析和网络连通性
ping -c 2 -W 3 qist.wyfc.qzz.io
ping6 -c 2 -W 3 qist.wyfc.qzz.io
'
```

### 4.3 应用、进程与权限核查

```bash
adb shell '
# 列出所有第三方已安装应用包名
pm list packages -3

# 查看目标应用是否存活及其 PID（后续 logcat --pid 必须用到）
ps -A | grep -iE "fongmi|tvbox"

# 检查目标应用的版本号、targetSdk 以及网络/存储权限是否已授予
dumpsys package com.fongmi.android.tv | grep -iE "versionName|targetSdk|INTERNET|STORAGE|granted="

# 检查系统是否对该应用启用了后台限网或防火墙策略
dumpsys netpolicy | grep -iE "Restrict|blocked" | head -n 30
'
```

### 4.4 关键排查意识：电脑代理 vs 盒子直连对比

“**电脑能打开、盒子打不开**”十有八九是因为电脑开了代理软件（HTTP 代理或 Clash/Mihomo TUN 虚拟网卡，表现为 `curl` 出现 `HTTP/1.1 200 Connection established` 或域名解析到 Fake-IP `198.18.x.x`）。

```bash
# 检查电脑当前终端是否带了代理环境变量
env | grep -i proxy

# 绕过 HTTP 代理环境变量请求局域网设备（连盒子 9978/9979 必加！）
curl --noproxy '*' -sS -I http://192.168.8.202:9978/

# 直接向路由器 DNS 查询真实解析结果（避开电脑 TUN Fake-IP）
dig @192.168.8.1 +short tv.cc0cd.cc.cd
```

---

## 五、日志抓取与根因定位（核心利器 `logcat`）

`logcat` 是定位 Android 问题的第一现场证据。

### 5.1 精准抓取三板斧

```bash
# 1. 操作复现前先清空历史日志缓冲区，避免旧日志干扰
adb logcat -c

# 2. 非阻塞导出当前缓冲区日志（加 -d 不会一直挂起终端）
adb logcat -d

# 3. 精准锁定单个 App 进程（最干净！先用 ps -A 拿到 PID）
adb logcat -d --pid=10040
```

### 5.2 高效过滤与降噪

电视盒子系统日志噪声极大（如厂商统计、GPU 渲染、音频服务、ADB USB 轮询），直接看会刷屏。标准写法是 **正向抓关键词 + 反向排除噪声**：

```bash
# 锁定异常、网络、解析、超时等关键线索，同时过滤掉常见系统高频垃圾日志
adb logcat -d --pid=13001 \
  | grep -iE "Exception|Error|Timeout|SSL|UnknownHost|ConnectException|TVBox-runtime|JarLoader" \
  | grep -vE "TrafficStats|AndroidAutoSize|OpenGLRenderer|mali_gralloc|WindowOnBackDispatcher" \
  | tail -n 80
```

### 5.3 通过 `ActivityTaskManager: START` 还原真实操作路径

当不确定用户或 App 究竟打开了哪个页面时，直接过滤系统 Activity 启动记录，**时间线一目了然**：

```bash
adb logcat -d | grep -E "ActivityTaskManager: START.*(tvbox|fongmi)"
```

> **实战价值**：正是靠这条命令，我们一眼看穿日志里的跳转链是 `PushActivity（推送） → DetailActivity（视频详情） → goPlayUrl`，而不是 `SettingActivity（配置地址）`，瞬间定位了“填错入口”的根因。

---

## 六、无遥控器远程操控与验证（UI 检查 + 模拟输入）

当盒子不在手边、或者想精准复现/自动化配置时，可以用以下组合技完全接管操作。

### 6.1 页面观测与应用控制

```bash
# 查看当前屏幕最顶层正在显示的 Activity
adb shell 'dumpsys activity activities | grep -E "topResumedActivity|mResumedActivity"'

# 拉起指定 App 的主入口（LEANBACK_LAUNCHER 适用于 TV 应用）
adb shell am start -a android.intent.action.MAIN \
  -c android.intent.category.LEANBACK_LAUNCHER \
  -n com.fongmi.android.tv/.ui.activity.HomeActivity

# 强制停止 App（修改配置后用于冷启动验证）
adb shell am force-stop com.github.tvbox.osc.jun
```

> **原理避坑（`SecurityException`）**：直接 `am start` 拉起 App 内部子页面（如 `SettingActivity`）时，如果该 Activity 在 `AndroidManifest.xml` 中没有声明 `android:exported="true"`，非 root 的 `shell (uid=2000)` 会报 `Permission Denial: not exported`。正确做法是先拉起导出的 `HomeActivity`，再通过模拟按键进入子页面。

### 6.2 获取界面结构与控件坐标（`uiautomator dump`）

```bash
# 把当前页面的 UI 控件树导出为 XML，并提取所有带文字/ID 的节点及其坐标 bounds
adb shell 'uiautomator dump /sdcard/ui.xml >/dev/null && cat /sdcard/ui.xml' \
  | tr '>' '\n' \
  | grep -E 'text="[^"]+|resource-id="[^"]+'
```

输出示例中的 `bounds="[1348,195][1588,330]"` 代表控件左上角 `(1348,195)` 到右下角 `(1588,330)`，取中心点 `(1468, 262)` 即可精确点击。

> **避坑提示**：遇到动画活跃或超大列表（如 1400+ 条目的弹窗）时，`uiautomator dump` 可能报错 `ERROR: null root node returned by UiTestAutomationBridge.`。此时不要死磕 dump，直接改用 **`screencap` 截屏 + 方向键步进**。

### 6.3 模拟遥控器按键与输入（`input`）

```bash
# 模拟电视遥控器方向键、确认键、返回键
adb shell input keyevent KEYCODE_DPAD_UP
adb shell input keyevent KEYCODE_DPAD_DOWN
adb shell input keyevent KEYCODE_DPAD_LEFT
adb shell input keyevent KEYCODE_DPAD_RIGHT
adb shell input keyevent KEYCODE_DPAD_CENTER   # 确认 / OK
adb shell input keyevent KEYCODE_BACK          # 返回

# 模拟点击指定坐标 (x, y)
adb shell input tap 1468 262

# 向已聚焦的输入框输入英文/URL（注意不支持直接输入中文）
adb shell input text "https://tv.cc0cd.cc.cd"
```

> **TV 端两大交互坑**：
> 1. **Leanback 焦点机制**：很多 TV 页面上 `input tap` 第一次只会把**焦点移到按钮上**（`focused="true"`），并不触发点击，需要补一个 `KEYCODE_DPAD_CENTER` 才真正生效。
> 2. **输入法拦截 `KEYCODE_BACK`**：用 `input text` 输入时如果弹出了搜狗 TV 等输入法，按 `KEYCODE_BACK` 有时会连带着把整个配置弹窗一起关掉。

### 6.4 截屏取证与文件回传

```bash
# 截屏 → 拉回电脑查看 → 清理设备临时文件
adb shell screencap -p /sdcard/check.png
adb pull /sdcard/check.png ./check.png
adb shell rm -f /sdcard/check.png /sdcard/ui.xml
```

### 6.5 组合技：借力 App 内置局域网 HTTP 接口精准传参

相比用 `input text` 与电视输入法斗智斗勇，如果目标 App 本身开了局域网服务（前面用 `ss -tln` 查到），直接抓它的网页脚本看接口，再用 `curl --noproxy '*'` 传参，既快又零出错：

```bash
# 示例 1：向 TVBox 俊版（9979 端口）当前打开的配置弹窗写入接口地址
curl --noproxy '*' -sS -X POST "http://192.168.8.202:9979/action" \
  --data-urlencode "do=api" \
  --data-urlencode "url=https://tv.cc0cd.cc.cd"

# 示例 2：向 影视 FongMi（9978 端口）当前打开的配置弹窗写入接口地址
curl --noproxy '*' -sS -X POST "http://192.168.8.202:9978/action" \
  --data-urlencode "do=setting" \
  --data-urlencode "text=https://tv.cc0cd.cc.cd" \
  --data-urlencode "name=cc0cd"
```

---

## 七、实战复盘：本次 TVBox 故障定位完整案例

回顾本次排查，正好完整走通了上面的五步法，且**连续挖出了两个叠加在一起的真因**：

1. **现象**：用户反馈“TVBox 无论填什么接口都失败/显示没有，但电脑打开正常，盒子上其他 App 也能正常上网”。
2. **排除系统底层干扰（第 2 步）**：
   - `date`、`dumpsys connectivity`、`settings get global http_proxy`、`dumpsys package`、`ping qist.wyfc.qzz.io` 全绿 → 排除盒子断网、时间错、权限不足。
3. **定位根因 ①：入口填错（第 3 步 `logcat` 抓现行）**：
   - 日志显示 `echo--getSort-source-null--`（配置地址始终为空），而用户推送的 5 个 JSON 接口全部触发了 `PushActivity → DetailActivity → goPlayUrl`。
   - ExoPlayer 在 570ms 内就通过 HTTPS 下完了 JSON，但把它当视频解码导致 `UnrecognizedInputFormatException` / `Input does not start with the #EXTM3U header`——**既证明了盒子 HTTPS 正常，也精准锁定了“填进推送栏而非配置栏”的问题**。
4. **定位根因 ②：默认首站直连超时（第 4 步实操验证挖出隐藏坑）**：
   - 将 `https://tv.cc0cd.cc.cd` 正确写入「配置地址」后，日志确认 527 KB JSON、1 MB Spider Jar 和本地 `GoProxyManager` 均加载成功，但首页依然转圈空白。
   - 继续盯 `logcat --pid` 抓到致命报错：`java.net.SocketTimeoutException: failed to connect to suoniapi.com/108.160.163.106 (port 443) after 20000ms`！
   - 原因水落石出：该接口排第 1 的默认站源 `suoniapi.com` 在盒子直连网络下被丢包超时，而电脑开着代理所以能秒开。
5. **闭环验证（第 5 步）**：
   - 在盒子上实测 `ping 360zy.com` 可直连（217ms）→ 切换首页站源为 `360资源` → 冷启动复测并 `screencap` 取证 → 分类栏、片单海报、详情页与 `m3u8` 播放地址全部正常解析，排查闭环。

---

## 八、高频命令速查表 & 踩坑备忘录

### 8.1 一页纸速查表

| 场景 | 命令 |
| :--- | :--- |
| 配对 Android 14 无线调试 | `adb pair <IP>:<配对端口>` |
| 连接无线 ADB | `adb connect <IP>:<连接端口>` |
| 查看设备 / mDNS 服务 | `adb devices -l` / `adb mdns services` |
| 刷新本机 ADB 服务 | `adb kill-server && adb start-server` |
| 查第三方包名 / 进程 PID | `adb shell pm list packages -3` / `adb shell ps -A \| grep <关键词>` |
| 清空并抓取单 App 日志 | `adb logcat -c` → `adb logcat -d --pid=<PID>` |
| 查看页面跳转链 | `adb logcat -d \| grep "ActivityTaskManager: START"` |
| 查看当前顶层页面 | `adb shell 'dumpsys activity activities \| grep topResumedActivity'` |
| 查网络/DNS/端口 | `adb shell dumpsys connectivity` / `adb shell ss -tln` |
| 导出当前界面控件树 | `adb shell 'uiautomator dump /sdcard/ui.xml >/dev/null && cat /sdcard/ui.xml'` |
| 模拟遥控器按键 / 点击 | `adb shell input keyevent KEYCODE_DPAD_CENTER` / `adb shell input tap X Y` |
| 强杀与拉起应用 | `adb shell am force-stop <包名>` / `adb shell am start -n <包名>/<主Activity>` |
| 截屏拉回电脑 | `adb shell screencap -p /sdcard/s.png && adb pull /sdcard/s.png .` |
| 绕过电脑代理访问盒子 HTTP | `curl --noproxy '*' http://<盒子IP>:<端口>/...` |

### 8.2 踩坑备忘录

- **Android 14 无线调试会自动关**：盒子重启或 Wi-Fi 断线重连后，无线调试开关会自动关闭且连接端口会变化，只需重开开关（已配对的电脑通常无需重新配对）。
- **测试“盒子能不能连”别被电脑代理骗了**：电脑开着 Clash/TUN 时，`curl` 默认走代理甚至走 Fake-IP（`198.18.x.x`），务必直接在 `adb shell` 里测或看盒子自己的 `logcat`。
- **访问局域网服务一定加 `--noproxy '*'`**：防止 `curl` 把 `192.168.x.x` 请求错发给本机代理端口。
- **TV 端界面操作优先 `DPAD` 方向键 + `CENTER`**：比 `input tap` 更符合电视焦点逻辑；遇到多窗口/悬浮侧边栏（如 `com.android.tv.settings`）时，先用 `topResumedActivity` 确认谁在最顶层再发按键。
- **大配置 + Spider Jar 首次加载别急着判死刑**：部分聚合接口首次初始化会下载 `.jar`/`.so` 并拉起本地代理，需耐心等 10 秒左右再看 `logcat` 结论。