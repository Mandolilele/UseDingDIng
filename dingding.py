'''
这段 Python 脚本旨在自动化钉钉 (DingDing) 应用的操作，通过模拟用户的点击操作，实现特定任务的自动化执行。
该脚本可以解锁设备屏幕、启动钉钉应用、执行指定的点击操作、关闭钉钉应用并熄灭屏幕。用户可以通过命令行参数设置上午和下午的基准时间，
脚本会在基准时间的前后一定范围内随机选择时间点执行任务。此外，脚本还支持日志记录功能，记录操作的详细信息。

主要功能
解锁屏幕：通过 ADB 命令解锁设备屏幕。
启动钉钉应用：使用 monkey 命令启动钉钉应用。
点击操作：在指定坐标位置模拟点击操作。
关闭钉钉应用：强制停止钉钉应用。
熄灭屏幕：模拟按下电源键熄灭屏幕。
随机时间执行：在指定基准时间的前后一定范围内随机选择时间点执行任务。
日志记录：记录每个步骤的详细信息到日志文件中。

命令行说明
直接运行，使用默认时间：
python3 dingding.py

指定上午和下午基准时间：
python3 dingding.py --morning 08:10 --evening 17:40

立即执行打卡，不等待随机时间：
python3 dingding.py --now

参数说明：
--morning HH:MM  设置上午基准时间
--evening HH:MM  设置下午基准时间
--now            立即执行打卡流程

免打卡日期清单：
程序会读取同目录下的 skip_dates.txt。
文件使用简单 txt 格式，一行一个日期，格式为 YYYY-MM-DD。
命中的日期会直接跳过打卡，适合处理“工作日但实际上是节假日”的情况。

skip_dates.txt 示例：
2026-05-01
2026-10-01

跨平台说明：
脚本兼容 macOS 和 Windows。
ADB 路径优先读取环境变量 ADB_PATH；如果未设置，会自动查找系统 PATH 和常见安装目录。
Tesseract 路径优先读取环境变量 TESSERACT_CMD；如果未设置，会自动查找系统 PATH 和常见安装目录。
如需中文 OCR 数据目录，可通过环境变量 TESSDATA_PREFIX 指定。

v1.0 20240516
v1.1 加入了截屏确认发送邮件确认功能.还有防止程序反复被调用的功能
lee chuan
'''
import os
import sys
import json
import time
import random
import argparse
import subprocess
import shutil
from datetime import datetime, timedelta
from zoneinfo import ZoneInfo, ZoneInfoNotFoundError
from pathlib import Path
import smtplib
from email.message import EmailMessage
import pytesseract
from PIL import Image
import psutil

USEDELAYTIME = True

useworkday = True
# useworkday = False

# 钉钉应用的包名
DINGDING_PACKAGE = "com.alibaba.android.rimet"

# 需要点击的坐标,这个数据需要自己在手机工程模式下去找,比划一下就搞定了.
COORDINATES = [(550, 2206),(143,898), (559, 1387)] # for xiaomi 12 pro & 红米note 7 pro
# COORDINATES = [(433, 2206),(143,898)] # for xiaomi 12 pro & 红米note 7 pro
# COORDINATES = [(544, 2268),(150,980)] # for hongmi note 7 pro, 不实际打卡，只是关闭应用
# COORDINATES = [(531, 1700),(136,1022), (539, 1023)]  # for huawei
COORDINATES2 =[(775,1888),(551,2083)]   # for kill dingding app manual
# COORDINATES = [(544, 2268),(150,980)]
RANDOM_CLICK_AREAS = {
    (433, 2206): 10,
    (143, 898): 10,
    (559, 1387): 180,
}
CLICK_DELAY_SECONDS = 15
CLICK_DELAY_JITTER_SECONDS = 0.5

# 设备连接信息
DEVICE_IP = "10.0.0.156"
# DEVICE_IP = "10.0.0.168"
# DEVICE_IP = "192.168.40.122"
DEVICE_PORT = "5555"
device_ip = f"{DEVICE_IP}:{DEVICE_PORT}"

