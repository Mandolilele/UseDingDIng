# DingDing 打卡 Mac App 实施计划

## 现状研究

**现有代码**：[dingding.py](file:///Users/mandoli/code/09DD/dingding.py) 已具备完整的打卡逻辑（WiFi/USB ADB 容错、OCR 确认、邮件通知、工作日判断、时区支持），但所有配置都是硬编码常量：
- 打卡时间：默认 08:10 / 17:40
- 设备 IP：硬编码 `10.0.0.156:5555`
- 时区：默认 `Asia/Shanghai`
- 邮件配置：SMTP / 用户名 / 密码 / 收件人
- 坐标：按机型硬编码多套

**现有启动方式**：launchd plist 定时触发 `python dingding.py` + `RunAtLoad: true`（已删除）

**用户需求**：
1. 做成可以常驻的 Mac App（菜单栏图标）
2. 随系统启动
3. 可以设置参数（时间、IP、邮件、时区等）
4. 手动触发打卡

## 方案设计

**架构**：`菜单栏 App` → 读 `config.json` → 调用 `dingding.py` 的核心函数

不重写现有打卡逻辑，而是把它当"引擎"：从 `dingding.py` 里抽出可调用的函数，App 作为调度和配置层。

### 文件结构
```
09DD/
├── dingding.py          # 【改】增加 load_config() / save_config()，核心函数保持不变
├── config.json          # 【新】运行时配置，App 可读写
├── dingding_app.py      # 【新】菜单栏 App（rumps），调度 + UI + 配置
├── build_app.sh         # 【新】pyinstaller 打包脚本
├── .trae/documents/dingding_app_plan.md
└── ...
```

### 菜单栏 App 功能
| 菜单项 | 动作 |
|---|---|
| 今天打卡状态 | 显示已打/未打、最近一次结果 |
| 手动立即打卡 | `--now` 模式 |
| 设置 → 上班时间 | 输入框，保存到 config.json |
| 设置 → 下班时间 | 输入框 |
| 设置 → 设备 IP | 输入框 |
| 设置 → 时区 | 输入框，默认 Asia/Shanghai |
| 设置 → 邮件配置 | 对话框 |
| 查看日志 | 打开 tail 窗口 |
| 开机自启 | toggle，自动管理 launchd plist |
| 退出 | 正常关闭 |

### config.json 结构
```json
{
  "morning_time": "08:10",
  "evening_time": "17:40",
  "device_ip": "10.0.0.156",
  "device_port": "5555",
  "timezone": "Asia/Shanghai",
  "use_workday": true,
  "smtp_server": "smtp.qq.com",
  "smtp_port": 587,
  "smtp_username": "2955004@qq.com",
  "smtp_password": "msdpjhiivheobjie",
  "email_from": "2955004@qq.com",
  "email_to": "lichuan@cdcim.cn"
}
```

### 调度方式
App 内部用自己的定时器维护：启动时加载 config.json，根据当天的 morning_time / evening_time 计算下次触发时间，到点调用 `perform_clock_in()`。如果 App 运行时跨天，自动重算。

### 开机自启
App 提供 toggle 菜单项，自动在 `~/Library/LaunchAgents/` 下写入/删除 `com.mandoli.dingdingclicker.plist`。plist 的 `RunAtLoad` **必须保持 false**，只保留 `StartCalendarInterval`。

## 实施步骤

1. **改造 dingding.py**：增加 `load_config()` 从 config.json 覆盖硬编码常量；`main()` 签名调整为接受 config dict。所有常量改为可被配置覆盖的默认值。

2. **创建 dingding_app.py**（菜单栏 App）：
   - rumps 菜单栏图标（用 emoji 🏢 或 📱 作临时图标）
   - 配置读写（读 dingding.py 同目录的 config.json）
   - 调度循环（后台 thread 维护下次打卡时间）
   - 设置对话框（tkinter 弹窗，rumps 提供按钮 → 打开 tk 窗口）
   - 日志查看（tkinter Text 控件 + tail -f 效果）
   - 手动打卡按钮（调 dingding.perform_clock_in 或子进程调用）
   - 开机自启 toggle（管理 launchd plist）
   - 启动时检查 config.json 是否存在，不存在则从 dingding.py 里的常量生成默认值

3. **测试**：手动运行 `python dingding_app.py`，验证
   - 菜单栏出现
   - 设置能改、能保存、重启 App 还在
   - 立即打卡能跑通
   - 时间窗口正确计算

4. **build_app.sh 打包脚本**：pyinstaller 生成 `.app`，包含所有依赖（psutil、pytesseract、PIL、rumps）

## 依赖与注意事项

| 项目 | 说明 |
|---|---|
| rumps | `pip install rumps`，macOS 原生菜单栏支持；Tkinter 用于设置对话框 |
| pyinstaller | `pip install pyinstaller`，`--onefile --windowed` 打包 |
| pytesseract + tesseract | App 运行需要系统 tesseract 二进制；PyInstaller 打包时需通过 `--add-data` 带上 tessdata |
| adb | 不打包，保持从 `/opt/homebrew/bin/adb` 或 PATH 查找 |
| launchd plist | App 运行时动态生成，路径固定 `~/Library/LaunchAgents/com.mandoli.dingdingclicker.plist` |
| 配置文件位置 | App 同目录 `config.json`（方便开发时直接改），或放到 `~/Library/Application Support/DingDingClicker/config.json`（更规范） |
| Python 运行时 | 开发时用 `/opt/anaconda3/bin/python`；PyInstaller 打包后自带 |

## 验证清单

- [ ] 菜单栏图标出现，点击展开菜单
- [ ] 修改上班/下班时间后保存重启仍在
- [ ] 修改设备 IP 后立即生效
- [ ] 立即打卡按钮能正常跑完整个流程
- [ ] 调度在正确时间触发（可通过改时间到 1 分钟后验证）
- [ ] 开机自启 toggle 能正确写入/删除 plist
- [ ] plist 不含 RunAtLoad
- [ ] 日志查看窗口能看到最新日志
- [ ] `python dingding.py --now` 作为独立脚本仍能跑

## 风险与应对

| 风险 | 应对 |
|---|---|
| PyInstaller 打包 pytesseract/tesseract 复杂 | 初期不打包，先跑源码；打包时用 `--add-binary` 带 tessdata |
| App 没运行 → 错过打卡 | launchd 保留兜底：即使 App 没开，launchd 也会在固定时间触发 `dingding.py --now`；App 和 launchd 并存不冲突 |
| rumps 安装失败 | 降级为 tkinter 托盘 + `overrideredirect(True)` 模拟 |
| 配置文件损坏 | 启动时 try/except，损坏时回退到 dingding.py 里的硬编码默认值 |
