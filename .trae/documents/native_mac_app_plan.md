# DingDing 原生 macOS App 实施计划

## 一、目标与关键决策

做一个**完全独立**的原生 macOS 菜单栏 App，与现有 `dingding.py` **互不干扰、互不依赖、不会同时运行**：仅在业务逻辑（解锁→杀进程→启动→点击→截图→OCR 校验→重试→通知）和配置项设计上借鉴它。

| 决策项 | 结论 |
|---|---|
| 技术栈 | Swift + SwiftUI + AppKit（真原生，无 Python GUI、无 Tkinter、无 rumps） |
| 与 dingding.py 关系 | **零依赖**。不 import、不 subprocess 调用 `dingding.py`，代码完全独立 |
| OCR | 系统 `Vision` 框架（`VNRecognizeTextRequest` + `zh-Hans`），不依赖 tesseract |
| 截图 | `adb shell screencap` + `adb pull` 到 App 自己的目录，App 内预览 |
| 通知 | `UserNotifications`，**通知文案可自定义且默认不含"打卡成功"等敏感字样** |
| 邮件 | 可选，`/usr/bin/curl` 走 `smtps://:465`（macOS 自带；失败时提示改用内置 SMTP 实现） |
| 开机自启 | `SMAppService.mainApp`（macOS 13+）；失败回退写 `~/Library/LaunchAgents` plist |
| 分发形态 | `swiftc` 编译 + 手工组装 `.app` bundle + ad-hoc 签名，安装到 `~/Applications` |
| 旧文件 | `dingding.py`、`dingding_app.py`、`config.json` **一行都不改** |

### 现有代码勘察结论（已核实）