# 邮件配置
SMTP_SERVER = 'smtp.qq.com'
SMTP_PORT = 587
SMTP_USERNAME = '2955004@qq.com'
SMTP_PASSWORD = 'msdpjhiivheobjie'
EMAIL_FROM = '2955004@qq.com'
# EMAIL_TO = '2955004@qq.com'
EMAIL_TO = 'lichuan@cdcim.cn'
EMAIL_SUBJECT = 'DingDing Screenshot Result'

BASE_DIR = Path(__file__).resolve().parent
LOG_FILE = BASE_DIR / "dingdingclicker.log"
LEGACY_LOG_FILE = BASE_DIR / "dingdingpylog.log"
SCREENSHOT_DIR = BASE_DIR / "screenshot"
SKIP_DATES_FILE = BASE_DIR / "skip_dates.txt"
LOG_RETENTION_DAYS = 30
SCREENSHOT_RETENTION_DAYS = 14
LOG_MAX_BYTES = 5 * 1024 * 1024
ADB_CANDIDATE_PATHS = [
    Path("/opt/homebrew/bin/adb"),
    Path("/usr/local/bin/adb"),
    Path("C:/platform-tools/adb.exe"),
    Path("C:/Android/platform-tools/adb.exe"),
    Path.home() / "AppData/Local/Android/Sdk/platform-tools/adb.exe",
]
TESSERACT_CANDIDATE_PATHS = [
    Path("/opt/homebrew/bin/tesseract"),
    Path("/usr/local/bin/tesseract"),
    Path("C:/Program Files/Tesseract-OCR/tesseract.exe"),
    Path("C:/Program Files (x86)/Tesseract-OCR/tesseract.exe"),
]
TESSDATA_CANDIDATE_PATHS = [
    Path("/opt/homebrew/share/tessdata"),
    Path("/usr/local/share/tessdata"),
    Path("C:/Program Files/Tesseract-OCR/tessdata"),
    Path("C:/Program Files (x86)/Tesseract-OCR/tessdata"),
]
ADB_PATH = None
DEFAULT_TIMEZONE = "Asia/Shanghai"
TIMEZONE = ZoneInfo(DEFAULT_TIMEZONE)
CONFIG_FILE = BASE_DIR / "config.json"

DEFAULT_CONFIG = {
    "morning_time": "08:10",
    "evening_time": "17:40",
    "morning_jitter_minutes": 5,
    "evening_jitter_minutes": 5,
    "device_ip": DEVICE_IP,
    "device_port": DEVICE_PORT,
    "timezone": DEFAULT_TIMEZONE,
    "use_workday": useworkday,
    "smtp_server": SMTP_SERVER,
    "smtp_port": SMTP_PORT,
    "smtp_username": SMTP_USERNAME,
    "smtp_password": SMTP_PASSWORD,
    "email_from": EMAIL_FROM,
    "email_to": EMAIL_TO,
}


def load_config():
    """从 config.json 加载配置，覆盖模块级常量。文件不存在或损坏时回退到默认值。"""
    cfg = dict(DEFAULT_CONFIG)
    if CONFIG_FILE.exists():
        try:
            with open(CONFIG_FILE, "r", encoding="utf-8") as f:
                cfg.update(json.load(f))
        except (json.JSONDecodeError, OSError) as e:
            print(f"[dingding] config.json 读取失败，使用默认值: {e}")
    # 应用配置到模块级常量
    global DEVICE_IP, DEVICE_PORT, device_ip
    global SMTP_SERVER, SMTP_PORT, SMTP_USERNAME, SMTP_PASSWORD
    global EMAIL_FROM, EMAIL_TO
    global useworkday, TIMEZONE, DEFAULT_TIMEZONE
    DEVICE_IP = cfg["device_ip"]
    DEVICE_PORT = cfg["device_port"]
    device_ip = f"{DEVICE_IP}:{DEVICE_PORT}"
    SMTP_SERVER = cfg["smtp_server"]
    SMTP_PORT = cfg["smtp_port"]
    SMTP_USERNAME = cfg["smtp_username"]
    SMTP_PASSWORD = cfg["smtp_password"]
    EMAIL_FROM = cfg["email_from"]
    EMAIL_TO = cfg["email_to"]
    useworkday = cfg["use_workday"]
    DEFAULT_TIMEZONE = cfg["timezone"]
    TIMEZONE = ZoneInfo(DEFAULT_TIMEZONE)
    return cfg


