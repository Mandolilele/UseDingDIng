import SwiftUI
import AppKit

/// 承载 SwiftUI 的真实 NSWindow。关闭窗口只隐藏，进程与调度继续运行。
final class SettingsWindowController: NSWindowController, NSWindowDelegate {
    static let shared = SettingsWindowController()

    private init() {
        let root = SettingsRootView()
            .environmentObject(ConfigStore.shared)
            .environmentObject(HistoryStore.shared)
            .environmentObject(Scheduler.shared)
        let hosting = NSHostingController(rootView: root)
        let window = NSWindow(contentViewController: hosting)
        window.title = "DingDing 打卡"
        window.styleMask = [.titled, .closable, .miniaturizable, .resizable]
        window.setContentSize(NSSize(width: 704, height: 660))
        window.minSize = NSSize(width: 640, height: 560)
        window.isReleasedWhenClosed = false
        window.center()
        super.init(window: window)
        window.delegate = self
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) {
        fatalError("init(coder:) has not been implemented")
    }

    func show() {
        NSApp.setActivationPolicy(.accessory)
        NSApp.activate(ignoringOtherApps: true)
        window?.makeKeyAndOrderFront(nil)
    }

    /// 关闭 = 隐藏，不销毁。
    func windowShouldClose(_ sender: NSWindow) -> Bool {
        sender.orderOut(nil)
        return false
    }
}

struct SettingsRootView: View {
    @EnvironmentObject private var store: ConfigStore
    @State private var selection: Int = 0

    var body: some View {
        TabView(selection: $selection) {
            OverviewTab()
                .tabItem { Label("概览", systemImage: "gauge") }
                .tag(0)
            ScheduleTab()
                .tabItem { Label("时间", systemImage: "clock") }
                .tag(1)
            FlowTab()
                .tabItem { Label("流程", systemImage: "list.number") }
                .tag(2)
            NotifyTab()
                .tabItem { Label("通知", systemImage: "bell") }
                .tag(3)
            HistoryTab()
                .tabItem { Label("历史", systemImage: "calendar") }
                .tag(4)
            DiagnosticsTab()
                .tabItem { Label("诊断", systemImage: "stethoscope") }
                .tag(5)
        }
        .padding(14)
        .frame(minWidth: 676, minHeight: 600)
        .onChange(of: store.config) { _ in
            store.persistDebounced()
        }
    }
}
