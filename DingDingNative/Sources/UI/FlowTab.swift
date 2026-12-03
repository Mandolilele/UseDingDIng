import SwiftUI
import AppKit

struct FlowTab: View {
    @EnvironmentObject private var store: ConfigStore

    @State private var captureMessage: String = ""

    private var keywordsBinding: Binding<String> {
        Binding(
            get: { store.config.flow.successKeywords.joined(separator: ", ") },
            set: { text in
                let items = text
                    .split(whereSeparator: { $0 == "," || $0 == "，" })
                    .map { $0.trimmingCharacters(in: .whitespaces) }
                    .filter { !$0.isEmpty }
                store.config.flow.successKeywords = items.isEmpty ? ["功"] : items
            }
        )
    }

    private var adbBinding: Binding<String> {
        Binding(
            get: { store.config.device.adbPath },
            set: { store.config.device.adbPath = $0 }
        )
    }

    var body: some View {
        Form {
            Section("设备") {
                LabeledContent("WiFi IP") {
                    TextField("10.0.0.156", text: $store.config.device.wifiHost)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 200)
                }
                LabeledContent("端口") {
                    TextField("5555", value: $store.config.device.wifiPort, formatter: NumberFormatter())
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 110)
                }
                LabeledContent("adb 路径") {
                    HStack {
                        TextField("auto", text: adbBinding)
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .frame(width: 300)
                        Button("自动探测") {
                            if let path = ADBService.shared.resolveADBPath(config: store.config.device) {
                                store.config.device.adbPath = path
                                captureMessage = "已使用 \(path)"
                            } else {
                                captureMessage = "未找到 adb，请手动填写绝对路径"
                            }
                        }
                    }
                }
                Text("连接顺序：WiFi 直连 → 失败则用 USB 执行 tcpip 补救 → 仍失败则直接用 USB 完成。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("点击步骤（依次执行，坐标会在抖动范围内随机）") {
                HStack(spacing: 8) {
                    Color.clear.frame(width: 18, height: 1)
                    Text("序号").frame(width: 24, alignment: .leading)
                    Text("X").frame(width: 76)
                    Text("Y").frame(width: 76)
                    Text("抖动").frame(width: 76)
                    Text("等待(秒)").frame(width: 90)
                    Spacer()
                }
                .font(.caption)
                .foregroundStyle(.secondary)

                ForEach(Array(store.config.flow.steps.enumerated()), id: \.element.id) { index, step in
                    HStack(spacing: 8) {
                        Toggle("", isOn: bindingForEnabled(step.id))
                            .labelsHidden()
                            .toggleStyle(.checkbox)
                            .frame(width: 18)
                        Text("\(index + 1)")
                            .frame(width: 24, alignment: .leading)
                            .font(.system(.body, design: .monospaced))
                        TextField("", value: bindingForX(step.id), formatter: NumberFormatter())
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.center)
                            .frame(width: 76)
                        TextField("", value: bindingForY(step.id), formatter: NumberFormatter())
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.center)
                            .frame(width: 76)
                        TextField("", value: bindingForJitter(step.id), formatter: NumberFormatter())
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.center)
                            .frame(width: 76)
                        TextField("", value: bindingForWait(step.id), formatter: NumberFormatter())
                            .labelsHidden()
                            .textFieldStyle(.roundedBorder)
                            .multilineTextAlignment(.center)
                            .frame(width: 90)
                        Spacer()
                        Button(role: .destructive) {
                            store.config.flow.steps.removeAll { $0.id == step.id }
                        } label: {
                            Image(systemName: "minus.circle")
                        }
                        .buttonStyle(.borderless)
                        .help("删除该步骤")
                    }
                    .opacity(step.enabled ? 1 : 0.45)
                }

                HStack {
                    Button {
                        store.config.flow.steps.append(TapStep(x: 0, y: 0))
                    } label: {
                        Label("添加步骤", systemImage: "plus.circle")
                    }
                    Spacer()
                    Button {
                        captureScreen()
                    } label: {
                        Label("抓取当前屏幕截图", systemImage: "camera")
                    }
                }
                if !captureMessage.isEmpty {
                    Text(captureMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
                Text("取消勾选的步骤不会执行，可临时保留坐标而不影响打卡。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }

            Section("校验与收尾") {
                LabeledContent("步骤后等待") {
                    HStack {
                        Stepper(
                            value: $store.config.flow.postStepWaitSeconds,
                            in: 0...120,
                            step: 1
                        ) {
                            Text("\(Int(store.config.flow.postStepWaitSeconds)) 秒")
                        }
                        .frame(width: 170)
                    }
                }
                LabeledContent("最多重试") {
                    Stepper(value: $store.config.flow.verifyRetries, in: 1...10) {
                        Text("\(store.config.flow.verifyRetries) 次")
                    }
                    .frame(width: 140)
                }
                LabeledContent("成功关键词") {
                    TextField("打卡成功, 成功, 功", text: keywordsBinding)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(maxWidth: 430)
                }
                Text("OCR 命中任一关键词即视为成功；识别不通过时会按上面的次数重试。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("执行后熄灭屏幕", isOn: $store.config.flow.turnOffScreenAfterRun)
                Toggle("演练模式（不操作手机，只验证流程与通知）", isOn: $store.config.flow.dryRun)
            }

            Section("应用标识") {
                LabeledContent("包名") {
                    TextField("com.alibaba.android.rimet", text: $store.config.flow.packageName)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .font(.system(.body, design: .monospaced))
                        .frame(maxWidth: 430)
                }
            }
        }
        .formStyle(.grouped)
    }

    // MARK: - 步骤绑定

    private func bindingForEnabled(_ id: UUID) -> Binding<Bool> {
        Binding(
            get: { store.config.flow.steps.first { $0.id == id }?.enabled ?? true },
            set: { newValue in
                if let index = store.config.flow.steps.firstIndex(where: { $0.id == id }) {
                    store.config.flow.steps[index].enabled = newValue
                }
            }
        )
    }

    private func bindingForX(_ id: UUID) -> Binding<Int> {
        Binding(
            get: { store.config.flow.steps.first { $0.id == id }?.x ?? 0 },
            set: { newValue in
                if let index = store.config.flow.steps.firstIndex(where: { $0.id == id }) {
                    store.config.flow.steps[index].x = newValue
                }
            }
        )
    }

    private func bindingForY(_ id: UUID) -> Binding<Int> {
        Binding(
            get: { store.config.flow.steps.first { $0.id == id }?.y ?? 0 },
            set: { newValue in
                if let index = store.config.flow.steps.firstIndex(where: { $0.id == id }) {
                    store.config.flow.steps[index].y = newValue
                }
            }
        )
    }

    private func bindingForJitter(_ id: UUID) -> Binding<Int> {
        Binding(
            get: { store.config.flow.steps.first { $0.id == id }?.jitter ?? 0 },
            set: { newValue in
                if let index = store.config.flow.steps.firstIndex(where: { $0.id == id }) {
                    store.config.flow.steps[index].jitter = newValue
                }
            }
        )
    }

    private func bindingForWait(_ id: UUID) -> Binding<Double> {
        Binding(
            get: { store.config.flow.steps.first { $0.id == id }?.waitSeconds ?? 0 },
            set: { newValue in
                if let index = store.config.flow.steps.firstIndex(where: { $0.id == id }) {
                    store.config.flow.steps[index].waitSeconds = newValue
                }
            }
        )
    }

    // MARK: - 抓屏

    private func captureScreen() {
        captureMessage = "正在抓取…"
        let config = store.config
        DispatchQueue.global(qos: .userInitiated).async {
            var result: String
            do {
                let connection = try ADBService.shared.connectPreferred(config: config)
                let url = AppPaths.screenshotDir
                    .appendingPathComponent("current_\(TimeUtil.fileStamp()).png")
                if ADBService.shared.captureScreenshot(config: config, deviceId: connection.deviceId, to: url) {
                    result = "已保存：\(url.path)"
                    DispatchQueue.main.async {
                        NSWorkspace.shared.open(url)
                    }
                } else {
                    result = "截图失败，请检查设备状态"
                }
            } catch {
                result = "连接失败：\(error.localizedDescription)"
            }
            DispatchQueue.main.async {
                captureMessage = result
            }
        }
    }
}