def save_config(cfg):
    """保存配置到 config.json，字段缺失时用默认值补齐。"""
    merged = dict(DEFAULT_CONFIG)
    merged.update(cfg)
    with open(CONFIG_FILE, "w", encoding="utf-8") as f:
        json.dump(merged, f, ensure_ascii=False, indent=2)
    return merged


def current_time():
    """返回指定时区的当前时间，默认使用北京时间。"""
    return datetime.now(TIMEZONE)


def append_log_line(message):
    with open(LOG_FILE, "a", encoding="utf-8") as log_file:
        log_file.write(f"{current_time().isoformat(sep=' ', timespec='seconds')}: {message}\n")


# 日志记录函数
def log(message):
    append_log_line(message)


def console(message):
    if sys.stdout and sys.stdout.isatty():
        print(message)


def resolve_executable(env_var_name, command_name, candidate_paths):
    env_path = os.environ.get(env_var_name)
    if env_path:
        path = Path(env_path).expanduser()
        if path.exists():
            return str(path)

    found = shutil.which(command_name)
    if found:
        return found

    for candidate in candidate_paths:
        if candidate.exists():
            return str(candidate)

    return None


def configure_platform_dependencies():
    global ADB_PATH

    ADB_PATH = resolve_executable("ADB_PATH", "adb", ADB_CANDIDATE_PATHS)
    if not ADB_PATH:
        raise FileNotFoundError(
            "adb not found. Set ADB_PATH or add adb to PATH."
        )

    tesseract_path = resolve_executable(
        "TESSERACT_CMD", "tesseract", TESSERACT_CANDIDATE_PATHS
    )
    if tesseract_path:
        pytesseract.pytesseract.tesseract_cmd = tesseract_path

    if not os.environ.get("TESSDATA_PREFIX"):
        for candidate in TESSDATA_CANDIDATE_PATHS:
            if candidate.exists():
                os.environ["TESSDATA_PREFIX"] = str(candidate)
                break


def adb_command(*args, device_id=None):
    if not ADB_PATH:
        raise RuntimeError("ADB_PATH is not configured")

    command = [ADB_PATH]
    if device_id:
        command.extend(["-s", device_id])
    command.extend(args)
    return command


def run_adb(*args, device_id=None, capture_output=False):
    return subprocess.run(
        adb_command(*args, device_id=device_id),
        capture_output=capture_output,
        text=True,
    )


def load_skip_dates():
    if not SKIP_DATES_FILE.exists():
        SKIP_DATES_FILE.touch()
        log(f"Created skip dates file: {SKIP_DATES_FILE}")
        return set()

    skip_dates = set()
    with open(SKIP_DATES_FILE, "r", encoding="utf-8") as file:
        for line_number, raw_line in enumerate(file, start=1):
            line = raw_line.strip()
            if not line or line.startswith("#"):
                continue

            try:
                skip_dates.add(datetime.strptime(line, "%Y-%m-%d").date())
            except ValueError:
                log(
                    f"Invalid skip date format at line {line_number}: {line}. Expected YYYY-MM-DD"
                )

    return skip_dates


