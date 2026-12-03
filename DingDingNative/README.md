# DingDingNative

Menu-bar DingTalk clock-in app for macOS, written in Swift/SwiftUI.

It is an independent implementation. It does **not** import or spawn `dingding.py`, and it does not read or modify the old
`config.json` at runtime (the legacy values are copied once on first launch).

## Download

Prebuilt binary (macOS 13+, Apple Silicon):
[Releases](https://github.com/Mandolilele/UseDingDIng/releases/latest) →
`DingDingNative-1.0.0-macos-arm64.zip`.

The build is ad-hoc signed, not notarized. First launch is blocked by Gatekeeper — right-click the app → Open, or run:

```bash
xattr -dr com.apple.quarantine ~/Applications/DingDingNative.app
```

See [RELEASE_NOTES.md](RELEASE_NOTES.md) for details.

## Build

```bash
cd DingDingNative
bash build.sh          # compile, bundle, ad-hoc sign, install to ~/Applications
bash build.sh --run    # build and launch
```

Requires Xcode command line tools (`/usr/bin/swiftc`). No Xcode project, no third-party dependencies.

## Usage

- A hammer icon appears in the menu bar (same artwork as the app icon), with the next run time next to it. The time can be
  hidden in Settings → 时间 → 菜单栏.
- Menu actions: `立即打卡`, `演练一次`, `打开设置…`, `查看日志`, `开机自启`, `退出`.
- Closing the settings window only hides it; the app keeps running and scheduling in the menu bar.
- Quitting asks for confirmation, because automatic clock-in stops.

Settings tabs:

| Tab | Contents |
| --- | --- |
| 概览 | today's state, planned times, `立即打卡` / `演练一次`, connection test, last result |
| 时间 | morning/evening base time with ± jitter, workday mode, skip-date ranges, menu-bar options |
| 流程 | device connection, tap steps (each can be disabled), retry count, success keywords, dry-run |
| 通知 | notification wording, mail/SMTP settings, test mail |
| 历史 | two-month calendar, last 30 days of records, detail with screenshot, CSV export |
| 诊断 | environment checks, notification permission, start-at-login state, live log tail |

The settings window opens at 704 × 660 and can be resized down to 640 × 560.

## Data

| Item | Path |
| --- | --- |
| Config | `~/Library/Application Support/DingDingNative/config.json` |
| Records | `~/Library/Application Support/DingDingNative/records.json` |
| Log | `~/Library/Application Support/DingDingNative/app.log` |
| Screenshots | `~/Library/Application Support/DingDingNative/screenshots/` |

Screenshots are pruned after 14 days, records after 365 days, the log is rotated at 5 MB.

All scheduling is done in `Asia/Shanghai`, independent of the Mac's own time zone.

## Device connection

1. Wi-Fi ADB (`<host>:5555`) — the normal path.
2. If that fails and a USB device is present, run `adb tcpip 5555` and retry Wi-Fi.
3. If Wi-Fi still fails, drive the USB device directly.

`adb` is resolved from the configured path, then `/opt/homebrew/bin/adb`, `/usr/local/bin/adb`, then `PATH`.

## Notifications and mail

- Notification text is fully configurable and defaults to non-sensitive wording.
- Mail uses the system `/usr/bin/curl`; port 465 uses `smtps://`, other ports use STARTTLS. QQ Mail only accepts
  `AUTH LOGIN`, which is passed explicitly.

## Start at login

On first launch the app registers itself via `SMAppService` (System Settings → General → Login Items). If that fails it
falls back to `~/Library/LaunchAgents/com.mandoli.dingdingnative.plist`. Toggle it from the menu bar item `开机自启`.

## FAQ

- **Settings window does not appear** — the app is a menu-bar app (`LSUIElement`), so it has no Dock icon. Click the
  hammer icon in the menu bar.
- **Notifications are silent** — grant permission in System Settings → Notifications → DingDingNative; the 诊断 tab shows
  the current authorization state.
- **`adb devices` shows `offline`** — replug USB or restart the phone's wireless debugging; the 诊断 tab reports what it
  sees.
- **Nothing happened at the scheduled time** — the app only fires inside a 30-minute window after the planned time, so
  waking the Mac hours later will not trigger a late clock-in. Missed runs are reported by notification.

## Relation to the old scripts

`dingding.py`, `dingding_app.py`, `build_app.sh` and `config.json` are untouched and still usable on their own.
Do not run both systems at once — the legacy LaunchAgent (`com.mandoli.dingdingclicker`) has been unloaded and renamed to
`com.mandoli.dingdingclicker.plist.disabled`. Restore it with:

```bash
mv ~/Library/LaunchAgents/com.mandoli.dingdingclicker.plist.disabled ~/Library/LaunchAgents/com.mandoli.dingdingclicker.plist
launchctl load ~/Library/LaunchAgents/com.mandoli.dingdingclicker.plist
```
