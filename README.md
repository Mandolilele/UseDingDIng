# 钉钉自动打卡（DingDing Auto Clock-In）

通过 ADB 连接 Android 手机，自动解锁、拉起钉钉、点击打卡、截图 OCR 校验，并把结果发到通知和邮箱。

仓库里有两套独立实现，任选其一，**不要同时运行**：

| 方案 | 目录 | 适用 |
| --- | --- | --- |
| 原生 macOS App（推荐） | `DingDingNative/` | Swift + SwiftUI，菜单栏常驻、随系统启动、带设置界面 |
| Python 脚本（旧版） | `dingding.py` / `dingding_app.py` | 跨 macOS / Windows，命令行或简易界面 |

两套系统互不依赖：原生 App 不 import、不调用 `dingding.py`，只在首次启动时读取一次旧的 `config.json` 作为初始值（只读，不修改）。

---

## 一、原生 macOS App

菜单栏常驻的原生应用，无 Dock 图标。

### 下载安装

直接下载打包好的版本（macOS 13+，Apple Silicon）：

**[DingDingNative 1.0.0](https://github.com/Mandolilele/UseDingDIng/releases/latest)** → 下载 `DingDingNative-1.0.0-macos-arm64.zip`，解压后拖到 `~/Applications`。

首次打开会被 Gatekeeper 拦截（未做 Apple 公证），右键点 App →「打开」即可，或执行：

```bash
xattr -dr com.apple.quarantine ~/Applications/DingDingNative.app
```

发行说明见 [RELEASE_NOTES.md](DingDingNative/RELEASE_NOTES.md)。

### 从源码构建

```bash
cd DingDingNative
bash build.sh          # 编译 + 打包 + ad-hoc 签名 + 安装到 ~/Applications
bash build.sh --run    # 同上，并立即启动
```

只需要 Xcode 命令行工具（`/usr/bin/swiftc`），没有 Xcode 工程，也没有第三方依赖。

### 功能

- 菜单栏图标与 App 图标一致，可显示/隐藏下次打卡时间
- 关闭窗口只隐藏，调度继续运行
- 上下班时间支持前后浮动，同一天内浮动值固定
- 点击步骤可视化编排，每步可单独启用/停用，坐标带随机抖动
- 打卡结果用系统 Vision OCR 校验，无需 tesseract
- 系统通知文案可自定义，邮件可附截图
- 打卡日历、近 30 天记录、CSV 导出
- 连接诊断面板与内置日志查看
- 首次启动自动注册开机自启（系统登录项）

### 数据目录

```
~/Library/Application Support/DingDingNative/
├── config.json      # 配置
├── records.json     # 打卡记录
├── app.log          # 日志
└── screenshots/     # 截图（保留 14 天）
```

所有调度按北京时间执行，与 Mac 自身时区无关。

详细说明见 [DingDingNative/README.md](DingDingNative/README.md)。

---

## 二、Python 脚本（旧版）

### 文件

- `dingding.py`: 主脚本
- `dingding_app.py`: 菜单栏壳（rumps + Tkinter）
- `build_app.sh`: PyInstaller 打包脚本
- `requirements.txt`: Python 依赖
- `skip_dates.txt`: 免打卡日期清单，一行一个日期
- `config.json`: 配置文件（已在 `.gitignore` 中排除，需自行创建）

### 依赖安装

```bash
pip install -r requirements.txt
```

依赖：`Pillow`、`psutil`、`pytesseract`。

系统依赖：

- `adb`
- `tesseract`
- 中文 OCR 数据 `chi_sim`

查找顺序：环境变量 → 系统 `PATH` → 常见安装目录。支持的环境变量：

- `ADB_PATH`: 指向 `adb` 可执行文件
- `TESSERACT_CMD`: 指向 `tesseract` 可执行文件
- `TESSDATA_PREFIX`: 指向 `tessdata` 目录

### macOS 安装建议

```bash
brew install android-platform-tools
brew install tesseract tesseract-lang
adb version && tesseract --version
```

如果 `chi_sim.traineddata` 不在默认目录：

```bash
export TESSDATA_PREFIX=/opt/homebrew/share/tessdata
```

### Windows 安装建议

1. 安装 Android SDK Platform Tools，确保 `adb.exe` 在 `PATH` 中，或设置：

```powershell
setx ADB_PATH "C:\Android\platform-tools\adb.exe"
```

2. 安装 Tesseract，确保 `tesseract.exe` 在 `PATH` 中，或设置：

```powershell
setx TESSERACT_CMD "C:\Program Files\Tesseract-OCR\tesseract.exe"
setx TESSDATA_PREFIX "C:\Program Files\Tesseract-OCR\tessdata"
```

并确认 `tessdata` 目录中存在 `chi_sim.traineddata`。

### 运行方式

```bash
python dingding.py                                  # 使用默认时间
python dingding.py --morning 08:10 --evening 17:40  # 指定基准时间
python dingding.py --now                            # 立即执行
python dingding_app.py                              # 菜单栏界面版（macOS）
```

### 命令行参数

- `--morning HH:MM`: 上午基准时间
- `--evening HH:MM`: 下午基准时间
- `--now`: 立即执行打卡流程

### 免打卡日期清单

读取同目录下的 `skip_dates.txt`：

- 一行一个日期，格式 `YYYY-MM-DD`
- 空行忽略，`#` 开头为注释
- `--now` 模式下不跳过，强制执行

```txt
# 节假日免打卡
2026-04-06
2026-05-01
2026-10-01
```

### 需要注意的配置

在 [dingding.py](dingding.py) 中通常要关注：

- `COORDINATES`
- `DEVICE_IP`
- `DEVICE_PORT`
- 邮件 SMTP 配置
- `USEDELAYTIME`
- `useworkday`

### 语法检查

```bash
python -m py_compile dingding.py
```

---

## 通用注意事项

- 手机需开启 USB 调试，并允许 ADB 调试
- 首次连接需要在手机上确认授权
- 点击坐标与手机分辨率、系统缩放、钉钉界面版本强相关，换机后需要重新标定
- 同一个上网环境下，Wi-Fi ADB 更稳；连不上时会回退到 USB
- 两套系统同时启用会产生重复打卡，请只保留一套的定时任务