def cleanup_old_artifacts():
    SCREENSHOT_DIR.mkdir(exist_ok=True)

    if LEGACY_LOG_FILE.exists() and LEGACY_LOG_FILE != LOG_FILE:
        legacy_content = LEGACY_LOG_FILE.read_text(encoding="utf-8", errors="ignore").strip()
        if legacy_content:
            append_log_line("Merged legacy log file: dingdingpylog.log")
            with open(LOG_FILE, "a", encoding="utf-8") as log_file:
                log_file.write(legacy_content)
                if not legacy_content.endswith("\n"):
                    log_file.write("\n")
        LEGACY_LOG_FILE.unlink()

    if LOG_FILE.exists() and LOG_FILE.stat().st_size > LOG_MAX_BYTES:
        archive_name = f"{LOG_FILE.stem}_{current_time().strftime('%Y%m%d_%H%M%S')}{LOG_FILE.suffix}"
        LOG_FILE.rename(LOG_FILE.with_name(archive_name))

    cutoff = time.time() - LOG_RETENTION_DAYS * 86400
    for old_log in BASE_DIR.glob(f"{LOG_FILE.stem}_*{LOG_FILE.suffix}"):
        if old_log.is_file() and old_log.stat().st_mtime < cutoff:
            old_log.unlink()

    screenshot_cutoff = time.time() - SCREENSHOT_RETENTION_DAYS * 86400
    for screenshot in SCREENSHOT_DIR.glob("*.png"):
        if screenshot.is_file() and screenshot.stat().st_mtime < screenshot_cutoff:
            screenshot.unlink()

# 检查是否已有相同的脚本在运行
def is_already_running():
    script_name = os.path.basename(__file__)
    for proc in psutil.process_iter(['pid', 'name', 'cmdline']):
        if script_name in proc.info['cmdline'] and proc.info['pid'] != os.getpid():
            return True
    return False

# 解锁屏幕
def unlock_screen(device_id=None):
    log("Unlocking screen")
    console(">>>Unlocking screen")
    # 唤醒屏幕
    result = run_adb("shell", "input", "keyevent", "KEYCODE_WAKEUP", device_id=device_id)
    log(f"Wakeup result: {result.returncode}")
    time.sleep(1)
    # 滑动解锁（从屏幕底部向上滑动）
    result = run_adb("shell", "input", "swipe", "500", "1500", "500", "500", device_id=device_id)
    log(f"Swipe result: {result.returncode}")
    time.sleep(3)

# 启动钉钉应用
def launch_dingding(device_id=None):
    log(f"Launching DingDing")
    console(">>>Launching DingDing")
    result = run_adb(
        "shell",
        "monkey",
        "-p",
        DINGDING_PACKAGE,
        "-c",
        "android.intent.category.LAUNCHER",
        "1",
        device_id=device_id,
    )
    log(f"Launch result: {result.returncode}")
    time.sleep(10)  # 等待应用启动

# 生成圆形范围内的随机点击坐标
def get_randomized_click_coordinate(x, y):
    radius = RANDOM_CLICK_AREAS.get((x, y))
    if not radius:
        return x, y

    offset_x = random.randint(-radius, radius)
    max_offset_y = int((radius ** 2 - offset_x ** 2) ** 0.5)
    offset_y = random.randint(-max_offset_y, max_offset_y)
    return x + offset_x, y + offset_y


# 点击指定坐标
def click_coordinates(cor1, device_id=None):
    for x, y in cor1:
        click_x, click_y = get_randomized_click_coordinate(x, y)
        if (click_x, click_y) == (x, y):
            log(f"Clicking coordinates ({x}, {y})")
            console(f">>>Clicking coordinates ({x}, {y})")
        else:
            log(f"Clicking randomized coordinates ({click_x}, {click_y}) from ({x}, {y})")
            console(f">>>Clicking randomized coordinates ({click_x}, {click_y}) from ({x}, {y})")
        result = run_adb("shell", "input", "tap", str(click_x), str(click_y), device_id=device_id)
        log(f"Click result: {result.returncode}")
        delay_seconds = random.uniform(
            CLICK_DELAY_SECONDS - CLICK_DELAY_JITTER_SECONDS,
            CLICK_DELAY_SECONDS + CLICK_DELAY_JITTER_SECONDS,
        )
        log(f"Waiting {delay_seconds:.2f} seconds after click")
        time.sleep(delay_seconds)  # 等待n秒以避免操作太快

