import SwiftUI

/// 定制版新增的设置统一放在这一页，避免改动上游的各个设置页。
struct AdvancedSettingsView: View {
    var body: some View {
        ScrollView {
            VStack(spacing: 16) {
                AdvancedSettingsCard { ProxySettings() }
                AdvancedSettingsCard { CustomVideoSitesEditor() }
                AdvancedSettingsCard { SubtitleTranslationSettings() }
            }
            .padding(20)
        }
        .background(Color(nsColor: .windowBackgroundColor))
    }
}

private struct AdvancedSettingsCard<Content: View>: View {
    @ViewBuilder var content: Content

    var body: some View {
        VStack(alignment: .leading, spacing: 13) { content }
            .padding(16)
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

private struct SubtitleTranslationSettings: View {
    @State private var genre = SubtitleGenre.automatic
    @State private var detailed = true
    @State private var saveFailed = false

    private func reload() {
        let config = SubtitlePolishConfig.current
        genre = config.genre ?? .automatic
        detailed = config.detailed
    }

    private func save(_ change: (inout SubtitlePolishConfig) -> Void) {
        var config = SubtitlePolishConfig.current
        change(&config)
        saveFailed = !SubtitlePolishConfig.persist(config)
        reload()
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            AdvancedSettingsTitle(name: "字幕翻译", icon: "captions.bubble")
            HStack(spacing: 5) {
                Text("字幕题材")
                SettingsHelp("自动判断会根据视频标题和字幕内容选择题材。手动选择后，对之后的翻译生效。")
                Spacer()
                Picker("字幕题材", selection: Binding(get: { genre }, set: { value in
                    save { $0.genre = value }
                })) {
                    ForEach(SubtitleGenre.allCases, id: \.self) { Text($0.label).tag($0) }
                }.labelsHidden().frame(width: 180)
            }
            HStack(spacing: 5) {
                Text("翻译模式")
                SettingsHelp("快速模式只复核关键疑点。精细模式还会检查更多译句，并在合并英文短句时抽查镜头切换。两种模式都使用当前翻译服务。")
                Spacer()
                Picker("翻译模式", selection: Binding(get: { detailed }, set: { value in
                    save { $0.detailedSubtitles = value }
                })) {
                    Text("快速").tag(false)
                    Text("精细").tag(true)
                }.labelsHidden().pickerStyle(.segmented).frame(width: 180)
            }
            if saveFailed { Text("未能保存字幕翻译设置").foregroundStyle(.red) }
        }
        .onAppear(perform: reload)
        .onReceive(NotificationCenter.default.publisher(for: SubtitlePolishConfig.didChangeNotification)) { _ in reload() }
    }
}

struct CustomVideoSitesEditor: View {
    @AppStorage(CustomVideoSites.key) private var saved = ""
    @State private var draft = VideoSiteDraft()
    @State private var original: String?
    @State private var pasteFailed = false
    @State private var justSaved = false
    @FocusState private var focused: VideoSiteDraft.Row.ID?
    private let rowHeight: CGFloat = 40

