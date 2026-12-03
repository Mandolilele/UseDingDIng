"""
DingDing 打卡 App - Mac 桌面版
- rumps 菜单栏图标跑主线程
- Tkinter 主窗口按需弹出（rumps 回调里创建/显示）
- 内置调度线程定时打卡
- 关闭窗口缩到菜单栏，点菜单栏恢复

运行: /opt/anaconda3/bin/python dingding_app.py
"""
import sys
import time
import threading
import subprocess
from datetime import datetime
from pathlib import Path

import rumps
import tkinter as tk
from tkinter import ttk, messagebox, scrolledtext

import dingding

PLIST_PATH = Path.home() / "Library/LaunchAgents/com.mandoli.dingdingclicker.plist"
SCHEDULE_CHECK_SECONDS = 30


# ---------------- 调度器（UI 无关）----------------

class Scheduler:
    """后台线程，定时计算下次打卡时间，到点触发 dingding.main(run_now=True)。"""

    def __init__(self, on_status_change=None):
        self.cfg = dingding.load_config()
        self.next_trigger = None
        self.next_kind = None
        self.clock_in_running = False
        self.on_status_change = on_status_change  # 回调: 状态变化时通知 UI
        self._stop = threading.Event()
        self._thread = threading.Thread(target=self._run_loop, daemon=True)

    def start(self):
        self._calculate_next()
        self._thread.start()

    def stop(self):
        self._stop.set()

    def reload_config(self):
        self.cfg = dingding.load_config()
        self._calculate_next()

    def manual_clock_in(self):
        """手动立即打卡。"""
        if self.clock_in_running:
            return False
        self.clock_in_running = True
        self._notify(f"⏳ 正在打卡（手动）...")
        threading.Thread(target=self._do_clock_in, args=("手动",), daemon=True).start()
        return True

    def _run_loop(self):
        while not self._stop.is_set():
            now = dingding.current_time()
            if self.next_trigger and now >= self.next_trigger and not self.clock_in_running:
                self.clock_in_running = True
                kind = self.next_kind
                self._notify(f"⏳ 正在打卡（{kind}）...")
                threading.Thread(target=self._do_clock_in, args=(kind,), daemon=True).start()
            self._stop.wait(SCHEDULE_CHECK_SECONDS)

    def _do_clock_in(self, kind):
        try:
            dingding.log(f"[App] 触发 {kind} 打卡")
            dingding.main(
                dingding.current_time(),
                dingding.current_time(),
                run_now=True,
            )
            self._notify(f"✅ 打卡流程完成（{kind}）")
        except Exception as e:
            dingding.log(f"[App] 打卡异常: {e}")
            self._notify(f"❌ 打卡异常: {e}")
        finally:
            self.clock_in_running = False
            self._calculate_next()

    def _calculate_next(self):
        cfg = self.cfg
        now = dingding.current_time()

        # 工作日检查
        if now.weekday() >= 5 and cfg["use_workday"]:
            self.next_trigger = None
            self.next_kind = "休息"
            self._notify("😴 今天休息（周末）")
            return

        def _jittered(base_h, base_m, jitter):
            """在 [base-jitter, base+jitter] 范围内随机生成时间。"""
            import random
            j = max(0, int(jitter))
            offset = random.randint(-j, j)
            total = base_h * 60 + base_m + offset
            h = (total // 60) % 24
            m = total % 60
            return now.replace(hour=h, minute=m, second=random.randint(0, 59), microsecond=0)

        h1, m1 = map(int, cfg["morning_time"].split(":"))
        h2, m2 = map(int, cfg["evening_time"].split(":"))
        morning = _jittered(h1, m1, cfg.get("morning_jitter_minutes", 5))
        evening = _jittered(h2, m2, cfg.get("evening_jitter_minutes", 5))

        # 如果浮动后早上时间飘到了中午（如基准 08:10 + jitter 60 分钟 = 09:10），
        # 确保仍在下午之前
        if morning >= evening:
            morning = now.replace(hour=h1, minute=m1, second=0, microsecond=0)

        candidates = []
        if now <= morning:
            candidates.append((morning, "上班"))
        if now <= evening:
            candidates.append((evening, "下班"))

        if candidates:
            trigger, kind = candidates[0]
            self.next_trigger = trigger
            self.next_kind = kind
            delta = (trigger - now).total_seconds()
            h = int(delta // 3600)
            m = int((delta % 3600) // 60)
            self._notify(f"⏰ 下一次: {kind} {trigger.strftime('%H:%M:%S')}（{h}h{m}m 后，基准 {cfg['morning_time'] if kind=='上班' else cfg['evening_time']} ±{cfg.get('morning_jitter_minutes', 5) if kind=='上班' else cfg.get('evening_jitter_minutes', 5)}m）")
        else:
            self.next_trigger = None
            self.next_kind = None
            self._notify("🎉 今日打卡完成")

    def _notify(self, text):
        if self.on_status_change:
            try:
                self.on_status_change(text)
            except Exception:
                pass


# ---------------- 开机自启管理 ----------------

def write_autostart_plist(cfg):
    python_bin = sys.executable
    script_path = str(Path(dingding.__file__).resolve().parent / "dingding.py")
    plist_content = f"""<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>Label</key>
    <string>com.mandoli.dingdingclicker</string>
    <key>ProgramArguments</key>
    <array>
        <string>{python_bin}</string>
        <string>{script_path}</string>
    </array>
    <key>EnvironmentVariables</key>
    <dict>
        <key>PATH</key>
        <string>/opt/homebrew/bin:/usr/local/bin:/usr/bin:/bin:/usr/sbin:/sbin</string>
    </dict>
    <key>StartCalendarInterval</key>
    <array>
        <dict>
            <key>Hour</key>
            <integer>{int(cfg['morning_time'].split(':')[0])}</integer>
            <key>Minute</key>
            <integer>{int(cfg['morning_time'].split(':')[1])}</integer>
        </dict>
        <dict>
            <key>Hour</key>
            <integer>{int(cfg['evening_time'].split(':')[0])}</integer>
            <key>Minute</key>
            <integer>{int(cfg['evening_time'].split(':')[1])}</integer>
        </dict>
    </array>
    <key>StandardOutPath</key>
    <string>{dingding.LOG_FILE}</string>
    <key>StandardErrorPath</key>
    <string>{dingding.LOG_FILE}</string>
</dict>
</plist>
"""
    PLIST_PATH.write_text(plist_content, encoding="utf-8")
    subprocess.run(["launchctl", "unload", str(PLIST_PATH)], capture_output=True)
    subprocess.run(["launchctl", "load", str(PLIST_PATH)], capture_output=True)


def remove_autostart_plist():
    subprocess.run(["launchctl", "unload", str(PLIST_PATH)], capture_output=True)
    if PLIST_PATH.exists():
        PLIST_PATH.unlink()


# ---------------- 主窗口 ----------------

class MainApp:
    """
    rumps 跑主线程，Tkinter 窗口按需弹出。
    关闭 Tk 窗口时隐藏，点菜单栏「显示主窗口」恢复。
    """

    def __init__(self):
        self.cfg = dingding.load_config()
        self.scheduler = Scheduler(on_status_change=self._notify_status)
        self.window = None  # 首次显示时才创建

        self._rumps_app = self._build_rumps_app()

    def run(self):
        self.scheduler.start()
        self._rumps_app.run()

    # ---------- rumps 菜单栏 ----------

    def _build_rumps_app(self):
        # 把 MainApp 的引用传给 rumps 子类，timer 方法由 rumps 自己调度
        outer = self

        class DingDingRumpsApp(rumps.App):
            @rumps.timer(1)
            def tick_1s(self, _):
                outer._rumps_timer_1s_internal()

            @rumps.timer(5)
            def tick_5s(self, _):
                outer._rumps_timer_5s_internal()

        show_item = rumps.MenuItem("显示主窗口", callback=self._show_window)
        now_item = rumps.MenuItem("立即打卡", callback=self._on_manual_clock_in)
        quit_item = rumps.MenuItem("退出 DingDing", callback=self._quit_app)

        self._rumps_status = rumps.MenuItem("初始化...")

        app = DingDingRumpsApp(
            "DingDing",
            title="🏢",
            menu=[
                rumps.MenuItem("DingDing 打卡"),
                self._rumps_status,
                rumps.MenuItem("---"),
                show_item,
                now_item,
                rumps.MenuItem("---"),
                quit_item,
            ],
        )
        return app

    def _notify_status(self, text):
        """调度器回调：更新菜单栏状态（rumps 主线程安全）。"""
        try:
            self._rumps_status.title = text
        except Exception:
            pass

    # ---------- 窗口管理 ----------

    def _ensure_window(self):
        """确保 Tk 窗口存在，不存在就创建。"""
        if self.window is None or not self.window.winfo_exists():
            self.window = tk.Tk()
            self.window.title("DingDing 打卡")
            self.window.geometry("780x560")
            self.window.minsize(700, 500)
            try:
                self.window.tk.call("tk", "scaling", 1.2)
            except tk.TclError:
                pass
            try:
                ttk.Style().theme_use("clam")
            except tk.TclError:
                pass

            self._build_ui()
            self._refresh_all()
            self._tick()
            self._tick_log()

            self.window.protocol("WM_DELETE_WINDOW", self._hide_window)
        return self.window

    def _show_window(self, _sender=None):
        """显示/恢复 Tk 窗口。"""
        w = self._ensure_window()
        w.deiconify()
        w.lift()
        w.focus_force()
        # 推进 Tk 事件循环（rumps 占了主线程，所以手动跑）
        self._drain_tk_events()

    def _hide_window(self):
        """隐藏 Tk 窗口。"""
        if self.window:
            self.window.withdraw()

    def _quit_app(self, _sender=None):
        """真正退出。"""
        if self.window and messagebox.askyesno("退出", "退出后内置调度器将停止打卡。\nlaunchd 定时任务会继续兜底。\n确定退出吗？"):
            self.scheduler.stop()
            if self.window:
                self.window.destroy()
            sys.exit(0)
        elif self.window is None:
            # 从没开过窗口，直接退出不弹窗
            self.scheduler.stop()
            sys.exit(0)

    def _drain_tk_events(self):
        """手动推进 Tk 事件循环（因为 rumps 占了主线程）。"""
        if self.window and self.window.winfo_exists():
            try:
                self.window.update()
            except tk.TclError:
                pass

    # ---------- UI 构建 ----------

    def _build_ui(self):
        # 顶部状态栏
        top = ttk.Frame(self.window, padding=(12, 8))
        top.pack(fill="x")
        self.lbl_status = ttk.Label(top, text="初始化...", font=("", 13, "bold"))
        self.lbl_status.pack(side="left")
        self.lbl_clock = ttk.Label(top, text="", foreground="#666")
        self.lbl_clock.pack(side="right")

        # Notebook
        nb = ttk.Notebook(self.window)
        nb.pack(fill="both", expand=True, padx=10, pady=(0, 8))

        self.tab_status = ttk.Frame(nb, padding=15)
        self.tab_settings = ttk.Frame(nb, padding=15)
        self.tab_log = ttk.Frame(nb, padding=(8, 10))
        self.tab_advanced = ttk.Frame(nb, padding=15)
        nb.add(self.tab_status, text="  状态  ")
        nb.add(self.tab_settings, text="  设置  ")
        nb.add(self.tab_log, text="  日志  ")
        nb.add(self.tab_advanced, text="  高级  ")

        self._build_status_tab(self.tab_status)
        self._build_settings_tab(self.tab_settings)
        self._build_log_tab(self.tab_log)
        self._build_advanced_tab(self.tab_advanced)

    def _build_status_tab(self, parent):
        # 信息面板
        info = ttk.LabelFrame(parent, text="打卡信息", padding=15)
        info.pack(fill="x", pady=(0, 15))

        self.vars_status = {}
        fields = [
            ("上班时间", "morning_time"),
            ("上班浮动(分)", "morning_jitter_minutes"),
            ("下班时间", "evening_time"),
            ("下班浮动(分)", "evening_jitter_minutes"),
            ("设备 IP", "device_ip"),
            ("时区", "timezone"),
            ("工作日模式", "use_workday"),
            ("开机自启", "autostart"),
        ]
        for i, (label, key) in enumerate(fields):
            ttk.Label(info, text=label).grid(row=i, column=0, sticky="e", padx=8, pady=4)
            v = tk.StringVar(value="--")
            self.vars_status[key] = v
            ttk.Label(info, textvariable=v).grid(row=i, column=1, sticky="w", padx=8, pady=4)

        # 按钮区
        btns = ttk.Frame(parent)
        btns.pack(fill="x", pady=10)
        self.btn_now = ttk.Button(btns, text="立即打卡", command=self._on_manual_clock_in)
        self.btn_now.pack(side="left", padx=5)
        ttk.Button(btns, text="测试 ADB 连接", command=self._test_adb).pack(side="left", padx=5)
        ttk.Button(btns, text="刷新状态", command=self._refresh_all).pack(side="left", padx=5)

        # 底部提示
        hint = ttk.Label(
            parent,
            text="提示: 设置会在「设置」标签页保存后立即生效；App 关闭后 launchd 兜底继续定时触发。",
            foreground="#888",
        )
        hint.pack(side="bottom", pady=(10, 0))

    def _build_settings_tab(self, parent):
        # 基本时间
        frame_time = ttk.LabelFrame(parent, text="打卡时间（实际执行时间会在基准时间前后浮动）", padding=12)
        frame_time.pack(fill="x", pady=(0, 10))

        self.vars_edit = {}

        ttk.Label(frame_time, text="上班时间 (HH:MM)").grid(row=0, column=0, sticky="e", padx=6, pady=6)
        v = tk.StringVar()
        self.vars_edit["morning_time"] = v
        ttk.Entry(frame_time, textvariable=v, width=12).grid(row=0, column=1, sticky="w", padx=6, pady=6)

        ttk.Label(frame_time, text="浮动 ±(分钟)").grid(row=0, column=2, sticky="e", padx=6, pady=6)
        v = tk.StringVar()
        self.vars_edit["morning_jitter_minutes"] = v
        ttk.Entry(frame_time, textvariable=v, width=6).grid(row=0, column=3, sticky="w", padx=6, pady=6)

        ttk.Label(frame_time, text="下班时间 (HH:MM)").grid(row=1, column=0, sticky="e", padx=6, pady=6)
        v = tk.StringVar()
        self.vars_edit["evening_time"] = v
        ttk.Entry(frame_time, textvariable=v, width=12).grid(row=1, column=1, sticky="w", padx=6, pady=6)

        ttk.Label(frame_time, text="浮动 ±(分钟)").grid(row=1, column=2, sticky="e", padx=6, pady=6)
        v = tk.StringVar()
        self.vars_edit["evening_jitter_minutes"] = v
        ttk.Entry(frame_time, textvariable=v, width=6).grid(row=1, column=3, sticky="w", padx=6, pady=6)

        # 设备
        frame_dev = ttk.LabelFrame(parent, text="设备", padding=12)
        frame_dev.pack(fill="x", pady=(0, 10))

        ttk.Label(frame_dev, text="设备 IP").grid(row=0, column=0, sticky="e", padx=6, pady=4)
        v = tk.StringVar()
        self.vars_edit["device_ip"] = v
        ttk.Entry(frame_dev, textvariable=v, width=20).grid(row=0, column=1, sticky="w", padx=6, pady=4)

        ttk.Label(frame_dev, text="端口").grid(row=0, column=2, sticky="e", padx=6, pady=4)
        v = tk.StringVar()
        self.vars_edit["device_port"] = v
        ttk.Entry(frame_dev, textvariable=v, width=8).grid(row=0, column=3, sticky="w", padx=6, pady=4)

        ttk.Label(frame_dev, text="时区").grid(row=0, column=4, sticky="e", padx=6, pady=4)
        v = tk.StringVar()
        self.vars_edit["timezone"] = v
        ttk.Entry(frame_dev, textvariable=v, width=18).grid(row=0, column=5, sticky="w", padx=6, pady=4)

        # 邮件
        frame_mail = ttk.LabelFrame(parent, text="邮件通知", padding=12)
        frame_mail.pack(fill="x", pady=(0, 10))

        mail_fields = [
            ("SMTP 服务器", "smtp_server", 18),
            ("SMTP 端口", "smtp_port", 8),
            ("用户名", "smtp_username", 22),
            ("密码", "smtp_password", 22),
            ("发件人", "email_from", 22),
            ("收件人", "email_to", 22),
        ]
        for i, (label, key, w) in enumerate(mail_fields):
            ttk.Label(frame_mail, text=label).grid(row=i, column=0, sticky="e", padx=6, pady=3)
            v = tk.StringVar()
            self.vars_edit[key] = v
            show = "*" if key == "smtp_password" else ""
            ttk.Entry(frame_mail, textvariable=v, show=show, width=w).grid(
                row=i, column=1, sticky="w", padx=6, pady=3
            )

        # 选项
        frame_opt = ttk.LabelFrame(parent, text="选项", padding=12)
        frame_opt.pack(fill="x", pady=(0, 10))

        self.var_workday = tk.BooleanVar()
        ttk.Checkbutton(frame_opt, text="工作日模式（周末不打卡）", variable=self.var_workday).pack(anchor="w")

        # 保存按钮
        btns = ttk.Frame(parent)
        btns.pack(fill="x", pady=10)
        ttk.Button(btns, text="保存设置", command=self._on_save).pack(side="left", padx=5)
        ttk.Button(btns, text="重置为默认值", command=self._on_reset).pack(side="left", padx=5)

    def _build_log_tab(self, parent):
        top = ttk.Frame(parent)
        top.pack(fill="x", pady=(0, 6))
        ttk.Button(top, text="立即刷新", command=self._refresh_log).pack(side="left", padx=4)
        ttk.Button(top, text="清除旧日志", command=self._clear_old_logs).pack(side="left", padx=4)
        self.lbl_log_info = ttk.Label(top, text="", foreground="#888")
        self.lbl_log_info.pack(side="right")

        self.txt_log = scrolledtext.ScrolledText(parent, wrap="none", font=("Menlo", 11))
        self.txt_log.pack(fill="both", expand=True)

    def _build_advanced_tab(self, parent):
        frame_auto = ttk.LabelFrame(parent, text="开机自启", padding=15)
        frame_auto.pack(fill="x", pady=(0, 15))

        self.var_autostart = tk.BooleanVar(value=PLIST_PATH.exists())
        ttk.Checkbutton(
            frame_auto,
            text="启用开机自启（launchd 定时触发 dingding.py）",
            variable=self.var_autostart,
            command=self._on_toggle_autostart,
        ).pack(anchor="w")

        ttk.Label(
            frame_auto,
            text=f"plist 路径: {PLIST_PATH}",
            foreground="#888",
            wraplength=700,
        ).pack(anchor="w", pady=(6, 0))

        frame_files = ttk.LabelFrame(parent, text="文件位置", padding=15)
        frame_files.pack(fill="x", pady=(0, 15))

        paths = [
            ("配置文件", dingding.CONFIG_FILE),
            ("日志文件", dingding.LOG_FILE),
            ("截图目录", dingding.SCREENSHOT_DIR),
            ("主脚本", Path(dingding.__file__).resolve()),
        ]
        for label, p in paths:
            row = ttk.Frame(frame_files)
            row.pack(fill="x", pady=2)
            ttk.Label(row, text=label, width=10).pack(side="left")
            ttk.Label(row, text=str(p), foreground="#555").pack(side="left")

        ttk.Button(frame_files, text="打开所在目录", command=self._open_base_dir).pack(pady=6)

    # ---------- 刷新 ----------

    def _refresh_all(self):
        cfg = self.scheduler.cfg

        # 状态标签页
        self.vars_status["morning_time"].set(cfg["morning_time"])
        self.vars_status["evening_time"].set(cfg["evening_time"])
        self.vars_status["device_ip"].set(f"{cfg['device_ip']}:{cfg['device_port']}")
        self.vars_status["timezone"].set(cfg["timezone"])
        self.vars_status["use_workday"].set("是" if cfg["use_workday"] else "否")
        self.vars_status["autostart"].set("已启用" if PLIST_PATH.exists() else "未启用")

        # 设置标签页
        for key, var in self.vars_edit.items():
            if key == "smtp_port":
                var.set(str(cfg.get(key, "")))
            else:
                var.set(str(cfg.get(key, "")))
        self.var_workday.set(cfg["use_workday"])

        self._refresh_log()

    def _refresh_log(self):
        try:
            self.txt_log.config(state="normal")
            if dingding.LOG_FILE.exists():
                content = dingding.LOG_FILE.read_text(encoding="utf-8", errors="ignore")
                lines = content.strip().split("\n")[-400:]
                self.txt_log.delete("1.0", "end")
                self.txt_log.insert("end", "\n".join(lines))
                self.txt_log.see("end")
                self.lbl_log_info.config(text=f"共 {len(lines)} 行，最后更新 {dingding.current_time().strftime('%H:%M:%S')}")
            else:
                self.txt_log.delete("1.0", "end")
                self.txt_log.insert("end", "(日志文件尚不存在)")
            self.txt_log.config(state="disabled")
        except Exception:
            pass

    # ---------- 定时刷新（由 rumps timer 驱动，因为 rumps 占了主线程） ----------

    def _rumps_timer_1s_internal(self):
        """每秒推进 Tk 事件 + 刷新时钟。"""
        w = self.window
        if w and w.winfo_exists() and w.state() != "withdrawn":
            try:
                now = dingding.current_time()
                self.lbl_clock.config(text=now.strftime("%Y-%m-%d %H:%M:%S %Z"))
                w.update()
            except tk.TclError:
                pass

    def _rumps_timer_5s_internal(self):
        """每 5 秒刷新日志。"""
        w = self.window
        if w and w.winfo_exists() and w.state() != "withdrawn":
            try:
                self._refresh_log()
                w.update()
            except tk.TclError:
                pass

    def _ui_status(self, text):
        """调度器回调：更新 Tk 状态栏 + 菜单栏状态。"""
        try:
            self._rumps_status.title = text
        except Exception:
            pass
        w = self.window
        if w and w.winfo_exists() and w.state() != "withdrawn":
            try:
                self.lbl_status.config(text=text)
                w.update()
            except tk.TclError:
                pass

    # ---------- 按钮回调 ----------

    def _on_save(self):
        cfg = dict(self.scheduler.cfg)
        try:
            for key, var in self.vars_edit.items():
                val = var.get().strip()
                if val:
                    if key in ("smtp_port", "morning_jitter_minutes", "evening_jitter_minutes", "device_port"):
                        cfg[key] = int(val)
                    else:
                        cfg[key] = val
            cfg["use_workday"] = self.var_workday.get()
            dingding.save_config(cfg)
            self.scheduler.reload_config()
            # 如果开了自启，同步更新 plist
            if PLIST_PATH.exists():
                write_autostart_plist(cfg)
            messagebox.showinfo("保存成功", "设置已保存并生效")
            self._refresh_all()
        except Exception as e:
            messagebox.showerror("保存失败", str(e))

    def _on_reset(self):
        if messagebox.askyesno("确认", "确定要重置为默认值吗？"):
            dingding.CONFIG_FILE.unlink(missing_ok=True)
            self.scheduler.reload_config()
            self._refresh_all()
            messagebox.showinfo("已重置", "已恢复默认值")

    def _on_manual_clock_in(self):
        if self.scheduler.clock_in_running:
            messagebox.showinfo("提示", "正在打卡中，请稍候...")
            return
        dingding.configure_platform_dependencies()
        dingding.cleanup_old_artifacts()
        if self.scheduler.manual_clock_in():
            self.btn_now.config(state="disabled")
            threading.Thread(target=self._wait_clock_in_done, daemon=True).start()

    def _wait_clock_in_done(self):
        while self.scheduler.clock_in_running:
            time.sleep(1)
        # 在 rumps 主线程里恢复按钮
        w = self.window
        if w and w.winfo_exists():
            try:
                w.update()
                self.btn_now.config(state="normal")
                w.update()
            except tk.TclError:
                pass

    def _on_toggle_autostart(self):
        if self.var_autostart.get():
            try:
                write_autostart_plist(self.scheduler.cfg)
                messagebox.showinfo("成功", "开机自启已启用")
            except Exception as e:
                self.var_autostart.set(False)
                messagebox.showerror("失败", f"启用开机自启失败: {e}")
        else:
            remove_autostart_plist()
            messagebox.showinfo("成功", "开机自启已禁用")

    def _clear_old_logs(self):
        if dingding.LOG_FILE.exists() and messagebox.askyesno("确认", "确定要清空日志吗？"):
            dingding.LOG_FILE.write_text("", encoding="utf-8")
            self._refresh_log()

    def _test_adb(self):
        dingding.configure_platform_dependencies()
        result = dingding.test_wifi_connection() or dingding.test_usb_connection()
        if result:
            messagebox.showinfo("ADB 连接", f"连接成功! 设备: {result}")
        else:
            messagebox.showwarning("ADB 连接", "WiFi 和 USB 连接均失败")

    def _open_base_dir(self):
        subprocess.run(["open", str(dingding.BASE_DIR)])

    # ---------- 关闭 ----------

    def _on_close(self):
        """点窗口叉号时：隐藏到菜单栏，不退出。"""
        self._hide_window()

    def _quit_app(self, _sender=None):
        """真正退出：从菜单栏触发。"""
        want_ask = self.window is not None and self.window.winfo_exists()
        if want_ask:
            ok = messagebox.askyesno(
                "退出",
                "退出后内置调度器将停止打卡。\nlaunchd 定时任务会继续兜底。\n确定退出吗？",
            )
            if not ok:
                self.window.update()
                return
        self.scheduler.stop()
        if self.window and self.window.winfo_exists():
            try:
                self.window.destroy()
            except tk.TclError:
                pass
        sys.exit(0)

    def run(self):
        # rumps 跑主线程，Tk 窗口按需弹出，事件循环由 rumps timer 推进
        self._rumps_app.run()


def main():
    dingding.configure_platform_dependencies()
    dingding.cleanup_old_artifacts()
    app = MainApp()
    app.run()


if __name__ == "__main__":
    main()