# 截图
def take_screenshot(device_id=None):
    timestamp = current_time().strftime('%Y%m%d_%H%M%S')
    screenshot_path = SCREENSHOT_DIR / f"screenshot_{timestamp}.png"
    log(f"Taking screenshot: {screenshot_path}")
    console(f">>>Taking screenshot: {screenshot_path}")
    result = run_adb("shell", "screencap", "-p", "/sdcard/screenshot.png", device_id=device_id)
    log(f"Screencap result: {result.returncode}")
    result = run_adb("pull", "/sdcard/screenshot.png", str(screenshot_path), device_id=device_id)
    log(f"Pull result: {result.returncode}")
    return str(screenshot_path)

def check_success_in_screenshot(image_path):
    """检查截图中是否包含'打卡成功'字样"""
    try:
        image = Image.open(image_path)
        text = pytesseract.image_to_string(image, lang='chi_sim')
        log(f"OCR识别结果: {text}")
        console(f">>>OCR识别结果: {text}")
        return "功" in text
    except Exception as e:
        log(f"OCR识别失败: {e}")
        console(f">>>OCR识别失败: {e}")
        return False

# 发送邮件
def send_email_with_screenshot(screenshot_path, mailtext):
    msg = EmailMessage()
    msg['From'] = EMAIL_FROM
    msg['To'] = EMAIL_TO
    console("mailtext:" + mailtext)
    if "功" in mailtext:  # 打卡成功
        msg['Subject'] = "DDDone"
        msg.set_content(mailtext)
        # msg.set_content("打卡成功")
    else:  # 打卡失败
        msg['Subject'] = "UnDone"
        msg.set_content(f"打卡失败\n{mailtext}")
        # 失败时附加截图以便查看问题
        if os.path.exists(screenshot_path):
            with open(screenshot_path, 'rb') as f:
                img_data = f.read()
                msg.add_attachment(img_data, maintype='image', 
                                 subtype='png', 
                                 filename=os.path.basename(screenshot_path))

    try:
        with smtplib.SMTP(SMTP_SERVER, SMTP_PORT) as server:
            server.starttls()
            server.login(SMTP_USERNAME, SMTP_PASSWORD)
            server.send_message(msg)
    except Exception as e:
        log(f"Failed to send email: {e}")
        console(f">>>Failed to send email: {e}")
    else:
        log("Email sent successfully")
        console(">>>Email sent")

# 杀掉钉钉应用
def kill_dingding(device_id=None):
    log(f"Killing DingDing")
    console(">>>Killing DingDing")
    result = run_adb("shell", "am", "force-stop", DINGDING_PACKAGE, device_id=device_id)
    log(f"Kill result: {result.returncode}")
    console(f">>>Killed result: {result.returncode}")
    return result.returncode

# 熄灭屏幕
def turn_off_screen(device_id=None):
    log(f"Turning off screen at {current_time()}")
    console(">>>Turning off screen")
    result = run_adb("shell", "input", "keyevent", "KEYCODE_POWER", device_id=device_id)
    log(f"Screen off result: {result.returncode}")

# 生成随机时间，确保不在指定时间点
def get_random_time(base_time, minute_range, exclude_minute):
    while True:
        minute = (base_time.minute + random.randint(*minute_range)) % 60
        second = random.randint(0, 59)
        random_time = base_time.replace(minute=minute, second=second, microsecond=0)
        if random_time.minute != exclude_minute:
            return random_time

