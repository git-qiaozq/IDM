import SwiftUI

/// 悬停时不抢输入焦点。点按或用键盘激活时，说明会留在弹出框中，便于阅读长文本。
struct SettingsHelp: View {
    private let message: String
    @StateObject private var anchor = TipAnchorBox()
    @State private var hovered = false
    @State private var expanded = false

    init(_ message: String) {
        self.message = L(message)
    }

    var body: some View {
        Button {
            HoverTip.hide()
            expanded.toggle()
        } label: {
            Image(systemName: "questionmark.circle")
                .font(.system(size: 13, weight: .medium))
                .foregroundStyle(hovered || expanded ? Theme.tint : Theme.sub)
                .frame(width: 20, height: 20)
                .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .accessibilityLabel("查看说明")
        .accessibilityHint(Text(verbatim: message))
        .background(TipAnchor(box: anchor))
        .onHover { inside in
            hovered = inside
            if inside && !expanded {
                HoverTip.show(message, above: anchor.view)
            } else {
                HoverTip.hide()
            }
        }
        .onDisappear { if hovered { HoverTip.hide() } }
        .popover(isPresented: $expanded, arrowEdge: .bottom) {
            Text(verbatim: message)
                .font(.system(size: 13))
                .foregroundStyle(.primary)
                .lineSpacing(3)
                .multilineTextAlignment(.leading)
                .textSelection(.enabled)
                .frame(maxWidth: 300, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
        }
    }
}

/// 说明按钮和开关是两个独立控件，查看帮助时不会改变设置。
struct SettingsToggle: View {
    let title: String
    @Binding var isOn: Bool
    let help: String

    init(_ title: String, isOn: Binding<Bool>, help: String) {
        self.title = L(title)
        _isOn = isOn
        self.help = help
    }

    var body: some View {
        HStack(spacing: 4) {
            Text(verbatim: title)
            SettingsHelp(help)
            Spacer(minLength: 8)
            Toggle(title, isOn: $isOn)
                .labelsHidden()
                .toggleStyle(.switch)
                .accessibilityLabel(Text(verbatim: title))
        }
    }
}