- [dingding.py](file:///Users/mandoli/code/09DD/dingding.py)：33 个函数，逻辑完整的"引擎"；配置走 `config.json`（`DEFAULT_CONFIG` 含 morning/evening_time、jitter、device_ip/port、timezone、smtp 六项、use_workday）。
- [dingding_app.py](file:///Users/mandoli/code/09DD/dingding_app.py)：**当前是坏的**——
  - 第 281–282 行调用 `self._tick()` / `self._tick_log()`，这两个方法已被删除（改名成 `_rumps_timer_1s_internal` / `_rumps_timer_5s_internal`），窗口一创建即 `AttributeError`；
  - `_quit_app` 在 301 行与 679 行重复定义，`run` 在 214 行与 698 行重复定义，后者覆盖前者；
  - rumps 占主线程、Tkinter 靠 rumps timer 手动 `update()` 推进事件循环，架构本身脆弱。
  - → 结论：不修补，直接重写为独立原生 App。旧文件保留不动，作为历史参考。
- 环境实测：`swiftc` `/usr/bin/swiftc`、Xcode 已装、`adb` `/opt/homebrew/bin/adb`、macOS 27.2.1 / arm64。

## 二、目录与文件结构（全部新增，不覆盖旧文件）

```
09DD/
├── dingding.py                     # 【不动】
├── dingding_app.py                 # 【不动，仅保留为参考】
├── config.json                     # 【不动，仅首次启动时作为默认值来源读取】
└── DingDingNative/                 # 【全新目录】
    ├── Sources/
    │   ├── main.swift              # 入口：NSApplication + AppDelegate
    │   ├── AppDelegate.swift       # 状态栏 NSStatusItem、菜单、窗口生命周期
    │   ├── Models/
    │   │   ├── AppConfig.swift     # Codable 配置 + 读写 + 默认值 + 首启迁移
    │   │   └── ClockRecord.swift   # 打卡记录模型
    │   ├── Core/
    │   │   ├── ADBService.swift    # adb 路径解析、连接（WiFi优先→USB补救→USB兜底）、shell/pull
    │   │   ├── ClockInEngine.swift # 打卡流程编排 + 重试 + 记录落盘
    │   │   ├── OCRService.swift    # Vision 文字识别（中英）
    │   │   ├── Scheduler.swift     # 定时器、浮动时间、工作日、跳过日期、漏打提示
    │   │   ├── HistoryStore.swift  # records.json、统计、日历数据
    │   │   ├── Notifier.swift      # 可自定义文案的系统通知
    │   │   ├── MailService.swift   # curl smtps 发信（含截图附件）
    │   │   ├── LaunchAtLogin.swift # SMAppService + plist 回退
    │   │   ├── Diagnostics.swift   # 环境与连接诊断
    │   │   └── AppPaths.swift      # Application Support 路径、日志、截图目录、清理
    │   └── UI/
    │       ├── SettingsWindow.swift# 承载 SwiftUI 的真实 NSWindow
    │       ├── OverviewTab.swift   # 概览：下次时间/倒计时/今日状态/立即打卡/演练
    │       ├── ScheduleTab.swift   # 时间与浮动、工作日、跳过日期
    │       ├── FlowTab.swift       # 设备、点击步骤表、重试与识别关键词
    │       ├── NotifyTab.swift     # 通知开关+自定义文案+邮件配置
    │       ├── HistoryTab.swift    # 日历热力 + 成功率 + 记录列表 + 截图预览 + 导出CSV
    │       └── DiagnosticsTab.swift# 连接诊断面板 + 日志查看
    ├── Resources/
    │   ├── Info.plist              # LSUIElement=1（无 Dock 图标的菜单栏 App）
    │   └── AppIcon.icns            # 可选，先用系统符号图标
    ├── build.sh                    # 编译 + 组装 .app + ad-hoc 签名 + 装到 ~/Applications
    └── README.md                   # 使用说明（构建/权限/常见问题）
```

## 三、数据与配置设计

### 配置文件位置（App 独立，绝不写 `09DD/config.json`）

`~/Library/Application Support/DingDingNative/config.json`

首次启动时：若文件不存在，读取 `09DD/config.json` 的**同名字段**作为初始值（一次性迁移，之后完全独立），缺失字段用内置默认值。

```json
{
  "version": 1,
  "schedule": {
    "morningTime": "08:10", "morningJitterMinutes": 5,
    "eveningTime": "17:40", "eveningJitterMinutes": 5,
    "useWorkday": true, "skipDates": []
  },
  "device": { "wifiHost": "10.0.0.156", "wifiPort": 5555, "adbPath": "auto" },
  "flow": {
    "packageName": "com.alibaba.android.rimet",
    "unlockSwipe": [500, 1500, 500, 500],
    "steps": [
      { "x": 550, "y": 2206, "jitter": 10, "waitSeconds": 5 },
      { "x": 143, "y": 898,  "jitter": 10, "waitSeconds": 15 },
      { "x": 559, "y": 1387, "jitter": 180, "waitSeconds": 15 }
    ],
    "postStepWaitSeconds": 8,
    "verifyRetries": 3,
    "successKeywords": ["打卡成功", "成功", "功"],
    "turnOffScreenAfterRun": true,
    "dryRun": false
  },
  "notify": {
    "enabled": true,
    "title": "考勤提醒",
    "successText": "今天的已完成",
    "failureText": "需要你检查一下设备",
    "showScreenshotInNotification": false
  },
  "mail": {
    "enabled": false, "smtpHost": "smtp.qq.com", "smtpPort": 465,
    "username": "", "password": "", "from": "", "to": "",
    "subjectSuccess": "已处理", "subjectFailure": "需要检查"
  }
}
```

**隐私要求落实**：`notify.successText` / `failureText` 默认值不含"打卡"二字，UI 中该字段旁标注"建议不要写敏感词"，用户可自由改。

### 历史记录

`~/Library/Application Support/DingDingNative/records.json`（数组，追加写）：

```json
{ "id":"uuid", "date":"2026-12-02", "kind":"morning|evening|manual",
  "startedAt":"ISO8601", "finishedAt":"ISO8601", "success":true,
  "deviceId":"10.0.0.156:5555|usb-serial", "transport":"wifi|usb",
  "ocrText":"...", "screenshotPath":"...", "errorMessage":null }
```

截图存 `.../DingDingNative/screenshots/YYYYMMDD_HHMMSS.png`，启动时清理 14 天前的。

## 四、核心逻辑（严格对齐 dingding.py 已跑通的流程）

### 1. ADBService

- 路径解析顺序：配置里的 `adbPath`（非 `auto` 时）→ `/opt/homebrew/bin/adb` → `/usr/local/bin/adb` → `which adb` → 报错进入诊断。
- `connectPreferred()` 返回 `(deviceId, transport)`：
  1. `adb disconnect` → `adb connect <host>:<port>` → 用 `adb devices` 校验该行状态为 `device`，成功即返回 `(host:port, .wifi)`；
  2. 失败：扫描 `adb devices` 找 USB 序列号（不含 `:port` 的行）→ `adb -s <serial> tcpip 5555` → 等 2s → 重连 → 再校验；
  3. 仍失败：直接返回 `(usbSerial, .usb)` 用 USB 完成打卡；
  4. 全失败：抛出可读错误，走失败通知 + 诊断建议。
- 所有命令用 `Process` + 超时（默认 30s，`pull` 60s），捕获 stdout/stderr，逐条写日志。

### 2. ClockInEngine 步骤序列

1. `KEYCODE_WAKEUP` → 1s → `input swipe 500 1500 500 500` → 3s
2. `am force-stop <pkg>` → 2s
3. `monkey -p <pkg> -c android.intent.category.LAUNCHER 1` → 10s
4. 按 `steps` 顺序：坐标在该步 `jitter` 内随机偏移 → `input tap x y` → 等待 `waitSeconds ±0.5s`
5. 等待 `postStepWaitSeconds`
6. `screencap -p /sdcard/screenshot.png` → `pull` 到本地
7. Vision OCR → 命中任一 `successKeywords` 即成功
8. 未命中且还有重试次数 → 从步骤 2 重来（最多 `verifyRetries` 次）
9. `am force-stop` → 按配置 `KEYCODE_POWER`
10. 写 `ClockRecord`、清理截图、发通知、按需发邮件
11. `dryRun = true` 时只打日志和通知，**不真正发 tap/不杀进程**（供你在不打扰手机的情况下试跑）

### 3. Scheduler

- 常驻计时器 15s tick。
- 计算下次触发：`基准时间 ± jitter`（分钟级随机 + 秒级随机 `0...59`），取当前时间之后最近的一个；周末（`useWorkday` 为真时）或 `skipDates` 命中则跳过当天。
- 触发时在后台队列跑引擎，运行中不重复触发。
- **漏打卡补偿**：App 启动时若今日早/晚窗口已过且无对应记录 → 菜单栏状态标红 + 弹一次通知提示"今天还没处理"，并在概览页给"现在补打"按钮。
- 菜单栏标题实时显示：`🏢 08:07`（下次时间），运行中显示 `⏳`，异常显示 `⚠️`。

### 4. 通知

- 首次启动请求授权；被拒时在诊断页给出引导。
- 打卡开始/结束各发一条（可关），文案取自配置，不拼接"打卡成功"。

### 5. 开机自启

- 主路径：`SMAppService.mainApp.register()` / `.unregister()`，UI 显示 `.enabled/.requiresApproval/.notRegistered` 真实状态。
- 回退：写 `~/Library/LaunchAgents/com.mandoli.dingdingnative.plist`（`ProgramArguments` 指向 `~/Applications/DingDingNative.app/Contents/MacOS/DingDingNative`，`RunAtLoad=true`，**绝不用 StartCalendarInterval 兜底**，避免和 App 内调度重复触发）。
- 前置条件：App 必须位于 `~/Applications` 或 `/Applications`（build.sh 默认安装到 `~/Applications`）。

## 五、UI 设计（SwiftUI，承载在真实 NSWindow）

- `LSUIElement = true`（菜单栏 App，无 Dock 图标）；打开窗口前 `NSApp.setActivationPolicy(.accessory)` + `NSApp.activate(ignoringOtherApps: true)` + `makeKeyAndOrderFront`，保证窗口能置顶获得焦点。
- 窗口关闭 = 隐藏（`windowWillClose` 里只 `orderOut`），进程与调度继续；真正退出走菜单栏「退出」。
- 菜单栏菜单项：今日状态 / 下次时间 / 立即打卡 / 演练一次 / 打开设置 / 查看日志 / 开机自启（勾选） / 退出。
- 设置窗口 `TabView` 六页：概览、时间、流程、通知、历史、诊断。
  - **概览**：下次时间+倒计时、今日已打/未打、最近一次结果、立即打卡、演练一次、测连接。
  - **时间**：上班/下班时间 + 各自浮动分钟（各占一行）、工作日开关、跳过日期列表（增删）。
  - **流程**：设备 IP/端口、adb 路径、点击步骤表格（增删行、改坐标/抖动/等待）、重试次数、成功关键词、运行后熄屏开关、演练模式开关。
  - **通知**：通知开关、标题、成功文案、失败文案（带"勿写敏感词"提示）、邮件开关与 SMTP 六项、**.eml 附件截图开关**。
  - **历史**：近 60 天日历热力图（成功/失败/未打三色）+ 成功率/连续天数 + 记录列表（点开看 OCR 文本与截图预览）+ 导出 CSV。
  - **诊断**：adb 路径与版本、`adb devices` 原始输出、ping 设备、WiFi 连接测试、USB 探测、curl SMTP 能力检测、通知授权状态、一键复制诊断报告；下方内嵌日志查看器（最后 500 行，2s 刷新）。

## 六、构建与打包

`DingDingNative/build.sh`：

1. `swiftc -O -target arm64-apple-macos13.0 Sources/**/*.swift -o build/DingDingNative \
   -framework AppKit -framework SwiftUI -framework Vision -framework UserNotifications -framework ServiceManagement`
2. 组装 `DingDingNative.app/Contents/{MacOS,Resources}`，写入 `Info.plist`（`CFBundleIdentifier=com.mandoli.dingdingnative`、`LSUIElement=1`、`LSMinimumSystemVersion=13.0`、`NSHumanReadableCopyright`）。
3. `codesign --force --deep --sign - DingDingNative.app`（ad-hoc，通知与 SMAppService 需要有效签名）。
4. 复制到 `~/Applications/DingDingNative.app`，`open` 验证。
5. `xattr -dr com.apple.quarantine` 兜底（本地构建一般不需要）。

## 七、实施步骤（依赖顺序）

1. 建 `DingDingNative/` 目录骨架 + `Info.plist` + `build.sh`，先跑通"空 SwiftUI 菜单栏 App 能编译、能出图标"。
2. `AppPaths.swift` + `AppConfig.swift`（含首启从 `09DD/config.json` 迁移、坏文件回退默认值）。
3. `ADBService.swift`（连接三级策略 + 超时 + 日志）。
4. `OCRService.swift`（Vision，中英，返回全文与是否命中关键词）。
5. `ClockInEngine.swift`（流程编排、重试、dryRun、记录落盘、截图保存）。
6. `HistoryStore.swift` + `Notifier.swift` + `MailService.swift` + `LaunchAtLogin.swift` + `Diagnostics.swift`。
7. `Scheduler.swift`（浮动时间、工作日、跳过日期、漏打补偿、菜单栏标题更新）。
8. `AppDelegate.swift` 串起状态栏与调度；`SettingsWindow.swift` + 六个 Tab。
9. `build.sh` 打包、签名、安装；跑通端到端验证。
10. 更新 `README.md`（构建、权限、通知授权、常见问题、与旧脚本的关系说明）。

## 八、验证清单

| # | 验证项 | 判据 |
|---|---|---|
| 1 | 编译 | `bash build.sh` 无 error/warning 阻断，产出 `~/Applications/DingDingNative.app` |
| 2 | 菜单栏 | 启动后菜单栏出现 🏢 图标，标题显示下次时间；Dock 无图标 |
| 3 | 设置窗口 | 点「打开设置」弹出窗口且在最前；关掉后菜单栏图标仍在；再点能重新弹出 |
| 4 | 配置持久化 | 改时间/IP/通知文案 → 退出重开，值仍在；`~/Library/Application Support/DingDingNative/config.json` 内容正确 |
| 5 | 连接诊断 | 诊断页 `adb devices` 有输出，WiFi 连接测试返回成功，复制报告可用 |
| 6 | 演练模式 | 开 `dryRun` 后点「立即打卡」，日志有完整步骤但手机无任何点击、无 force-stop |
| 7 | 真实打卡 | 关 `dryRun` 后点「立即打卡」，手机完成打卡，App 内能看到截图与 OCR 文本，记录出现在历史页 |
| 8 | 通知 | 收到系统通知，标题/正文与自定义文案一致，正文不含默认敏感词 |
| 9 | 历史统计 | 历史页热力图与成功率计算与记录一致；导出 CSV 内容正确 |
| 10 | 定时调度 | 把上班时间改为 +2 分钟、浮动 0 → 到点自动执行并产生记录 |
| 11 | 开机自启 | 勾选后系统设置「登录项」可见该 App；取消勾选后消失 |
| 12 | 隔离性 | `git status` 显示 `dingding.py`、`dingding_app.py`、`config.json` 未被修改 |

## 九、风险与应对

| 风险 | 应对 |
|---|---|
| Vision 中文识别不如 tesseract 稳 | 关键词支持多个（默认含宽松的"功"）；历史页保存完整 OCR 文本可回看；识别失败不误判为成功，走重试+失败通知 |
| 通知被系统拒权 | 诊断页显示授权状态并给「打开系统设置」按钮；同时写日志，不影响打卡 |
| `SMAppService` 要求 App 在固定位置且已签名 | `build.sh` 固定装到 `~/Applications` 并 ad-hoc 签名；UI 显示真实注册状态；失败自动回退 LaunchAgent plist |
| `curl` 的 smtps 能力缺失 | 启动/诊断时 `curl --version` 检测；不支持则邮件开关置灰并提示，不影响主流程 |
| 菜单栏 App 长期驻留内存增长 | 日志截断（>5MB 归档）、截图保留 14 天、记录只保留 12 个月，均在建 App 启动清理 |
| 用户关掉 App 导致漏打 | 菜单栏标题常显状态；退出前二次确认；重新打开时做漏打补偿提示 |
| 坐标随系统/分辨率变化 | 步骤表可视化编辑，可在诊断页「抓当前屏幕截图」辅助定位坐标（低成本加项） |

## 十、额外建议（已选入计划 / 可选）

已选入（低成本高收益）：
- **演练模式（dryRun）**：不碰手机也能验证调度与通知链路。
- **漏打卡补偿提示**：App 重启后能发现今天漏了并给一键补打。
- **截图自动清理 + 日志滚动归档**：长期驻留不撑爆磁盘。
- **历史导出 CSV**：便于自己核对月度考勤。
- **通知文案可定制**：满足你"不能直接说打卡成功"的要求。

可后续再加（本次不做，避免范围膨胀）：
- iCloud 同步历史、多设备/多地点配置切换、Touch ID 保护设置页、打卡前 5 分钟可选的"预告提醒"。