# 测试 USB 连接
def test_usb_connection():
    """测试 USB 连接"""
    log("测试 USB 连接...")
    console(">>>测试 USB 连接...")
    
    # 列出已连接的设备
    result = run_adb("devices", capture_output=True)
    log(f"已连接设备列表:\n{result.stdout}")
    
    # 查找USB设备（非WiFi设备）
    lines = result.stdout.strip().split('\n')
    usb_device = None
    for line in lines[1:]:  # 跳过第一行标题
        if line and not device_ip in line and "device" in line:
            usb_device = line.split()[0]  # 获取设备ID
            break
    
    if usb_device:
        log(f"USB 连接成功！设备ID: {usb_device}")
        console(f">>>USB 连接成功！设备ID: {usb_device}")
        return usb_device  # 返回设备ID而不是布尔值
    else:
        log("USB 连接失败或未检测到USB设备")
        console(">>>USB 连接失败或未检测到USB设备")
        return None  # 返回None表示没有找到USB设备

# 测试 WiFi 连接
def test_wifi_connection():
    """测试 WiFi 连接"""
    log("测试 WiFi 连接...")
    console(">>>测试 WiFi 连接...")
    
    # 断开所有连接
    run_adb("disconnect")
    
    # 尝试通过 WiFi 连接
    result = run_adb("connect", device_ip, capture_output=True)
    log(f"WiFi 连接结果: {result.stdout}")
    console(f">>>WiFi 连接结果: {result.stdout}")
    
    if "connected to" in result.stdout or "already connected" in result.stdout:
        # 确认设备已连接
        time.sleep(1)  # 等待连接稳定
        devices_result = run_adb("devices", capture_output=True)
        if device_ip in devices_result.stdout:
            log(f"WiFi 连接成功！设备ID: {device_ip}")
            console(f">>>WiFi 连接成功！设备ID: {device_ip}")
            return device_ip  # 返回设备ID
        else:
            log("WiFi 设备连接成功但未在设备列表中找到")
            console(">>>WiFi 设备连接成功但未在设备列表中找到")
            return None
    else:
        log("WiFi 连接失败，尝试通过 USB 设备补救...")
        console(">>>WiFi 连接失败，尝试通过 USB 设备补救...")
        
        # 检查是否有 USB 设备连接
        usb_device = None
        devices_result = run_adb("devices", capture_output=True)
        lines = devices_result.stdout.strip().split('\n')
        for line in lines[1:]:  # 跳过第一行标题
            if line and not device_ip in line and "device" in line:
                usb_device = line.split()[0]  # 获取设备ID
                break
        
        if usb_device:
            log(f"发现 USB 设备: {usb_device}，正在启用 TCP/IP 模式...")
            console(f">>>发现 USB 设备: {usb_device}，正在启用 TCP/IP 模式...")
            tcpip_result = run_adb("tcpip", "5555", device_id=usb_device, capture_output=True)
            log(f"TCP/IP 模式启用结果: {tcpip_result.stdout}")
            console(f">>>TCP/IP 模式启用结果: {tcpip_result.stdout}")
            time.sleep(2)  # 等待 TCP/IP 模式启用完成
            
            # 再次尝试 WiFi 连接
            log("再次尝试 WiFi 连接...")
            console(">>>再次尝试 WiFi 连接...")
            result = run_adb("connect", device_ip, capture_output=True)
            log(f"第二次 WiFi 连接结果: {result.stdout}")
            console(f">>>第二次 WiFi 连接结果: {result.stdout}")
            
            if "connected to" in result.stdout or "already connected" in result.stdout:
                time.sleep(1)  # 等待连接稳定
                devices_result = run_adb("devices", capture_output=True)
                if device_ip in devices_result.stdout:
                    log(f"补救成功！WiFi 连接成功！设备ID: {device_ip}")
                    console(f">>>补救成功！WiFi 连接成功！设备ID: {device_ip}")
                    return device_ip
                else:
                    log("补救后 WiFi 连接成功但未在设备列表中找到")
                    console(">>>补救后 WiFi 连接成功但未在设备列表中找到")
                    return None
            else:
                log("补救后 WiFi 连接仍然失败")
                console(">>>补救后 WiFi 连接仍然失败")
                return None
        else:
            log("未发现 USB 设备，无法补救")
            console(">>>未发现 USB 设备，无法补救")
            return None

