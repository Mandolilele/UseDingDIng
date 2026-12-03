# DingDingNative 1.0.0

macOS 菜单栏原生打卡应用首个正式版本。

## 这是什么

一个常驻 macOS 菜单栏的钉钉自动打卡工具。通过 ADB 驱动 Android 手机完成解锁、拉起钉钉、按配置坐标点击、截图 OCR 校验，并把结果推送到系统通知和邮件。

完全独立实现，不依赖也不调用仓库里的 `dingding.py`。

## 主要特性

- **菜单栏常驻**：无 Dock 图标，关闭设置窗口只隐藏，调度继续运行
- **随系统启动**：首次启动自动注册为登录项（`SMAppService`）
- **时间可浮动**：上下班各设基准时间 + 前后浮动分钟数，同一天内浮动值固定，不会每 15 秒乱跳
- **步骤可视化**：点击坐标、抖动范围、等待时长全部可编辑，每一步可单独启用/停用
- **三档连接策略**：Wi-Fi ADB → USB 执行 `adb tcpip 5555` 补救 → 直接用 USB
- **OCR 校验**：使用系统 Vision 框架，不依赖 tesseract，无需装语言包
- **隐私友好的通知**：文案自定义，默认使用「今天的已完成」这类中性表述
- **邮件通知**：可选附截图，走系统 curl，QQ 邮箱显式走 `AUTH LOGIN`
- **打卡日历**：两个月历视图 + 近 30 天记录 + 截图详情 + CSV 导出
- **诊断面板**：adb、设备、网络、SMTP、通知授权、开机自启逐项自检，内置日志窗口
- **北京时间**：所有调度按 `Asia/Shanghai` 计算，与 Mac 时区无关
- **错过保护**：只在计划时间后 30 分钟内自动执行，Mac 长时间休眠唤醒后不会半夜补卡

## 安装

1. 下载 `DingDingNative-1.0.0-macos-arm64.zip`
2. 解压得到 `DingDingNative.app`
3. 拖到 `~/Applications`（个人 Applications，不是系统的 `/Applications`）

### 首次打开被系统拦住怎么办

本版本使用 ad-hoc 签名，未做 Apple 公证，首次打开会被 Gatekeeper 拦截。任选其一：

- **右键** App → 「打开」→ 在弹窗里再点「打开」
- 或执行：

```bash
xattr -dr com.apple.quarantine ~/Applications/DingDingNative.app
```

### 校验下载完整性

```bash
shasum -a 256 DingDingNative-1.0.0-macos-arm64.zip
# 应输出 2b23ba0c4b242050db22967e7fac6cc506b83d34a8795d8b5aeada037f37ae70
```

## 系统要求

- macOS 13 (Ventura) 及以上，arm64（Apple Silicon）
- 一台已开启 USB 调试的 Android 手机
- `adb`：`brew install android-platform-tools`
- 不需要 `tesseract`，OCR 使用系统 Vision

## 首次配置

启动后设置窗口会自动弹出，按顺序走一遍：

1. **流程** → 确认 WiFi IP / 端口，点「自动探测」填好 adb 路径，点「测试连接」
2. **流程** → 「抓取当前屏幕截图」，对着截图核对三个点击坐标（默认值是按某台设备标定的）
3. **流程** → 勾上「演练模式」跑一次，确认步骤计划正确再取消
4. **时间** → 设置上下班基准时间与浮动分钟，按需添加跳过日期区间
5. **通知** → 填通知文案；要用邮件才需要填 SMTP
6. **诊断** → 「运行诊断」，确认所有检查项为绿色

## 数据目录

```
~/Library/Application Support/DingDingNative/
├── config.json      # 配置
├── records.json     # 打卡记录（保留 365 天）
├── app.log          # 日志（5MB 轮转）
└── screenshots/     # 打卡截图（保留 14 天）
```

## 从旧版 Python 脚本迁移

首次启动会读取仓库根目录的 `config.json`（旧版配置）作为初始值，**只读，不修改原文件**。迁移内容：上下班时间、设备 IP/端口、SMTP 账号与收件人。注意 587 端口会自动转成 465。

迁移完成后两套系统互不相干。**不要同时启用两套的定时任务**，否则会重复打卡。旧版开机自启任务如果还在，建议先停掉：

```bash
launchctl unload ~/Library/LaunchAgents/com.mandoli.dingdingclicker.plist
```

## 已知限制

- 仅提供 arm64 构建，Intel Mac 需自行编译
- 未公证，需要按上面的方式绕过 Gatekeeper
- 点击坐标与手机分辨率、系统缩放、钉钉界面版本强相关，换机后必须重新标定
- 仅在计划时间后 30 分钟内自动执行，更晚不会补卡（会发漏卡提醒）
- 需要手机保持解锁密码可用、无障碍未被限制

## 从源码构建

```bash
git clone https://github.com/Mandolilele/UseDingDIng.git
cd UseDingDIng/DingDingNative
bash build.sh --run
```

只需要 Xcode 命令行工具，没有 Xcode 工程，也没有第三方依赖。
