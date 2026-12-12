import SwiftUI

/// 定制版新增的设置统一放在这一页，避免改动上游的各个设置页。
struct AdvancedSettingsView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                AdvancedSettingsCard { ProxySettings() }
                AdvancedSettingsCard { CustomVideoSitesEditor() }
            }
            .padding(22)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct AdvancedSettingsCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 13) { content }
            .padding(18)
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Theme.raised, in: RoundedRectangle(cornerRadius: 14, style: .continuous))
            .overlay(RoundedRectangle(cornerRadius: 14, style: .continuous).strokeBorder(Theme.line))
    }
}

struct AdvancedSettingsTitle: View {
    let name: LocalizedStringKey
    let icon: String

    var body: some View {
        HStack(spacing: 9) {
            Image(systemName: icon)
                .font(.system(size: 15, weight: .medium))
                .foregroundStyle(Theme.tint)
                .frame(width: 29, height: 29)
                .background(Theme.glow, in: RoundedRectangle(cornerRadius: 8, style: .continuous))
            Text(name).font(.system(size: 14, weight: .semibold))
        }
        .accessibilityAddTraits(.isHeader)
    }
}

private struct CustomVideoSitesEditor: View {
    @AppStorage(CustomVideoSites.key) private var saved = ""
    @State private var draft: String?
    @State private var pasteFailed = false
    @State private var justSaved = false
    @FocusState private var focused: Bool

    private var text: String { draft ?? saved }
    private var changed: Bool { text != saved }

    var body: some View {
        let list = CustomVideoSites.parse(text)
        HStack(spacing: 9) {
            AdvancedSettingsTitle(name: "自定义视频网站", icon: "play.rectangle")
            Text("\(list.domains.count) 个网站")
                .font(.system(size: 11, weight: .medium)).monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Theme.faint, in: Capsule())
            Spacer()
            Button(action: appendClipboard) {
                Label("从剪贴板添加", systemImage: "doc.on.clipboard")
            }
            .controlSize(.small)
        }

        Text("每行一个域名，也可以粘贴网页链接。保存时会提取域名、去重，并匹配子域名。")
            .font(.system(size: 12)).foregroundStyle(.secondary)
            .fixedSize(horizontal: false, vertical: true)

        TextEditor(text: Binding(get: { text }, set: edit))
            .font(.system(size: 13, design: .monospaced))
            .disableAutocorrection(true)
            .scrollContentBackground(.hidden)
            .padding(.horizontal, 7).padding(.vertical, 10)
            .frame(height: 154)
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
            .overlay(alignment: .topLeading) {
                if text.isEmpty {
                    Text(verbatim: "example.com\nvideo.example.org")
                        .font(.system(size: 13, design: .monospaced))
                        .foregroundStyle(.tertiary).padding(.leading, 12).padding(.top, 10)
                        .allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(
                !list.invalidLines.isEmpty ? Theme.failed : focused ? Theme.tint : Color.secondary.opacity(0.26),
                lineWidth: focused ? 1.5 : 1
            ).allowsHitTesting(false))
            .focused($focused)
            .accessibilityLabel("网站名单")

        HStack(spacing: 10) {
            status(list).font(.system(size: 12)).fixedSize(horizontal: false, vertical: true)
            Spacer(minLength: 8)
            Button("还原更改") { draft = nil; justSaved = false; pasteFailed = false }
                .disabled(!changed)
            Button("保存名单") {
                saved = list.text
                draft = nil
                pasteFailed = false
                justSaved = true
                focused = false
            }
            .disabled(!changed || !list.invalidLines.isEmpty)
            .buttonStyle(.borderedProminent)
            .keyboardShortcut("s", modifiers: .command)
        }
    }

    @ViewBuilder private func status(_ list: CustomVideoSites.List) -> some View {
        if let first = list.invalidLines.first {
            Label("请检查第 \(first) 行的域名或网址", systemImage: "exclamationmark.circle")
                .foregroundStyle(Theme.failed)
        } else if pasteFailed {
            Label("剪贴板中没有可添加的文字", systemImage: "doc.on.clipboard")
                .foregroundStyle(.secondary)
        } else if list.skipped > 0 {
            Text("保存时将跳过 \(list.skipped) 条重复或内置网站").foregroundStyle(.secondary)
        } else if changed {
            Text("尚未保存，按 ⌘S 保存名单").foregroundStyle(.secondary)
        } else if justSaved {
            Label("已保存，重新打开扩展面板即可生效", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Color(nsColor: .systemGreen))
        } else {
            Label("仅保存在本机，名单内的网页优先按视频解析", systemImage: "lock")
                .foregroundStyle(.secondary)
        }
    }

    private func edit(_ value: String) {
        draft = value
        pasteFailed = false
        justSaved = false
    }

    private func appendClipboard() {
        guard let paste = NSPasteboard.general.string(forType: .string)?.trimmingCharacters(in: .whitespacesAndNewlines),
              !paste.isEmpty else { pasteFailed = true; return }
        edit(text + (text.isEmpty || text.hasSuffix("\n") ? "" : "\n") + paste)
        focused = true
    }
}