# 执行打卡流程
def perform_clock_in(device_id=None):
    screenshot_path = ""
    unlock_screen(device_id)
    kill_dingding_result = kill_dingding(device_id)
    time.sleep(2)
    # click_coordinates(COORDINATES2, device_id) #用手动方式关闭钉钉
    if kill_dingding_result == 0:
        mailtext = "the DingDing has been killed successfully"
    else:
        mailtext = "the DingDing could not be killed successfully"
    # unlock_screen(device_id)
    launch_dingding(device_id)
    click_coordinates(COORDINATES, device_id) # 点击坐标进行打卡
    time.sleep(8)
    screenshot_path = take_screenshot(device_id) # 截图
    
    # 检查打卡是否成功，最多重试3次
    max_retries = 3
    for retry in range(max_retries):
        if check_success_in_screenshot(screenshot_path):
            mailtext = f"打卡成功 - {current_time().strftime('%Y-%m-%d %H:%M:%S')}"
            log("打卡成功确认")
            console(">>>打卡成功确认")
            break
        else:
            log(f"未检测到打卡成功，重试中 ({retry + 1}/{max_retries})")
            console(f">>>未检测到打卡成功，重试中 ({retry + 1}/{max_retries})")
            if retry < max_retries - 1:
                # 重新执行打卡流程
                kill_dingding(device_id)
                time.sleep(2)
                # 添加解锁屏幕步骤
                unlock_screen(device_id)
                launch_dingding(device_id)
                click_coordinates(COORDINATES, device_id)
                time.sleep(8)
                screenshot_path = take_screenshot(device_id)  # 更新截图路径

    if retry == max_retries - 1:  # 所有重试都失败
        mailtext = f"打卡失败 - {current_time().strftime('%Y-%m-%d %H:%M:%S')}"
    kill_dingding_result = kill_dingding(device_id)
    time.sleep(2)
    # click_coordinates(COORDINATES2, device_id) #用手动方式关闭钉钉
    # if kill_dingding_result == 0:
    #     mailtext = "the DingDing has been killed successfully"
    # else:
    #     mailtext = "the DingDing could not be killed successfully"
    send_email_with_screenshot(screenshot_path, mailtext) # 发送邮件
    turn_off_screen(device_id)
    return True

