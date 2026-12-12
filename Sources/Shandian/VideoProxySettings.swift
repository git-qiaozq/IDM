import SwiftUI

struct VideoProxySettings: View {
    @AppStorage(VideoProxy.modeKey) private var mode = VideoProxy.Mode.system
    @AppStorage(VideoProxy.addressKey) private var address = VideoProxy.defaultAddress
    @State private var draft: String?
    @State private var testing = false
    @State private var result: (x: Bool, youtube: Bool)?

    private var proxy: VideoProxy? { VideoProxy.parse(draft ?? address) }

    var body: some View {
        Section("X 和 YouTube 代理") {
            Picker("连接方式", selection: $mode) {
                Text("跟随系统").tag(VideoProxy.Mode.system)
                Text("自定义 HTTP 代理").tag(VideoProxy.Mode.custom)
                Text("不使用显式代理").tag(VideoProxy.Mode.direct)
            }
            .disabled(testing)
            .onChange(of: mode) { draft = nil; result = nil }

            if mode == .custom {
                HStack(spacing: 10) {
                    TextField("代理地址", text: Binding(
                        get: { draft ?? address },
                        set: { draft = $0; result = nil }
                    ), prompt: Text(verbatim: VideoProxy.defaultAddress))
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
                    }
                } else {
                    Text("仅用于这两个网站的视频、字幕和封面。可填写 Clash 的混合端口，无需开启系统代理。")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else if mode == .direct {
                Text("下载器不指定代理服务器。已开启的 TUN 仍会按系统路由接管连接。")
                    .font(.caption).foregroundStyle(.secondary)
            }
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
            result = await (x, youtube)
            testing = false
        }
    }
}
