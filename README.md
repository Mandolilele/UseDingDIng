# DingDing Auto Clock-In

这是一个用于自动执行钉钉打卡的 Python 脚本项目。脚本通过 ADB 连接 Android 手机，执行解锁、启动钉钉、点击打卡、截图识别和邮件通知等流程。

当前脚本兼容 `macOS` 和 `Windows`。

## 文件说明

- `dingding.py`: 主脚本
- `requirements.txt`: Python 依赖
- `skip_dates.txt`: 免打卡日期清单，一行一个日期

## Python 依赖安装

```bash
pip install -r requirements.txt
```

依赖内容：

- `Pillow`
- `psutil`
- `pytesseract`

## 系统依赖

除了 Python 依赖，还需要安装以下工具：

- `adb`
- `tesseract`
- 中文 OCR 数据 `chi_sim`

脚本的查找顺序如下：

1. 环境变量
2. 系统 `PATH`
3. 常见安装目录

支持的环境变量：

- `ADB_PATH`: 指向 `adb` 可执行文件
- `TESSERACT_CMD`: 指向 `tesseract` 可执行文件
- `TESSDATA_PREFIX`: 指向 `tessdata` 目录

## macOS 安装建议

如果你使用 Homebrew：

```bash
brew install android-platform-tools
brew install tesseract tesseract-lang
```

安装完成后可验证：

```bash
adb version
tesseract --version
```

如果 `chi_sim.traineddata` 不在默认目录，可以手动设置：

```bash
export TESSDATA_PREFIX=/opt/homebrew/share/tessdata
```

## Windows 安装建议

### 1. 安装 ADB

可安装 Android SDK Platform Tools，并确保 `adb.exe` 满足以下任一条件：

- 已加入系统 `PATH`
- 放在脚本会自动搜索的常见目录
- 设置环境变量 `ADB_PATH`

示例：

```powershell
setx ADB_PATH "C:\Android\platform-tools\adb.exe"
```

### 2. 安装 Tesseract OCR

安装 Tesseract for Windows，并确保：

- `tesseract.exe` 已加入系统 `PATH`
- 或设置环境变量 `TESSERACT_CMD`

示例：

```powershell
setx TESSERACT_CMD "C:\Program Files\Tesseract-OCR\tesseract.exe"
setx TESSDATA_PREFIX "C:\Program Files\Tesseract-OCR\tessdata"
```

另外请确认 `tessdata` 目录中存在：

```txt
chi_sim.traineddata
```

## 运行方式

直接运行，使用默认时间：

```bash
python dingding.py
```

指定上午和下午基准时间：

```bash
python dingding.py --morning 08:10 --evening 17:40
```

立即执行，不等待随机时间：

```bash
python dingding.py --now
```

在 macOS / Linux 上也可以使用：

```bash
python3 dingding.py
```

## 命令行参数

- `--morning HH:MM`: 设置上午基准时间
- `--evening HH:MM`: 设置下午基准时间
- `--now`: 立即执行打卡流程

## 免打卡日期清单

脚本会读取同目录下的 `skip_dates.txt`。

格式要求：

- 一行一个日期
- 日期格式为 `YYYY-MM-DD`
- 空行会忽略
- 以 `#` 开头的行会视为注释

示例：

```txt
# 节假日免打卡
2026-04-06
2026-05-01
2026-10-01
```

如果当天命中该清单，脚本会直接退出，不执行打卡。

注意：

- `--now` 模式下不会跳过，会强制立即执行

## 运行前需要确认的内容

- 手机已经开启 USB 调试
- ADB 可以连接到手机
- `DEVICE_IP` 和 `DEVICE_PORT` 配置正确
- `COORDINATES` 坐标适合你的手机分辨率和钉钉界面
- 邮件服务器账号配置正确

## 当前脚本中的可配置项

在 [dingding.py](/Users/mandoli/code/09DD/dingding.py) 里你通常需要关注这些配置：

- `COORDINATES`
- `DEVICE_IP`
- `DEVICE_PORT`
- 邮件 SMTP 配置
- `USEDELAYTIME`
- `useworkday`

## 验证

可先执行语法检查：

```bash
python -m py_compile dingding.py
```

## 说明

这个项目当前仍依赖固定点击坐标，因此更换手机、分辨率、系统缩放或钉钉界面版本后，可能需要重新调整坐标。
