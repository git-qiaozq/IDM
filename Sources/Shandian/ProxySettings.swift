import SwiftUI

struct ProxySettings: View {
    @AppStorage(ProxyRoute.modeKey) private var mode = ProxyRoute.Mode.system
    @AppStorage(ProxyRoute.addressKey) private var address = ProxyRoute.defaultAddress
    @State private var draft: String?
    @State private var testing = false
    @State private var result: (x: Bool, youtube: Bool, github: Bool)?

    private var proxy: ProxyRoute? { ProxyRoute.parse(draft ?? address) }

    var body: some View {
        HStack {
            AdvancedSettingsTitle(name: "代理", icon: "network")
            Spacer()
            Picker("连接方式", selection: $mode) {
                Text("跟随系统").tag(ProxyRoute.Mode.system)
                Text("自定义 HTTP 代理").tag(ProxyRoute.Mode.custom)
                Text("不使用显式代理").tag(ProxyRoute.Mode.direct)
            }
            .frame(width: 265)
            .disabled(testing)
            .onChange(of: mode) { draft = nil; result = nil }
        }

        if mode == .custom {
            HStack(spacing: 10) {
                TextField("代理地址", text: Binding(
                    get: { draft ?? address },
                    set: { draft = $0; result = nil }
                ), prompt: Text(verbatim: ProxyRoute.defaultAddress))
                .font(.system(size: 13, design: .monospaced))
                .textFieldStyle(.roundedBorder)
                .onSubmit { save() }

                Button("保存地址") { save() }
                    .disabled(proxy == nil || draft == nil)
                Button("测试连接") { test() }
                    .disabled(draft != nil || proxy == nil)
                if testing { ProgressView().controlSize(.small) }
            }
            .disabled(testing)

            if proxy == nil {
                Text("请输入主机名或 IP 和端口，例如 127.0.0.1:7890。端口范围为 1 到 65535。")
                    .font(.caption).foregroundStyle(.red)
            } else if draft != nil {
                Text("保存后对新请求生效，正在下载的任务保持原连接。")
                    .font(.caption).foregroundStyle(.secondary)
            } else if let result {
                HStack(spacing: 20) {
                    status("X", ok: result.x)
                    status("YouTube", ok: result.youtube)
                    status("GitHub", ok: result.github)
                }
            } else {
                Text("境外网站使用此代理。已识别的国内网站、局域网地址和 BT 任务不使用此代理。")
                    .font(.caption).foregroundStyle(.secondary)
            }
        } else if mode == .system {
            Text("境外网站跟随 macOS 的系统代理设置。")
                .font(.caption).foregroundStyle(.secondary)
        } else if mode == .direct {
            Text("下载器不指定代理服务器。已开启的 TUN 仍会按系统路由接管连接。")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    private func status(_ site: String, ok: Bool) -> some View {
        Label(site + " · " + (ok ? L("连接成功") : L("连接失败")),
              systemImage: ok ? "checkmark.circle.fill" : "exclamationmark.circle")
            .font(.caption).foregroundStyle(ok ? Color.green : Color.orange)
    }

    private func save() {
        guard let value = proxy?.address else { return }
        address = value
        draft = nil
        result = nil
    }

    private func test() {
        guard let proxy else { return }
        testing = true
        result = nil
        Task {
            async let x = proxy.canReach(URL(string: "https://x.com/")!)
            async let youtube = proxy.canReach(URL(string: "https://www.youtube.com/")!)
            async let github = proxy.canReach(URL(string: "https://github.com/")!)
            result = await (x, youtube, github)
            testing = false
        }
    }
}