    var body: some View {
        let list = draft.parsed
        let changed = draft.differs(from: saved)
        let header = HStack(spacing: 6) {
            AdvancedSettingsTitle(name: "自定义视频网站", icon: "play.rectangle")
            SettingsHelp("添加域名或网页链接。保存时只保留域名，自动忽略重复和内置网站。名单仅保存在本机，匹配的网站及其子域名会优先按视频页面解析。")
            Text("\(list.domains.count) 个网站")
                .font(.system(size: 11, weight: .medium)).monospacedDigit()
                .foregroundStyle(.secondary)
                .padding(.horizontal, 8).padding(.vertical, 3)
                .background(Theme.faint, in: Capsule())
            Spacer(minLength: 6)
            Button(action: appendClipboard) {
                Label("从剪贴板添加", systemImage: "doc.on.clipboard")
            }
            Button {
                resetStatus()
                focused = draft.add()
            } label: {
                Label("添加网站", systemImage: "plus")
            }
        }
        ViewThatFits(in: .horizontal) {
            header
            header.labelStyle(.titleOnly)
        }
        .controlSize(.small)
        .onChange(of: saved, initial: true) { _, value in
            guard original != value else { return }
            original = value
            reset()
        }

        if draft.rows.isEmpty {
            Text("尚未添加网站")
                .foregroundStyle(.secondary)
                .frame(maxWidth: .infinity, minHeight: 48)
                .background(Theme.faint, in: RoundedRectangle(cornerRadius: 8))
        } else {
            ScrollViewReader { proxy in
                ScrollView {
                    VStack(spacing: 0) {
                        ForEach(Array(draft.rows.enumerated()), id: \.element.id) { index, row in
                            siteRow(row, number: index + 1, list: list)
                                .id(row.id)
                                .overlay(alignment: .bottom) {
                                    if index < draft.rows.count - 1 { Divider().padding(.leading, 38) }
                                }
                        }
                    }
                }
                .scrollBounceBehavior(.basedOnSize)
                .frame(height: CGFloat(min(draft.rows.count, 6)) * rowHeight)
                .onChange(of: focused) { _, id in
                    if let id { proxy.scrollTo(id) }
                }
            }
            .background(Color(nsColor: .textBackgroundColor), in: RoundedRectangle(cornerRadius: 9))
            .clipShape(RoundedRectangle(cornerRadius: 9))
            .overlay(RoundedRectangle(cornerRadius: 9).strokeBorder(Theme.line))
        }

        if changed || pasteFailed || justSaved {
            HStack(spacing: 10) {
                status(list).font(.callout).fixedSize(horizontal: false, vertical: true)
                Spacer(minLength: 8)
                if changed {
                    Button("还原更改") { reset() }
                    Button("保存名单", action: save)
                    .disabled(!list.invalidLines.isEmpty)
                    .buttonStyle(.borderedProminent)
                    .keyboardShortcut("s", modifiers: .command)
                }
            }
        }
    }

    private func siteRow(_ row: VideoSiteDraft.Row, number: Int, list: CustomVideoSites.List) -> some View {
        let invalid = list.invalidLines.contains(number)
        let skipped = list.skippedLines.contains(number)
        return HStack(spacing: 10) {
            Image(systemName: invalid ? "exclamationmark.circle" : "globe")
                .font(.system(size: 13))
                .foregroundStyle(invalid ? Theme.failed : Theme.sub)
                .frame(width: 16)
                .accessibilityHidden(true)
            TextField("域名或网页链接", text: Binding(
                get: { row.text },
                set: { value in
                    if let last = draft.update(row.id, with: value) { focused = last }
                    resetStatus()
                }
            ))
            .textFieldStyle(.plain)
            .disableAutocorrection(true)
            .lineLimit(1)
            .focused($focused, equals: row.id)
            .accessibilityLabel("第 \(number) 个网站")
            .onSubmit {
                if !invalid { focused = draft.add() }
            }

            if skipped {
                Text("重复或内置").font(.caption).foregroundStyle(.secondary)
            }
            Button {
                if focused == row.id { focused = nil }
                draft.remove(row.id)
                resetStatus()
            } label: {
                Image(systemName: "minus.circle")
                    .font(.system(size: 14))
                    .frame(width: 22, height: 22)
                    .contentShape(Rectangle())
            }
            .buttonStyle(.borderless)
            .foregroundStyle(.secondary)
            .accessibilityLabel("移除第 \(number) 个网站")
            .help("移除网站")
        }
        .padding(.horizontal, 12)
        .frame(height: rowHeight)
        .background(focused == row.id ? Theme.glow : Color.clear)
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
        } else if justSaved {
            Label("已保存", systemImage: "checkmark.circle.fill")
                .foregroundStyle(Color(nsColor: .systemGreen))
                .task {
                    try? await Task.sleep(for: .seconds(2))
                    if !Task.isCancelled { justSaved = false }
                }
        } else {
            Text("未保存").foregroundStyle(.secondary)
        }
    }

    private func save() {
        // 键盘快捷键可能沿用先前创建按钮时的闭包，提交时从当前草稿重新取值并验证。
        let current = draft.parsed
        guard current.invalidLines.isEmpty else { return }
        focused = nil
        original = current.text
        saved = current.text
        draft = VideoSiteDraft(saved: current.text)
        pasteFailed = false
        justSaved = true
    }

    private func resetStatus() {
        pasteFailed = false
        justSaved = false
    }

    private func reset() {
        draft = VideoSiteDraft(saved: saved)
        focused = nil
        resetStatus()
    }

    private func appendClipboard() {
        resetStatus()
        guard let id = draft.appendClipboard(NSPasteboard.general.string(forType: .string) ?? "") else {
            pasteFailed = true
            return
        }
        focused = id
    }
}
