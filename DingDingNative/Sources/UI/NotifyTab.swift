import SwiftUI

struct NotifyTab: View {
    @EnvironmentObject private var store: ConfigStore

    @State private var mailMessage: String = ""
    @State private var sending = false

    var body: some View {
        Form {
            Section {
                Toggle("启用系统通知", isOn: $store.config.notify.enabled)
                LabeledContent("通知标题") {
                    TextField("考勤提醒", text: $store.config.notify.title)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 320)
                }
                LabeledContent("成功文案") {
                    TextField("今天的已完成", text: $store.config.notify.successText)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 320)
                }
                LabeledContent("失败文案") {
                    TextField("需要你检查一下设备", text: $store.config.notify.failureText)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 320)
                }
                Text("通知会原样显示这里的文字。建议不要出现敏感词，例如用「已完成」「需要检查」这类中性表述。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
                Toggle("失败时在通知里附带截图", isOn: $store.config.notify.showScreenshotInNotification)
            } header: {
                Text("系统通知")
            }

            Section {
                Toggle("启用邮件通知", isOn: $store.config.mail.enabled)
                    .disabled(!mailConfiguredHint)
                LabeledContent("SMTP 服务器") {
                    TextField("smtp.qq.com", text: $store.config.mail.smtpHost)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 260)
                }
                LabeledContent("端口") {
                    TextField("465", value: $store.config.mail.smtpPort, formatter: NumberFormatter())
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 110)
                }
                LabeledContent("用户名") {
                    TextField("", text: $store.config.mail.username)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 320)
                }
                LabeledContent("密码 / 授权码") {
                    SecureField("", text: $store.config.mail.password)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 320)
                }
                LabeledContent("发件人") {
                    TextField("", text: $store.config.mail.from)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 320)
                }
                LabeledContent("收件人") {
                    TextField("", text: $store.config.mail.to)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 320)
                }
                LabeledContent("成功主题") {
                    TextField("已处理", text: $store.config.mail.subjectSuccess)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 320)
                }
                LabeledContent("失败主题") {
                    TextField("需要检查", text: $store.config.mail.subjectFailure)
                        .labelsHidden()
                        .textFieldStyle(.roundedBorder)
                        .frame(width: 320)
                }
                Toggle("邮件附带截图附件", isOn: $store.config.mail.attachScreenshot)

                HStack {
                    Button {
                        sendTestMail()
                    } label: {
                        Label("发送测试邮件", systemImage: "paperplane")
                    }
                    .disabled(sending || !mailConfiguredHint)
                    if sending {
                        ProgressView().controlSize(.small)
                    }
                    Spacer()
                    if MailService.curlSupportsSMTP() {
                        Text("curl SMTP 可用")
                            .font(.caption)
                            .foregroundStyle(.green)
                    } else {
                        Text("当前 curl 不支持 SMTP")
                            .font(.caption)
                            .foregroundStyle(.red)
                    }
                }
                if !mailMessage.isEmpty {
                    Text(mailMessage)
                        .font(.caption)
                        .foregroundStyle(.secondary)
                        .textSelection(.enabled)
                }
            } header: {
                Text("邮件通知（可选）")
            } footer: {
                Text("邮件通过系统自带的 curl 发送。QQ 邮箱请使用「授权码」而不是登录密码，端口建议 465。")
                    .font(.caption)
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onChange(of: store.config.mail.username) { _ in
            mailMessage = ""
        }
    }

    private var mailConfiguredHint: Bool {
        !store.config.mail.username.isEmpty
            && !store.config.mail.from.isEmpty
            && !store.config.mail.to.isEmpty
            && MailService.curlSupportsSMTP()
    }

    private func sendTestMail() {
        sending = true
        mailMessage = "正在发送…"
        let mailConfig = store.config.mail
        DispatchQueue.global(qos: .userInitiated).async {
            let result = MailService.send(
                config: mailConfig,
                subject: "测试邮件",
                body: "这是 DingDing 原生 App 发出的测试邮件。\n时间：\(TimeUtil.dateKey(for: Date())) \(TimeUtil.hhmmss(for: Date()))",
                attachment: nil
            )
            DispatchQueue.main.async {
                sending = false
                mailMessage = result.success ? "发送成功" : "发送失败：\(result.message)"
            }
        }
    }
}
