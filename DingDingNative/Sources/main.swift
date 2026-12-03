import AppKit

// 菜单栏 App 入口。LSUIElement 已在 Info.plist 中设为 true，不显示 Dock 图标。
let application = NSApplication.shared
let delegate = AppDelegate()
application.delegate = delegate
application.setActivationPolicy(.accessory)
application.run()