# 主函数
def main(morning_base, evening_base, run_now=False):
    now = current_time()

    if run_now:
        log("Script started with --now, running clock-in immediately")
        console(">>>Script started with --now, running clock-in immediately")
    else:
        skip_dates = load_skip_dates()
        if now.date() in skip_dates:
            log(f"Today {now.strftime('%Y-%m-%d')} is in skip_dates.txt. Exiting.")
            console(f">>>Today {now.strftime('%Y-%m-%d')} is in skip_dates.txt. Exiting.")
            return

        # 检查是否为工作日（星期一到星期五）
        if now.weekday() >= 5 and useworkday:
            log("Today is not a weekday. Exiting.")
            console(">>>Today is not a weekday. Exiting.")
            return

        log("Script started")
        console(">>>Script started")

        # 生成上午随机时间，范围在基准时间的前后10分钟之间
        morning_time = get_random_time(morning_base, (-2, 2), 59)
        log(f"Morning time scheduled at {morning_time}")
        console(f"Morning time scheduled at {morning_time}")

        # 生成下午随机时间，范围在基准时间的前后10分钟之间
        evening_time = get_random_time(evening_base, (-2, 2), None)
        log(f"Evening time scheduled at {evening_time}")
        console(f"Evening time scheduled at {evening_time}")

        if USEDELAYTIME:
            if now < morning_time:
                log(f"Waiting until {morning_time}")
                time.sleep((morning_time - now).total_seconds())
            elif now < evening_time:
                log(f"Waiting until {evening_time}")
                time.sleep((evening_time - now).total_seconds())
            else:
                log("Current time is outside scheduled range, exiting without clock-in")
                console(">>>Current time is outside scheduled range, exiting without clock-in")
                return


    # 优先尝试 WiFi 连接
    log("尝试通过 WiFi 连接设备...")
    console(">>>尝试通过 WiFi 连接设备...")
    for attempt in range(5):  # 尝试 WiFi 连接最多5次
        wifi_device_id = test_wifi_connection()
        if wifi_device_id:
            log(f"使用 WiFi 连接执行打卡流程，设备ID: {wifi_device_id}")
            console(f">>>使用 WiFi 连接执行打卡流程，设备ID: {wifi_device_id}")
            if perform_clock_in(wifi_device_id):
                log("Script finished successfully via WiFi")
                console(">>>Script finished successfully via WiFi")
                return
            break  # 如果连接成功但执行失败，不再重试
        else:
            log(f"WiFi 连接尝试 {attempt + 1}/5 失败，重试中...")
            console(f">>>WiFi 连接尝试 {attempt + 1}/5 失败，重试中...")
            
            # 清理动作
            log("执行清理操作")
            console(">>>执行清理操作")
            run_adb("disconnect")  # 断开所有连接
            run_adb("kill-server")  # 停止 ADB 服务
            run_adb("start-server")  # 重启 ADB 服务
            time.sleep(2)  # 等待2秒后重试
    
    # 如果 WiFi 连接失败，尝试 USB 连接打卡
    log("WiFi 连接失败，尝试通过 USB 连接设备打卡...")
    console(">>>WiFi 连接失败，尝试通过 USB 连接设备打卡...")
    usb_device_id = test_usb_connection()
    if usb_device_id:
        log(f"使用 USB 连接执行打卡流程，设备ID: {usb_device_id}")
        console(f">>>使用 USB 连接执行打卡流程，设备ID: {usb_device_id}")
        if perform_clock_in(usb_device_id):
            log("Script finished successfully via USB")
            console(">>>Script finished successfully via USB")
            return
    
    # 如果所有连接方式都失败
    log("所有连接方式均失败")
    console(">>>所有连接方式均失败")
    send_email_with_screenshot("", f"无法连接设备，WiFi({device_ip})和USB连接均失败")

if __name__ == "__main__":
    parser = argparse.ArgumentParser(description='Run DingDing automation script with specified base times.')
    parser.add_argument('--morning', type=str, help='Base time for morning in HH:MM format')
    parser.add_argument('--evening', type=str, help='Base time for evening in HH:MM format')
    parser.add_argument('--now', action='store_true', help='Run clock-in immediately')
    parser.add_argument(
        '--timezone',
        default=None,
        help=f'IANA timezone name (default: use config.json or {DEFAULT_TIMEZONE})',
    )
    args = parser.parse_args()

    cfg = load_config()

    if args.timezone:
        try:
            TIMEZONE = ZoneInfo(args.timezone)
            DEFAULT_TIMEZONE = args.timezone
        except (ZoneInfoNotFoundError, ValueError):
            parser.error(f"Unknown timezone: {args.timezone}")

    configure_platform_dependencies()
    cleanup_old_artifacts()
    log(f"Using timezone: {TIMEZONE.key}")
    log(
        f"Cleanup completed: logs>{LOG_RETENTION_DAYS}d removed, screenshots>{SCREENSHOT_RETENTION_DAYS}d removed"
    )

    now = current_time()

    # 设置基准时间：优先命令行 > config.json > 默认值
    morning_str = args.morning or cfg["morning_time"]
    evening_str = args.evening or cfg["evening_time"]

    morning_time = datetime.strptime(morning_str, '%H:%M')
    morning_base = now.replace(hour=morning_time.hour, minute=morning_time.minute, second=0, microsecond=0)

    evening_time = datetime.strptime(evening_str, '%H:%M')
    evening_base = now.replace(hour=evening_time.hour, minute=evening_time.minute, second=0, microsecond=0)

    main(morning_base, evening_base, run_now=args.now)
