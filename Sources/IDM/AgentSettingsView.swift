import SwiftUI

struct AgentSettingsView: View {
    @State private var copied = false
    @State private var resetCopy: Task<Void, Never>?

    private let prompt = AITool.universalPrompt(
        path: Bundle.main.bundleURL.appendingPathComponent("Contents/MacOS/idm-mcp").path
    )

    var body: some View {
        Form {
            Section {
                HStack(spacing: 4) {
                    Text("本机 MCP 服务")
                    SettingsHelp("将配置指令粘贴给 Agent，让它把 IDM 加入现有配置。接入后可管理下载、查看进度和处理字幕。MCP 服务在本机运行，不能删除任务或本地文件。")
                    Spacer(minLength: 8)
                    Button(action: copyPrompt) {
                        ZStack {
                            Label("复制配置指令", systemImage: "doc.on.doc").opacity(copied ? 0 : 1)
                            if copied { Label("已复制", systemImage: "checkmark") }
                        }
                    }
                    .buttonStyle(IDMPrimaryButtonStyle())
                    .accessibilityLabel(copied ? Text("已复制") : Text("复制配置指令"))
                }

                DisclosureGroup("预览配置指令") {
                    Text(verbatim: prompt)
                        .font(.system(size: 12, design: .monospaced))
                        .lineSpacing(3)
                        .textSelection(.enabled)
                        .padding(.top, 6)
                        .padding(.leading, 12)
                        .frame(maxWidth: .infinity, alignment: .leading)
                        .fixedSize(horizontal: false, vertical: true)
                }
            }

            Section("支持的工具") {
                LazyVGrid(columns: [GridItem(.adaptive(minimum: 104), spacing: 12, alignment: .leading)], spacing: 12) {
                    ForEach(AITool.featuredAgentTools, id: \.self) { name in
                        Text(verbatim: name)
                    }
                }
                .padding(.vertical, 4)
            }
        }
        .formStyle(.grouped)
        .onDisappear {
            resetCopy?.cancel()
            copied = false
        }
    }

    private func copyPrompt() {
        AppInfo.copy(prompt)
        copied = true
        resetCopy?.cancel()
        resetCopy = Task { @MainActor in
            try? await Task.sleep(for: .seconds(2))
            if !Task.isCancelled { copied = false }
        }
    }
}
